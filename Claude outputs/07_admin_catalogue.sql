-- =====================================================================
-- Fichier 7 : gestion du catalogue depuis l'admin (modifier nom / description / rubrique / best seller,
--             masquer un produit, afficher un prix, ajouter ses propres produits)
-- À exécuter APRÈS 01 à 06. Sans danger si relancé.
--
--   catalogue_modifs : modifications faites dans l'admin (PRIVÉE). Elles sont réappliquées automatiquement
--                      après chaque synchronisation fournisseur : rien n'est écrasé.
--   catalogue_public : le site lit ici. Nouveaux champs :
--       masque      produit caché du site
--       prix_public texte du prix à afficher (ex. « À partir de 12,50 € »), vide si le prix n'est pas affiché
--       source      'fournisseur' (synchro) ou 'admin' (produit ajouté à la main)
--       modifie     produit modifié depuis l'admin
--   Le prix interne n'est JAMAIS lisible par le public : il reste dans catalogue_modifs.
-- =====================================================================

alter table public.catalogue_public add column if not exists masque      boolean not null default false;
alter table public.catalogue_public add column if not exists prix_public text;
alter table public.catalogue_public add column if not exists source      text    not null default 'fournisseur';
alter table public.catalogue_public add column if not exists modifie     boolean not null default false;

-- Le public ne voit que les produits non masqués (l'admin voit tout grâce à sa propre politique)
drop policy if exists "public lit catalogue propre" on public.catalogue_public;
create policy "public lit catalogue propre" on public.catalogue_public
  for select to anon, authenticated using (not masque);

-- ---------------------------------------------------------------------
-- Modifications faites depuis l'admin (privées)
-- ---------------------------------------------------------------------
create table if not exists public.catalogue_modifs (
  ref           text primary key,
  nom           text,
  description   text,
  rubrique      text,
  genre         text,
  best_mode     text not null default 'auto' check (best_mode in ('auto', 'oui', 'non')),
  best          integer,
  masque        boolean not null default false,
  prix          numeric(10, 2) check (prix is null or prix >= 0),
  afficher_prix boolean not null default false,
  prix_mention  text,
  updated_at    timestamptz not null default now()
);
alter table public.catalogue_modifs enable row level security;
drop policy if exists "admin gere catalogue_modifs" on public.catalogue_modifs;
create policy "admin gere catalogue_modifs" on public.catalogue_modifs
  for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));
revoke all on public.catalogue_modifs from anon, authenticated;
grant select, insert, update, delete on public.catalogue_modifs to authenticated;

-- ---------------------------------------------------------------------
-- Application des modifications sur la ligne publique
-- ---------------------------------------------------------------------
create or replace function public.cmr_apply_modifs(p_ref text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.catalogue_public c set
    nom         = coalesce(nullif(btrim(m.nom), ''), c.nom),
    description = coalesce(nullif(btrim(m.description), ''), c.description),
    rubrique    = coalesce(nullif(m.rubrique, ''), c.rubrique),
    genre       = coalesce(nullif(m.genre, ''), c.genre),
    best        = case m.best_mode when 'oui' then coalesce(m.best, 1) when 'non' then null else c.best end,
    masque      = m.masque,
    prix_public = case when m.afficher_prix and m.prix is not null
                    then btrim(coalesce(m.prix_mention, '') || ' ' || replace(to_char(m.prix, 'FM999999990.00'), '.', ',') || ' €')
                    else null end,
    modifie     = true
  from public.catalogue_modifs m
  where m.ref = p_ref and c.ref = p_ref;
end $$;
revoke all on function public.cmr_apply_modifs(text) from public, anon, authenticated;

create or replace function public.cmr_modifs_trigger()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if TG_OP = 'DELETE' then
    -- produit ajouté à la main : on remet simplement les réglages par défaut
    update public.catalogue_public set masque = false, prix_public = null, modifie = false
      where ref = OLD.ref and source = 'admin';
    -- produit fournisseur : on le reconstruit depuis la donnée brute
    update public.roly_produits set maj = maj
      where 'CMR-' || upper(substr(md5(modelcode), 1, 8)) = OLD.ref;
    return OLD;
  end if;
  NEW.updated_at := now();
  perform public.cmr_apply_modifs(NEW.ref);
  return NEW;
end $$;
revoke all on function public.cmr_modifs_trigger() from public, anon, authenticated;

drop trigger if exists catalogue_modifs_apply on public.catalogue_modifs;
create trigger catalogue_modifs_apply
  after insert or update or delete on public.catalogue_modifs
  for each row execute function public.cmr_modifs_trigger();

-- ---------------------------------------------------------------------
-- Déclencheur de synchro : identique à 03, mais réapplique les modifications de l'admin
-- ---------------------------------------------------------------------
create or replace function public.cmr_maj_catalogue_public()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare r public.roly_produits; k text;
begin
  if TG_OP = 'DELETE' then
    delete from public.catalogue_public where ref = 'CMR-' || upper(substr(md5(OLD.modelcode), 1, 8));
    return OLD;
  end if;
  r := NEW;
  k := 'CMR-' || upper(substr(md5(r.modelcode), 1, 8));
  if r.actif and not (lower(coalesce(r.famille, '')) in ('bermudas', 'pantalons court') or r.nom ~* '(short|bermuda)') then
    insert into public.catalogue_public (ref, nom, image, genre, rubrique, tailles, coloris, nouveaute, description, composition, best, couleurs)
    values (
      k,
      btrim(regexp_replace(public.cmr_decode(r.nom), '\m(roly|jhk|stamina|wrk)\M\s*', '', 'gi')),
      split_part(r.image, ',', 1),
      case when r.enfant or r.genre = 'Enfant' then 'Enfant'
           when r.genre = 'Femme' then 'Femme'
           when r.genre = 'Homme' then 'Homme'
           else 'Mixte' end,
      case when r.nom ~* '(jogg|legg)' or lower(coalesce(r.famille, '')) in ('leggins', 'survêtements') then 'sport'
           when public.cmr_rubrique(r.famille, r.nom) = 'autres' and (r.brand = 'stamina' or r.nom ~* '(gourde|porte-cl|bouteille|mug)') then 'accessoires'
           else public.cmr_rubrique(r.famille, r.nom) end,
      r.tailles, r.coloris, r.nouveaute,
      public.cmr_clean_desc(r.description), public.cmr_decode(r.composition),
      r.bestseller, public.cmr_couleurs(r.coloris)
    )
    on conflict (ref) do update set
      nom = excluded.nom, image = excluded.image, genre = excluded.genre, rubrique = excluded.rubrique,
      tailles = excluded.tailles, coloris = excluded.coloris, nouveaute = excluded.nouveaute,
      description = excluded.description, composition = excluded.composition, best = excluded.best, couleurs = excluded.couleurs,
      masque = false, prix_public = null, modifie = false;
    perform public.cmr_apply_modifs(k);
  else
    delete from public.catalogue_public where ref = k;
  end if;
  return NEW;
end $$;
revoke all on function public.cmr_maj_catalogue_public() from public, anon, authenticated;

notify pgrst, 'reload schema';

-- Vérification (doit renvoyer 0 ligne : le prix interne n'est pas lisible par le public) :
--   select * from information_schema.column_privileges
--   where table_name = 'catalogue_modifs' and grantee = 'anon';
