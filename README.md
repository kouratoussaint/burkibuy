# BurkiBuy

**Les boutiques du Burkina, au même endroit.**

Place de marché à plusieurs vendeurs pour le Burkina Faso (montants en FCFA), dérivée de BurkiBuy (en cours : B0, renommage) :

- application Android (Flutter) pour les clients, avec un module d'administration réservé à l'équipe ;
- administration Web (React, TypeScript, Vite) ;
- backend Supabase (PostgreSQL, Auth, Storage, Realtime, Edge Functions).

## Organisation du dépôt

```text
apps/mobile/            application Flutter (client + module admin)
apps/admin_web/         administration Web React
packages/design_tokens/ source unique des couleurs, typographies, espacements
supabase/               migrations, fonctions, tests pgTAP, seed
docs/                   architecture, ADR, référence produit, sécurité
scripts/                outils de génération et de vérification
```

## Documentation

- [Décisions BurkiBuy](docs/operations/ARBITRAGES_BURKIBUY.md)
- [Brancher les services (Supabase, signature, FTP, Firebase, Brevo)](docs/operations/DEMARRAGE_SERVICES.md)
- [Marque](docs/brand/README.md)
- [Héritage BurkiBuy : architecture, ADR, décisions D1 à D116, rapports](docs/heritage-burkibuy/)

## Démarrage

Chaque application a son propre guide :

- base de données : [supabase/README.md](supabase/README.md)
- application Android : [apps/mobile/README.md](apps/mobile/README.md)
- administration Web : [apps/admin_web/README.md](apps/admin_web/README.md)

Les variables d'environnement attendues sont listées dans [.env.example](.env.example). Aucun secret ne doit être commité : voir [SECURITY.md](SECURITY.md).

## Méthode

Le projet avance par jalons (J1 à J9). Chaque jalon se termine par des tests verts, une démonstration en staging et le respect de la Definition of Done décrite dans le registre des décisions.
