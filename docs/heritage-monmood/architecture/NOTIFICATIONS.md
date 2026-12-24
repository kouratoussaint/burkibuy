# Notifications (lot 6.6)

## Ce qui fonctionne

- **In-app** : chaque événement de commande visible du client crée une notification (`notifications`),
  rédigée à partir d'un modèle (`notification_templates`). Écran Notifications (maquette ADM-14) :
  onglets Toutes / Commandes / Système, groupes par jour, point orange tant que non lue, lien vers le suivi.
  Cloche de l'accueil avec le nombre de non lues, mise à jour en direct (Supabase Realtime).
- **Équipe** : nouvelle commande, annulation par le client, demande de modification (orders.manage) ;
  inscription d'un client (customers.read), sans donnée personnelle.
- **Modèles** modifiables et désactivables (notifications.manage), Android et Web. Variables `{{numero}}`,
  `{{total}}`. Le texte push (écran verrouillé) est séparé et neutre (Lot 08 §13).
- **Contacter l'atelier** (M11) : bouton du suivi de commande, WhatsApp `+22667402044` (réglage
  `support.whatsapp_e164`), message prérempli avec le numéro de commande.

## Ce qui attend un fournisseur (M10 : « tout »)

Les canaux push, WhatsApp, SMS et e-mail s'activent dans Notifications → Canaux. Un canal activé place les
messages dans `notification_outbox` (statut `pending`) ; ils partent quand l'expéditeur du canal est branché :

| Canal | À fournir | Travail restant |
| --- | --- | --- |
| Push | Projet Firebase : `google-services.json` (app) et compte de service (serveur) — T5 | firebase_messaging dans l'app, enregistrement du jeton (`register_device_token`, déjà prêt), fonction d'envoi FCM |
| WhatsApp | Fournisseur WhatsApp Business (API Meta ou intermédiaire), numéro expéditeur, modèles approuvés | Fonction d'envoi |
| SMS | Fournisseur SMS au Burkina Faso, nom d'expéditeur | Fonction d'envoi |
| E-mail | Clé API Brevo (D7, domaine fasosoft.com) | Fonction d'envoi |

Les expéditeurs seront des Edge Functions avec la clé de service côté serveur uniquement ; elles marquent
chaque ligne `sent`, `failed` (avec l'erreur, nouvel essai) ou `skipped` (pas de jeton, pas de numéro).
