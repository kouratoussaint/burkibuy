# Notifications push (lot 10.2)

## Ce qui est en place

- **Application** (`com.fasosoft.monmood`) : Firebase est initialisé au démarrage (`lib/core/push`). À la connexion, l'application demande l'autorisation (Android 13 et plus), puis enregistre le jeton du téléphone (`register_device_token`). Elle retire ce jeton avant la déconnexion. Toucher une notification ouvre l'écran lié (`data.route`, ex. `/commandes/<id>`).
- **Serveur** :
  - Chaque notification pour laquelle le canal push est actif et que le destinataire n'a pas coupé dans ses préférences est mise en file (`notification_outbox`, canal `push`).
  - La base réveille alors la fonction `push-sender` (`private.wake_push_sender`, via `pg_net`).
  - La fonction envoie la notification par FCM (API HTTP v1). Elle note le résultat (`push_done`) et retire les jetons périmés.
  - Une notification en échec est retentée jusqu'à 5 fois.
- **Écran verrouillé** : le texte envoyé est `push_body`, sans donnée personnelle.

## Activation (une fois)

1. **Restreindre la clé de l'application** : console Google Cloud → projet `mon-mood` → API et services → Identifiants → la clé Android. Choisir « Applications Android » et ajouter le package `com.fasosoft.monmood` avec l'empreinte SHA-1 de la clé de signature.
2. **Compte de service** : console Firebase → Paramètres du projet → Comptes de service → « Générer une nouvelle clé privée ». Le fichier JSON obtenu est secret : il ne va jamais dans le dépôt ni dans l'application.
3. **Secret Supabase** : `FIREBASE_SERVICE_ACCOUNT` = contenu du JSON (Edge Functions → Secrets).
4. **Fonction** : `supabase functions deploy push-sender --no-verify-jwt`. La fonction ne fait que vider la file : l'appeler sans raison n'envoie rien de plus.
5. **Réveil** : activer l'extension `pg_net`, puis régler `push.sender_url` (`https://<ref>.supabase.co/functions/v1/push-sender`) dans `app_settings`.
6. **Canal** : console → Notifications → activer le canal « push ».

Tant que l'étape 3 manque, la fonction répond `configured: false` et les notifications restent visibles dans l'application.
