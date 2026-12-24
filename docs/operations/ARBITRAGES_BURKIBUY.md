# Décisions BurkiBuy

BurkiBuy est une place de marché à plusieurs vendeurs, dérivée de MON MOOD (dépôt kouratoussaint/monmood, copié avec
tout son historique le 24/12/2026). Les décisions de MON MOOD (D1 à D116) et ses rapports sont gardés tels quels dans
[docs/heritage-monmood](../heritage-monmood/) : ils expliquent le code repris, mais ne s'appliquent à BurkiBuy que tant
qu'une décision ci-dessous ne les remplace pas.

## Règles de travail

- Réponses en français ; ne modifier aucune décision validée sans accord ; maquettes d'abord pour tout nouvel écran ;
  ne pas deviner les informations métier ; RLS et permissions côté serveur ; jamais de secrets lus ou exposés.
- Avant livraison : mobile (dart format --page-width 120, tokens --check, analyze, test), Web (typecheck, lint, test,
  build), base (scripts/db-test-local.sh).
- Reprendre une correction de MON MOOD : `git fetch monmood` puis `git cherry-pick <commit>` (historique commun).

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| B1 | Création (24/12/2026) | Dépôt `kouratoussaint/burkibuy` = copie de MON MOOD avec son historique ; paquet Android et identifiant `com.fasosoft.burkibuy` ; nom du paquet Dart `burkibuy` ; lien de retour `burkibuy://auth-callback` ; marque « BurkiBuy » partout (écrans, e-mails, notifications, textes juridiques, base) | Non |
| B2 | Marque provisoire (B0) | Logo reçu le 24/12/2026, utilisé comme logo et, sans le texte, comme icône ; couleurs tirées du logo (vert `#306E35` principal, rouge, jaune, bleu) ; slogan provisoire « Les boutiques du Burkina, au même endroit. » (voir docs/brand) | Oui : couleurs, slogan |
| B3 | Services non encore branchés (B0) | Aucun secret MON MOOD n'est repris. Tant que les services BurkiBuy ne sont pas créés : notifications push coupées dans l'application (Firebase vide), tâches planifiées inactives (variable de dépôt `SECRETS_READY`), pas de déploiement. Guide : [DEMARRAGE_SERVICES.md](DEMARRAGE_SERVICES.md) | — |
| B4 | Hérité de MON MOOD, à revoir pour la place de marché | Textes juridiques (édités par FasoSoft, rédigés pour une boutique unique) ; préfixe des numéros de commande `MM-` (réglable dans Paramètres) ; personnalisation des vêtements (en pause, D20) ; modèles 3D de démonstration | À décider |

## Suite

1. Brancher les services (DEMARRAGE_SERVICES.md), premier déploiement staging et premier APK.
2. Règles de la place de marché (vendeurs, commission, encaissement, reversements, livraison, validation des vendeurs),
   à valider, puis maquettes.
3. Lots place de marché : vendeurs et droits par boutique, sous-commandes, argent, espace vendeur, côté client,
   textes juridiques ; puis lancement.
