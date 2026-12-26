# Notifications push (lot 10.2)

## Ce qui est en place

- **Application** (`com.fasosoft.burkibuy`) : Firebase est initialisé au démarrage (`lib/core/push`). À la connexion, l'application demande l'autorisation (Android 13 et plus), puis enregistre le jeton du téléphone (`register_device_token`). Elle retire ce jeton avant la déconnexion. Toucher une notification ouvre l'écran lié (`data.route`, ex. `/commandes/<id>`).
- **Serveur** :
  - Chaque notification pour laquelle le canal push est actif et que le destinataire n'a pas coupé dans ses préférences est mise en file (`notification_outbox`, canal `push`).
  - La base réveille alors la fonction `push-sender` (`private.wake_push_sender`, via `pg_net`).
  - La fonction envoie la notification par FCM (API HTTP v1). Elle note le résultat (`push_done`) et retire les jetons périmés.
  - Une notification en échec est retentée jusqu'à 5 fois.
- **Écran verrouillé** : le texte envoyé est `push_body`, sans donnée personnelle.

## Activation (une fois)

Voir DEMARRAGE_SERVICES.md, partie 4 : deux fichiers Firebase à coller dans deux secrets GitHub (`GOOGLE_SERVICES_JSON` et `FIREBASE_SERVICE_ACCOUNT`).

Fait automatiquement à chaque déploiement (`.github/workflows/deploy.yml`, `scripts/deploy/push-setup.mjs`) :

- déploiement de la fonction `push-sender` (sans contrôle de jeton : elle ne fait que vider la file) ;
- si le secret est présent : contrôle du JSON (même projet que l'application), copie dans les secrets des fonctions Supabase, extension `pg_net`, réglage `push.sender_url`, canal « push » activé.

Recommandé ensuite : restreindre la clé de l'application (console Google Cloud → projet BurkiBuy → API et services → Identifiants → clé Android → « Applications Android », package `com.fasosoft.burkibuy` et empreinte SHA-1 de la clé de signature).

Tant que le secret manque, la fonction répond `configured: false` et les notifications restent visibles dans l'application.
