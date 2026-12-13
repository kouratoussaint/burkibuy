# Administration Web MON MOOD. (React)

Administration de la plateforme (maquettes 04, 09, 10). Mêmes comptes, mêmes données et mêmes permissions que le module admin Android : toutes les autorisations sont vérifiées côté serveur.

## Prérequis

Node.js 22+ et pnpm 10+.

## Configuration

Créer `.env.local` (ignoré par Git) :

```bash
VITE_SUPABASE_URL=https://<project-ref>.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=<clé publique du projet>
```

## Commandes

```bash
pnpm install
pnpm dev          # http://127.0.0.1:5173
pnpm typecheck    # TypeScript strict
pnpm lint         # oxlint
pnpm test         # Vitest
pnpm build        # dist/ prêt à déployer
```

## Déploiement (ADR-014)

`dist/` est un site statique déployé par FTP sur l'hébergement mutualisé FasoSoft. Le fichier `public/.htaccess`, copié dans `dist/`, renvoie toutes les routes vers `index.html`, force HTTPS et interdit l'indexation.

## État au jalon 2

- Connexion ; accès refusé aux comptes sans rôle d'équipe.
- Menu filtré par permissions (14 modules de la maquette ; ceux des jalons suivants affichent leur jalon, sans donnée fictive).
- Utilisateurs & Rôles : recherche, pagination, attribution de rôles cumulables, suspension et réactivation.
