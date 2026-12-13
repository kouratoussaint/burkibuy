# LOT 07 — Moteur de personnalisation 2D/3D et tarification
Version 1.1 — Référence fonctionnelle et technique

## 1. Objectif
Construire un moteur de personnalisation indépendant des écrans, capable de produire une représentation fidèle de la création et des données exploitables par l'atelier.

## 2. Sous-systèmes
- Design Engine : éléments, calques, transformations, versions et sauvegarde.
- Zone Engine : géométrie, dimensions physiques, contraintes et compatibilités.
- Preview Engine : rendu 2D et projection sur aperçu 3D.
- Pricing Engine : devis serveur basé sur règles versionnées.
- Production Engine : contrôle, revue humaine et préparation des livrables.

## 3. Modèle géométrique
Chaque produit/variante définit un support et des zones. Une zone comporte : identifiant, nom, largeur/hauteur physiques en mm, origine/position sur le support, limites, orientation, techniques autorisées, éléments autorisés et paramètres propres au matériau.

Conserver les transformations dans un repère local normalisé (0..1) et convertir vers le repère physique au rendu/export. Définir explicitement origine, axes, unités, résolution et arrondis. Les conversions ne doivent pas déformer les proportions.

## 4. Éditeur 2D MVP
- Texte : contenu, police disponible, taille, graisse, alignement, couleur, interligne.
- Image/logo : import, recadrage, proportions, transparence si prise en charge.
- Formes et éléments graphiques.
- Déplacement, redimensionnement, rotation, duplication, suppression.
- Calques : ordre, visibilité, verrouillage.
- Annuler/rétablir.
- Guides, limites et avertissements de zone.
- Enregistrer, reprendre, dupliquer et gérer versions.
- Conserver l'original importé séparément du rendu transformé.

Ne pas permettre de dépasser les contraintes d'une zone sans avertissement ou blocage défini. Toute validation client doit porter sur une version immuable de la création.

## 5. Modèles prédéfinis
Un modèle est lié à des produits/variantes et zones compatibles. Il possède des versions publiées. Les éléments modifiables et non modifiables sont déclarés explicitement. La mise à jour d'un modèle ne doit pas changer une création ou commande déjà enregistrée.

## 6. Aperçu 3D
MVP : rotation, zoom, face avant/arrière/côtés, changement de couleur du support, projection du design et rendu de base crédible. Synchronisation 2D→3D obligatoire. L'édition directe sur 3D est hors MVP.

Le moteur 3D reste à sélectionner. Tester au moins un prototype sur appareils Android modestes, avec mesure mémoire, fluidité, taille des assets et temps de chargement. GLB/glTF sont des candidats, non des choix arrêtés. Prévoir aperçu 2D simplifié en repli.

## 7. Techniques confirmées
- Technique principale : sublimation.
- Techniques additionnelles : DTF, sérigraphie, flex.

La compatibilité est définie par combinaison produit, matériau, couleur, technique et équipement réel. Ne pas conclure qu'un textile ou objet quelconque convient à la sublimation.

## 8. Moteur de tarification — logique mixte
Le prix final peut combiner :
- prix de base du produit/variante ;
- surface personnalisée ;
- zone ;
- technique ;
- préparation/mise en route ;
- nombre de couleurs ou écrans si pertinent ;
- quantité et paliers de remise ;
- options et finitions ;
- livraison.

Règles par technique :
- Sublimation : surface, format, préparation et compatibilité du support.
- DTF : surface, minimum de facturation et préparation.
- Sérigraphie : écrans, couleurs, quantité, surface et préparation.
- Flex : surface, nombre de couleurs, découpe, échenillage et préparation.

La règle applicable dépend des paramètres configurés par l'atelier. Ne pas inventer de prix ni de seuils. Le calcul final s'effectue côté serveur. Conserver le détail du devis, sa date, sa version de règles et son expiration éventuelle. Une commande confirmée fige son prix.

## 9. Contrôle technique
Le contrôle vérifie au minimum : dimensions, résolution effective, limites de zone, formats, éléments manquants, ressources indisponibles, compatibilité support/technique et présence de paramètres de production. Résultat : PASS, WARNING, BLOCK ou HUMAN_REVIEW_REQUIRED.

Les seuils de résolution, formats acceptés et profils colorimétriques restent à fixer avec les machines et logiciels réels. Ne pas inventer un DPI universel.

## 10. Validation humaine et production
Aucune fabrication sans revue humaine. Le reviewer peut approuver, refuser avec motif ou demander une correction. Toute correction entraîne une nouvelle version et une nouvelle validation du client si le design/prix change.

Les données de sortie doivent inclure : référence commande/article, produit/variante, quantité, technique, zone, dimensions en mm, positions, calques, sources et paramètres d'export.

Formats candidats : PNG haute résolution, SVG, PDF. Les formats finaux, profils colorimétriques, DPI et éventuels fichiers RIP attendent la confirmation des équipements et du logiciel atelier.

## 11. Persistance et versionnement
Enregistrer le document de création structuré (JSON versionné) et les assets sources. Sauvegardes régulières, autosave et reprise après interruption. Les versions référencées par commande sont immuables. Toute migration de schéma de création doit être versionnée et testée.

## 12. Tests d'acceptation
- Dimensions en mm exactes et conversion sans déformation.
- Les éléments ne sortent pas des limites autorisées sans règle explicite.
- Le rendu 2D et le rendu 3D correspondent.
- Brouillon restauré après fermeture forcée.
- Modèle publié versionné sans altérer les créations existantes.
- Prix recalculé côté serveur et reproductible avec la version tarifaire.
- Compatibilité technique vérifiée ; incompatibilité bloquante.
- Aucune fabrication sans validation humaine.
- Exports vérifiés sur logiciel et machine réels avant production.

## 13. Inconnues à lever
Machines/modèles, logiciel atelier, formats réellement acceptés, matières/supports compatibles, tarifs réels, seuils de résolution, profils colorimétriques et moteur 3D.
