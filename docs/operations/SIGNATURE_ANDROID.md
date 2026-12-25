# Signature de l'application Android

Android n'installe une mise à jour par-dessus une version existante que si les deux sont signées avec **la même clé**.

## Clé BurkiBuy

- Créée le 25/12/2026 par Claude, à la demande du porteur de projet, et remise à lui seul (PKCS12, RSA 4096 bits, valable
  jusqu'au 12/05/2054, alias `burkibuy`). Ce n'est pas celle de MON MOOD.
- Le fichier `burkibuy.jks` et son mot de passe ne sont jamais commités (`*.jks` est ignoré par Git) ni envoyés dans une
  conversation. Ils sont conservés par le porteur de projet et dans les secrets GitHub.
- Servira aussi de clé d'envoi (upload key) pour Google Play.
- Empreintes du certificat (publiques, utiles pour Firebase et Google Play) :

```
SHA1: B8:B9:71:9A:5A:81:05:13:B9:F8:D7:3E:12:BC:6F:88:E6:C5:6C:BB
SHA256: 58:6D:6A:B3:4E:F5:1C:F7:D8:C8:70:E1:3F:94:93:C3:20:88:33:EF:60:70:5D:94:35:D0:CC:95:87:F8:0D:BA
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
