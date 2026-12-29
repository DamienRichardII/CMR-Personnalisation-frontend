# E-mails de connexion CMR Personnalisation (6 modèles)

Dans Supabase : **Authentication > Emails > Templates**. Pour chaque modèle : saisir l'objet, coller le contenu du fichier dans « Message body » (mode source), puis « Save ».

| Modèle Supabase | Objet à saisir | Fichier |
|---|---|---|
| Confirm sign up | Confirmez votre adresse e-mail - CMR Personnalisation | `confirmation.html` |
| Invite user | Vous êtes invité - CMR Personnalisation | `invitation.html` |
| Magic link | Votre lien de connexion - CMR Personnalisation | `magic-link.html` |
| Change email address | Confirmez votre nouvelle adresse e-mail - CMR Personnalisation | `changement-email.html` |
| **Reset password** (mot de passe oublié) | Réinitialisation de votre mot de passe - CMR Personnalisation | `recovery.html` |
| Reauthentication | Votre code de vérification - CMR Personnalisation | `reauthentification.html` |

## Pour que les e-mails partent vraiment (indispensable)
Par défaut, Supabase n'envoie des e-mails qu'aux membres de votre équipe Supabase, et très peu par heure : les chefs de projet ne recevraient rien.
**Authentication > Emails > SMTP Settings** : activez « Custom SMTP » avec Resend :
- Host `smtp.resend.com`, Port `465`, Username `resend`
- Password : votre clé API Resend (à saisir uniquement dans Supabase, jamais dans une conversation ni dans le code)
- Sender e-mail : une adresse de votre domaine validé dans Resend (la même que `MAIL_FROM`), Sender name : `CMR Personnalisation`

## Autorisations de redirection
**Authentication > URL Configuration** : Site URL `https://www.cmrpersonnalisation.com` ; Redirect URLs `https://www.cmrpersonnalisation.com/**` et `https://cmrpersonnalisation.com/**`.

## Créer le compte d'un chef de projet sans passer par /compte
1. Supabase > **Authentication > Users > Add user > Create new user** : e-mail, mot de passe provisoire, cocher **Auto Confirm User**.
2. Ajouter son e-mail aux administrateurs (table `admins`).
3. Il ouvre /admin, clique sur « Mot de passe oublié » et choisit son propre mot de passe.
