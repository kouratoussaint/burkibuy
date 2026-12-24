# Signature de l'application Android

Android n'installe une mise à jour par-dessus une version existante que si les deux sont signées avec **la même clé**. Avant le 13/12/2026, chaque APK de test était signé avec une clé de débogage créée par la machine de construction GitHub, différente à chaque fois : il fallait désinstaller avant chaque installation.

## Clé BurkiBuy

- Créée le 13/12/2026 à la demande du porteur de projet (PKCS12, RSA 4096 bits, validité 10 000 jours, alias `burkibuy`).
- **Le fichier `burkibuy-upload.jks` et son mot de passe ne sont jamais commités** (`*.jks` est ignoré par Git). Ils sont conservés par le porteur de projet et dans les secrets GitHub.
- Servira aussi de clé d'envoi (upload key) pour Google Play (T6).

Empreintes du certificat (publiques, utiles pour Firebase et Google Play) :

```
SHA1: 81:C7:E9:FD:E1:51:67:D0:20:2F:AA:B4:97:C5:C5:A8:28:CD:A2:99
SHA256: 93:2C:11:B5:B1:C7:08:CE:45:85:0D:75:F4:F0:36:F7:11:DD:B8:96:DB:65:3E:D2:ED:1E:12:D3:36:DF:07:F6
```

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
