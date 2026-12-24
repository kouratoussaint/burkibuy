# Rapport du jalon 5 — Aperçu 3D

Date : 15/12/2026 · Lots 5.1 à 5.7 · Plan, méthodes et mesures : `JALON_05_PLAN.md` · Modèles : `docs/architecture/MODELES_3D.md`.

## Statut

**Développé, fusionné, déployé sur staging ; démonstration à faire, mesures de l'Itel en attente.**
Critère : le client voit sa création posée à l'échelle sur l'article en 3D (couleur de la variante), sinon en 2D ;
l'admin choisit ou dépose le modèle 3D de chaque produit et place chaque zone sur sa face.

## Livré

| Lot | Contenu |
| --- | --- |
| 5.1 | Banc de mesure séparé `apps/proto_3d` (model_viewer_plus et Thermion, mêmes conditions), APK à part |
| 5.2 | Mesures sur le Galaxy S22 Ultra (2 endurances de 30 min par moteur, banc corrigé 3 fois : chronomètre de chargement, cycles en arrière-plan, cause des arrêts) |
| 5.3 | **D13 : model_viewer_plus retenu** (ADR-004 accepté) |
| 5.4 | Aperçu 3D dans l'APK MON MOOD. : 5 modèles **provisoires** générés (tee-shirt, mug, gourde, tote bag, coque), texture de la création dessinée par l'application à l'échelle (couleur de la variante + zones), repli 2D automatique ; choix du modèle par produit (admin Android et Web) |
| 5.5 | Dépôt du vrai modèle GLB de l'atelier (Android et Web, D15) : contrôle avant envoi (format, 10 Mo, matériau « impression », UV dans 0..1, faces décrites), bucket public `models-3d`, faces du fichier ou du type |
| 5.6 | Position de chaque zone sur sa face (preview_box) : aperçu à l'échelle, glisser au doigt, curseurs ; utilisée par l'aperçu 3D |
| 5.7 | Crédit des modèles déposés (titre, auteur, licence, source lus dans le GLB) affiché sous l'aperçu et dans le nouvel écran « Crédits » (profil) ; ce rapport |

Décisions du jalon : D13, D14 (modèles provisoires), D15 (dépôt Android et Web), triangles en avertissement au-delà de
175 000 (15/12/2026). Exemple traité : tee-shirt Sketchfab de funlab117 (CC BY 4.0) rendu conforme sans toucher à sa
géométrie (`MODELES_3D.md`).

## Mesures (S22 Ultra, médianes sur 30 min)

| | model_viewer_plus (retenu) | Thermion |
| --- | --- | --- |
| Images/s (écran 120 Hz) | 98 (baisse vers 95 après 16 min) | 117 |
| Délai d'affichage de la création | 417 ms | 64 ms |
| Chargement | 908 ms | 207 ms |
| Poids ajouté à l'APK | ≈ 0,25 Mo | ≈ 5,5 Mo, 64 bits seulement |

## Commandes

| Usage | Commande |
| --- | --- |
| Modèles provisoires | `python3 scripts/models3d/generate_models.py` (trimesh, triangle, shapely, pillow) |
| Banc de mesure | push sur `build/proto-3d` (release `proto-3d`) |
| Tests | comme au jalon 4 (base, Android, Web) |
| Migrations staging / APK | `git push origin HEAD:deploy/staging` / `git push origin HEAD:build/apk-staging` |

## Variables d'environnement

Aucune nouvelle. Bucket `models-3d` et tables créés par les migrations. Build Android en **Java 21**.

## Tests à la clôture

| Suite | Résultat |
| --- | --- |
| Base (pgTAP) | 225 / 225 (10 fichiers) |
| Android | 176 / 176, analyse sans remarque |
| Admin Web | 47 / 47, typecheck et lint propres |
| CI GitHub | ci-db, ci-mobile, ci-web, ci-render, security, proto-3d |

## Incidents

| Incident | Correction |
| --- | --- |
| Choix du modèle 3D refusé (« permission ») dans l'admin | L'upsert PostgREST met à jour product_id : droit UPDATE manquant ; test avec la requête exacte |
| CI de la base en échec (suppression directe dans le stockage) | Test aligné sur l'API Storage |
| Formulaire de zone Web impossible à envoyer après réglage de la position | Curseurs en pas libre (valeur hors pas = formulaire invalide) |
| Banc de mesure : chargements faux (0 ms ou durée de la session) | Objets créés à l'ouverture de l'écran, pas à la première utilisation |

## Limites connues

- **Modèles provisoires** : formes et dimensions génériques, signalées comme telles ; les vrais modèles (A10) se déposent
  dans l'admin. Le contrôle des fichiers (format, UV, triangles) est fait dans les deux admins, pas sur le serveur ;
  le serveur contrôle taille, emplacement, faces et crédit.
- **Délai d'affichage** de la création (≈ 0,4 s sur le S22) : texture préparée une fois à l'ouverture de l'aperçu.
- **Itel** : non mesuré ; la taille de texture et une éventuelle désactivation de la 3D sur appareils faibles en dépendent.
- **Licences** : vérifier qu'un modèle déposé autorise l'usage commercial ; le crédit est affiché automatiquement s'il est
  présent dans le fichier.
