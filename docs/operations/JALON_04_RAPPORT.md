# Rapport du jalon 4 — Personnalisation 2D

Date : 14/12/2026 · Lots 4.1 à 4.7 · Plan et suivi : `JALON_04_PLAN.md`.

## Statut

**Développé, fusionné, déployé sur staging ; démonstration à faire.** Critère : un client crée, enregistre, reprend et modifie une création sur son téléphone, y compris hors connexion ; l'équipe publie un modèle que le client personnalise sans pouvoir toucher aux éléments figés.

## Livré

| Lot | Contenu |
| --- | --- |
| 4.1 | Contrat JSON v1 des créations (`packages/creation_schema`), moteur Dart pur (`packages/mm_design_engine`) : géométrie en mm, validation, migrations, annuler/rétablir, avertissements de zone (ADR-003 accepté) |
| 4.2 | Techniques et zones de personnalisation par produit ou variante (mm, marge, face, éléments autorisés, version), admin Web et Android |
| 4.3 | Atelier « Mon design » : 13 polices M13, textes, formes, couleurs, calques, gestes, aimantation, avertissements |
| 4.4 | Imports d'images selon M14 : case des droits, HEIC → JPEG, 15 Mo, 300 à 8 000 px, original conservé, recadrage ; bucket privé `user-uploads`, table `assets` |
| 4.5 | Créations : sauvegarde automatique, reprise après fermeture forcée, synchronisation et conflits, versions immuables, « Mes créations », onglet Créer |
| 4.6 | Collections et modèles versionnés (« Nos collections »), éléments figés vérifiés par le serveur, décision D12 sur la fiche produit, admin Web et Android |
| 4.7 | Rendu canonique TypeScript (`packages/design_renderer_ts`, ADR-009) : SVG en mm, textes en tracés ; tests de parité avec Flutter ; aperçu 2D de repli derrière « Aperçu 3D » |

Décisions prises pendant le jalon : D12, M13, M14, C1 à C3 (`docs/architecture/ARBITRAGES_2026-12-13.md`).

## Commandes

| Usage | Commande |
| --- | --- |
| Tests de la base | `pg_ctlcluster 16 main start` puis `su postgres -c "PGHOST=/var/run/postgresql bash scripts/db-test-local.sh"` |
| Moteur Dart | `cd packages/mm_design_engine && dart test` |
| Créations de référence (parité) | `cd packages/mm_design_engine && dart run tool/parity_fixtures.dart` |
| Images de référence Flutter | `cd apps/mobile && flutter test test/parity --update-goldens` |
| Rendu TypeScript et parité | `cd packages/design_renderer_ts && pnpm install && pnpm typecheck && pnpm test` |
| Migrations staging | `git push origin HEAD:deploy/staging` |
| APK de test | `git push origin HEAD:build/apk-staging` |

## Variables d'environnement

Aucune nouvelle. Le bucket `user-uploads` et toutes les tables sont créés par les migrations.

## Tests à la clôture

| Suite | Résultat |
| --- | --- |
| Base (pgTAP) | 196 / 196 (8 fichiers) |
| Moteur Dart | 28 / 28 |
| Android | 146 / 146, analyse sans remarque |
| Admin Web | 30 / 30, typecheck et lint propres |
| Rendu TypeScript | 13 / 13, dont 6 créations de parité (écart maximal 0,76 % de pixels, tolérance 1 % ; encre à 1 mm près) |
| CI GitHub | ci-db, ci-mobile, ci-web, ci-render, security |

## Incidents

| Incident | Correction |
| --- | --- |
| CI de la base en échec sur la vraie pile Supabase (lot 4.4) alors que les tests locaux passaient ; journaux GitHub inaccessibles | Suppression de fichiers dans les tests faite comme l'API Storage ; `register_upload` exécutée avec les droits du client et règle d'insertion dédiée. Rien n'a été déployé avant la CI verte. |
| Le formatage Dart retouchait le fichier généré des jetons de design | Fichier régénéré avant chaque fusion (contrôle `--check` dans les vérifications) |

## Limites connues

- **Photos par face (A10)** : l'aperçu 2D montre la création sur la couleur de la variante ; la projection sur les photos du produit attend ces photos. La 3D est choisie au jalon 5 (ADR-004).
- **Seuil de netteté** des images : en attente de l'atelier (ppp).
- **Dimensions réelles des zones (A9)** : à saisir par l'atelier dans l'admin.
- **Images dans les modèles** : prochain lot (bucket `template-assets` lisible par les clients).
- **Dessin des modèles** sur Android seulement ; l'admin Web gère collections, informations, D12 et publication.
- **Contenu réel des fichiers importés** : le serveur vérifie taille, dimensions et type déclarés ; la vérification complète des octets viendra avec la préparation de production (Lot 07 §10).
- **Rendu canonique** : bibliothèque prête et vérifiée ; son exécution côté serveur (paquet de production, revue humaine) se branche aux jalons 6 et 7, après l'audit atelier (ADR-005).
- **Commander** : annoncé, arrive au jalon 6.
