# Modèles d'e-mails MON MOOD.

8 modèles HTML pour Supabase Auth, générés depuis une mise en page unique :

```bash
node scripts/generate-email-templates.mjs          # régénère supabase/templates/*.html et l'aperçu
node scripts/generate-email-templates.mjs --check  # contrôle (CI ci-db)
```

- Aperçu interactif : `docs/email/apercu.html` (valeurs d'exemple, boutons « Copier l'objet » et « Copier le HTML »).
- Objets et clés : `docs/email/objets.json`. En local, `supabase/config.toml` les charge automatiquement.
- Charte : fond #F9FAFB, tuile blanche (UI-01), bande orange #FF7A00, bouton orange à texte #111827 (D2), logo officiel non retouché servi par jsDelivr depuis `docs/brand/logo-officiel.png` (branche main).
- Ne jamais modifier les fichiers de `supabase/templates/` à la main : modifier le générateur.

## Installer sur le projet Supabase hébergé (une fois, puis à chaque changement)

Tableau de bord Supabase → **Authentication → Emails → Templates**. Pour chaque modèle, coller l'objet et le HTML :

| Modèle dans Supabase | Fichier |
| --- | --- |
| Confirm sign up | `confirmation.html` |
| Reset password | `recovery.html` |
| Change email address | `email_change.html` |
| Invite user | `invite.html` |
| Magic link | `magic_link.html` |
| Reauthentication | `reauthentication.html` |
| Password changed (notification de sécurité, à activer) | `password_changed_notification.html` |
| Email address changed (notification de sécurité, à activer) | `email_changed_notification.html` |

## Points d'attention

- **Brevo : désactiver le suivi des clics** pour les e-mails transactionnels ; la réécriture des liens casse les liens de confirmation Supabase.
- Les textes annoncent une validité de **1 heure** : c'est la valeur par défaut (`otp_expiry = 3600`). Si elle change dans Supabase, régénérer les modèles.
- Le logo (725 Ko, fond blanc opaque) s'affiche sur la tuile blanche. Une version à fond transparent et allégée améliorerait le rendu et le poids.
