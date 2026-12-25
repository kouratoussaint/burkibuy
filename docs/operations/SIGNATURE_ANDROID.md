# Signature de l'application Android

Android n'installe une mise à jour par-dessus une version existante que si les deux sont signées avec **la même clé**.

## Clé BurkiBuy

- **À créer** par le porteur de projet (commande dans [DEMARRAGE_SERVICES.md](DEMARRAGE_SERVICES.md), partie 2). Jamais celle
  de MON MOOD.
- Le fichier `burkibuy.jks` et son mot de passe ne sont jamais commités (`*.jks` est ignoré par Git) ni envoyés dans une
  conversation. Ils sont conservés par le porteur de projet et dans les secrets GitHub.
- Servira aussi de clé d'envoi (upload key) pour Google Play.
- Empreintes du certificat (publiques, utiles pour Firebase) : à noter ici après le premier APK, dont le résumé les affiche.

## Secrets GitHub (environnement `staging`)

| Secret | Contenu |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Fichier `.jks` encodé en base64 |
| `ANDROID_KEYSTORE_PASSWORD` | Mot de passe du fichier |
| `ANDROID_KEY_ALIAS` | `burkibuy` |
| `ANDROID_KEY_PASSWORD` | Inutilisé : clé PKCS12, le mot de passe de la clé est celui du fichier |

## Fonctionnement

- `apk-staging.yml` décode la clé dans un fichier temporaire, exporte `ANDROID_KEYSTORE_PATH`, construit, affiche l'empreinte du certificat dans le résumé, puis supprime le fichier.
- `android/app/build.gradle.kts` signe la version release avec cette clé quand `ANDROID_KEYSTORE_PATH` est défini ; sinon (poste de développement) avec la clé de débogage.
- `versionCode` = numéro d'exécution du workflow : toujours croissant, condition d'une mise à jour.

## En cas de perte

Sans la clé, plus aucune mise à jour possible de l'application publiée sur Google Play (hors procédure de réinitialisation de la clé d'envoi auprès de Google, possible si l'application utilise la signature d'application Play). Conserver deux copies hors de l'ordinateur.
