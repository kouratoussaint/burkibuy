# Brancher les services BurkiBuy

Aucun secret de MON MOOD n'est repris. Les secrets se saisissent sur GitHub : dépôt `kouratoussaint/burkibuy` ›
Settings › Environments › **staging** (le créer s'il n'existe pas) › Environment secrets. Ne jamais les écrire dans le
dépôt, un message ou un document.

## 1. Supabase (obligatoire)

1. supabase.com › New project : nom `burkibuy-staging`, région Europe (comme MON MOOD), mot de passe de base fort.
2. Dans l'environnement **staging**, saisir :

| Secret | Où le trouver |
| --- | --- |
| `SUPABASE_PROJECT_REF` | Project Settings › General › Reference ID |
| `SUPABASE_DB_PASSWORD` | le mot de passe choisi à la création |
| `SUPABASE_ACCESS_TOKEN` | supabase.com › Account › Access Tokens › Generate (jeton personnel) |
| `VITE_SUPABASE_URL` | `https://<Reference ID>.supabase.co` |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | Project Settings › API Keys › Publishable key (`sb_publishable_…`) |

Le premier déploiement applique toutes les migrations et règle seul l'authentification (modèles d'e-mails,
adresses de retour, connexion invité, protection du changement de mot de passe).

## 2. Clé de signature Android (obligatoire pour l'APK)

Une **nouvelle** clé, jamais celle de MON MOOD. Sur votre ordinateur (Java installé) :

```bash
keytool -genkeypair -v -storetype PKCS12 -keystore burkibuy.jks -alias burkibuy -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=BurkiBuy, O=FasoSoft, C=BF"
base64 -w0 burkibuy.jks > burkibuy.jks.b64      # macOS : base64 -i burkibuy.jks -o burkibuy.jks.b64
# Windows (PowerShell) : [Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\burkibuy.jks")) | Set-Content burkibuy.jks.b64
```

| Secret | Valeur |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | contenu de `burkibuy.jks.b64` |
| `ANDROID_KEYSTORE_PASSWORD` | mot de passe choisi pour la clé |
| `ANDROID_KEY_ALIAS` | `burkibuy` |

Garder `burkibuy.jks` et son mot de passe en lieu sûr (sauvegarde hors ligne) : sans eux, plus aucune mise à jour de
l'application sur Google Play.

## 3. Console Web (FTP)

| Secret ou variable | Valeur |
| --- | --- |
| `FTP_HOST`, `FTP_USER`, `FTP_PASSWORD` (secrets) | accès FTP de l'hébergement |
| `FTP_TARGET_DIR` (secret) | dossier `app`, vu depuis le dossier d’arrivée du compte FTP : `/` si le compte ouvre directement sur `app`, sinon par ex. `/public_html/app/`. Le déploiement refuse un dossier qui contient WordPress |
| `ADMIN_WEB_URL` (variable, facultative) | adresse publique, `https://burkibuy.com/app/` par défaut |
| `ADMIN_WEB_BASE_PATH` (variable, facultative) | chemin, `/app/` par défaut |

Les accès FTP sont ceux de l’hébergement de burkibuy.com (B22).

## 4. Notifications push (facultatif au départ)

1. console.firebase.google.com › nouveau projet « BurkiBuy » › ajouter une application Android
   `com.fasosoft.burkibuy` › télécharger `google-services.json`.
2. Paramètres du projet › Comptes de service › Générer une nouvelle clé privée : second fichier JSON, secret.
3. GitHub › Settings › Environments › `staging` : `GOOGLE_SERVICES_JSON` (contenu de `google-services.json`) et
   `FIREBASE_SERVICE_ACCOUNT` (contenu de la clé privée). Rien ne va dans le dépôt ni dans une discussion.
4. Lancer `deploy` (cible `database`), construire un nouvel APK, puis tester avec le workflow `push-test`.
5. Google Cloud › API et services › Identifiants : restreindre la clé API à l'application Android (nom du paquet et
   empreinte SHA-1 de la clé de signature).

## 5. E-mails (facultatif au départ)

Brevo (même compte possible) : vérifier une adresse d'expéditeur BurkiBuy, puis saisir `BREVO_API_KEY` et
`BREVO_SMTP_KEY`. Sans eux, le service par défaut de Supabase n'envoie qu'aux adresses des membres de l'organisation
Supabase, en très petit nombre : les autres testeurs ne peuvent pas confirmer leur compte.

Activé le 26/12/2026 (expéditeur `contact@burkibuy.com`, domaine authentifié). Dans Brevo, le blocage des adresses IP
inconnues reste désactivé pour l'API et pour SMTP : les serveurs de GitHub et de Supabase changent d'adresse. Après un
changement de clé : mettre à jour le secret, puis lancer le workflow `deploy`, cible `database`.

E-mails en attente : workflow `mail-check` (nombres et codes seulement, sans adresse ni clé) ; `relance` réveille l'expéditeur.

## 6. Premier administrateur (après le premier déploiement)

1. Supabase › Authentication › Users › Add user : votre e-mail, un mot de passe, « Auto Confirm User » coché.
2. Supabase › SQL Editor : `select private.bootstrap_super_admin('votre@adresse');` (refusé s'il en existe déjà un).

## 7. Activer

1. Une fois le premier déploiement réussi : Settings › Secrets and variables › Actions › Variables : créer `SECRETS_READY` = `true` (active les tâches
   planifiées : effacement des fichiers, fidélité quotidienne).
2. Settings › Code security : activer « Dependabot security updates ».
3. Prévenir Claude : premier déploiement staging, premier APK et vérifications.
