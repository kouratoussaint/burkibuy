# Performance et pilotage (lot 10.9)

## En place
- **Images** :
  - décodage limité à la taille affichée (`memCacheWidth` : 400 px pour les cartes, 120 à 300 px pour les vignettes, 1 000 à 1 600 px pour les fiches et le plein écran) ;
  - cache sur le téléphone (`cached_network_image`) ;
  - photos réduites à l'envoi : 1 600 px et qualité 85 pour les articles, 1 400 px pour les bannières.
- **Catalogue** : gardé sur le téléphone (ouverture immédiate, consultation hors connexion), puis mis à jour en arrière-plan. La recherche se fait sur cette copie, sans aller-retour réseau.
- **Listes** : grilles construites au fil du défilement (`SliverGrid`) ; cartes de hauteur fixe, calculées une fois par largeur.
- **Démarrage** : Firebase s'initialise sans retarder le premier écran.
- **Plantages** : les erreurs non gérées sont envoyées au journal serveur (`private.app_errors`, 90 jours, 10 par lancement au plus). L'équipe les lit avec `recent_app_errors()` (permission `audit.read`).

## À faire avec l'Itel
1. Mesurer le démarrage à froid, de l'appui sur l'icône au premier écran utilisable (`adb shell am start -W com.fasosoft.burkibuy/.MainActivity`).
2. Défiler la boutique avec 100 articles et noter les images saccadées (mode « Profil GPU » des options pour les développeurs).
3. Si le démarrage dépasse 3 s : différer le chargement des polices de l'éditeur ; envisager des APK séparés par architecture (`--split-per-abi`).
4. Vignettes générées par le serveur : la transformation d'images Supabase est une option payante. Sinon, une fonction peut générer une vignette à l'envoi.
