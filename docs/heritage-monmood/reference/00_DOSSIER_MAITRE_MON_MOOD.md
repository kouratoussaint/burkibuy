# MON MOOD. — Dossier maître
Version 1.1 — 13 décembre 2026  
Signature : **Crée ton style. Affiche ton mood.**

## 1. Objet du dossier
Ce dossier constitue la référence de conception et de réalisation de MON MOOD., une plateforme de personnalisation de vêtements, accessoires et gadgets. Il rassemble les décisions connues, les exigences fonctionnelles, l'architecture cible, les règles de production, les maquettes disponibles et le plan de réalisation.

**Règle de lecture :** une décision explicitement validée prévaut sur une suggestion graphique ou technique présente dans une maquette. Les chiffres, noms de personnes, prix, adresses et commandes figurant dans les visuels sont des exemples de maquette, pas des données réelles.

## 2. Produit et marché
- Marché initial : Burkina Faso ; devise : FCFA.
- Application Android prioritaire ; administration également disponible sur Android et sur le Web.
- Produits : t-shirts, polos, sweats, casquettes, sacs, mugs, gourdes, coques, objets promotionnels et autres accessoires configurables.
- Deux parcours : modèle prédéfini personnalisable ou création libre depuis un produit vierge.
- Le client compose, sauvegarde, prévisualise, commande et suit sa création.
- La plateforme doit rester utilisable sur téléphones modestes et réseaux instables.

## 3. Identité officielle
- Nom exact : **MON MOOD.**
- Signature exacte : **Crée ton style. Affiche ton mood.**
- Logo validé : symbole géométrique M + logotype MON MOOD. + point final distinctif. Réutiliser les fichiers sources d'origine ; ne pas redessiner ni réinterpréter le logo.
- Direction choisie : Theme B — Dynamique & Moderne.
- Palette : orange `#FF7A00`, noir profond `#111827`, blanc cassé `#F9FAFB`, gris clair `#E5E7EB`, succès `#10B981`.
- Typographies : Poppins pour titres/boutons ; Inter pour textes/données.
- Style : sobre, clair, moderne ; orange en accent et action, pas en remplissage excessif. Préférer le texte sombre sur orange si le contraste du blanc est insuffisant.
- Les maquettes validées et le Design System joints sont les références visuelles. Ne pas changer le format, les proportions ou la disposition des planches de maquettes futures sans demande.

## 4. Utilisateurs et rôles
Rôles métier envisagés : super administrateur, responsable/manager, designer, responsable production, responsable livraison, caissier et client. Un même compte peut cumuler plusieurs rôles. Les permissions sont configurables et vérifiées côté serveur.

## 5. Parcours client
1. Splash et présentation.
2. Inscription e-mail/mot de passe, vérification e-mail, connexion, récupération du mot de passe.
3. Complétion du profil après inscription ; numéro WhatsApp collecté à cette étape, pas comme identifiant initial obligatoire.
4. Accueil, boutique, recherche, filtres, fiche produit et choix des variantes.
5. Choix entre modèle prédéfini et création libre.
6. Éditeur 2D : texte, image/logo, formes, déplacement, redimensionnement, rotation, duplication, suppression, couleurs, calques, annuler/rétablir.
7. Prévisualisation 3D : rotation, zoom, faces avant/arrière/côtés, couleur et rendu du design. Manipulation directe sur 3D non requise au MVP.
8. Enregistrement, reprise, duplication et suppression des brouillons.
9. Panier, livraison/retrait, récapitulatif, confirmation.
10. Commandes, suivi, notifications, profil, adresses, créations et assistance.

Navigation client Android : Accueil, Boutique, Créer, Commandes, Profil.

## 6. Authentification et profil
- Inscription et connexion par e-mail/mot de passe via Supabase Auth.
- Vérification d'e-mail obligatoire.
- Mot de passe oublié/réinitialisation.
- Numéro WhatsApp recueilli dans le profil après inscription.
- Profil : nom, prénom, WhatsApp, avatar facultatif et adresses.
- Ne pas activer Google Sign-In simplement parce qu'un bouton figure sur une ancienne proposition graphique : l'option n'est pas validée dans le périmètre fonctionnel actuel.

## 7. Personnalisation et moteur de zones
Chaque produit/variante peut déclarer des zones de personnalisation : poitrine centrale/gauche/droite, dos, manches et autres zones spécifiques. Chaque zone contient ses dimensions physiques en millimètres, sa position, ses limites, les éléments permis, les techniques compatibles et ses contraintes.

Les positions doivent pouvoir être représentées dans un repère physique et dans un repère local normalisé. Les modèles prédéfinis sont versionnés. Une création conserve la référence de la version du produit, de la zone et du modèle utilisée.

## 8. Techniques et tarification
Technique principale : **sublimation**. Techniques additionnelles : **DTF, sérigraphie et flex**. La compatibilité dépend du support, de la matière, de la couleur et des équipements réels ; aucune compatibilité universelle ne doit être supposée.

Tarification mixte selon le cas : prix de base du produit + surface + zone + technique + préparation + variante + quantité/remise + options + livraison. Le moteur doit être configurable et versionné. Le serveur est l'autorité du calcul. Une commande confirmée conserve le tarif et la version de règles qui lui ont été appliqués.

## 9. Production
Avant fabrication : contrôle technique automatique puis validation humaine obligatoire. États du contrôle automatique : conforme, avertissement, erreur bloquante, revue humaine requise.

La préparation de production doit conserver les dimensions physiques, positions, zones, calques, ressources sources, technique, produit/variante et quantité. PNG haute résolution, SVG et PDF sont des formats candidats, pas une décision finale. Le logiciel de production de l'atelier est **inconnu** ; les machines/modèles et formats acceptés restent à confirmer. Ne pas imposer Illustrator, Corel ou RIP.

## 10. Commandes, paiement, livraison
Cycle : commande reçue → contrôle technique → revue humaine → correction éventuelle et revalidation client → commande acceptée → fichiers de production → fabrication → contrôle qualité → livraison/retrait → encaissement → clôture.

Après confirmation, le client ne modifie pas directement la commande : il soumet une demande, l'administration l'évalue, recalcule si nécessaire et obtient l'accord du client.

**Paiement MVP : paiement à la réception/livraison uniquement.** L'encaissement est saisi par un rôle autorisé. Les paiements en ligne (Orange Money, Moov Money, Wave selon disponibilité, carte) sont futurs et ne doivent pas être présentés comme actifs. Distinguer commandes, chiffre d'affaires et sommes effectivement encaissées.

Livraison ou retrait atelier ; zones et frais configurables. Statuts possibles : à organiser, en attente de retrait, en livraison, livré, échec, retour atelier. Commandes individuelles et en série prises en charge. Stock physique complet non spécifié : gérer l'état de disponibilité sans inventer un ERP de stock.

## 11. Administration
Un seul système d'administration, mêmes API, données, règles et permissions sur Android et Web. Les écrans sont adaptés à chaque support ; les fonctions métier prévues ne doivent pas être arbitrairement réservées au Web.

Modules : tableau de bord, commandes, clients, produits/catégories/variantes, zones, modèles, tarifs, production, fichiers, livraisons, paiements, statistiques, utilisateurs/permissions, notifications et paramètres. Toutes les actions sensibles sont autorisées côté serveur et historisées.

## 12. Architecture technique cible
- Android : Flutter/Dart.
- Administration Web : React + TypeScript + Vite.
- Backend : Supabase ; PostgreSQL ; Supabase Auth ; Storage privé ; Realtime selon besoin ; Edge Functions et fonctions SQL/RPC pour opérations atomiques.
- Dépôt GitHub et CI via GitHub Actions.
- Une API et un modèle métier centraux ; ne pas dupliquer les règles entre mobile et Web.
- RLS PostgreSQL, vérification serveur des rôles/permissions, validation des entrées, journal d'audit, liens signés pour fichiers privés.
- Ne jamais embarquer `service_role` dans Android ou le navigateur.
- Environnements distincts dev/staging/production ; secrets hors dépôt.
- Le moteur 3D est à choisir après prototype mesuré sur appareils modestes. GLB/glTF sont des candidats, non des décisions finales.

## 13. Expérience et comportement Android
Animations discrètes : micro-interactions 100–150 ms ; feedback 150–200 ms ; transitions 180–250 ms ; succès 250–350 ms. Sons/haptique facultatifs et réglables ; respecter la réduction des animations.

Bouton Retour : écran précédent ; avertissement si l'éditeur contient des modifications non enregistrées ; double appui depuis l'écran principal pour quitter ; préserver les brouillons ; liens de notifications vers l'écran concerné.

## 14. Lots et statut
- Lot 01 : vision et identité produit — validé.
- Lot 02 : spécifications fonctionnelles — validé.
- Lot 03 : architecture UX — validé.
- Lot 04 : identité visuelle et Design System — validé.
- Lot 05 : maquettes UI/UX — phase clôturée.
- Lot 06 : architecture technique — spécifiée dans le document joint.
- Lot 07 : moteur de personnalisation 2D/3D et tarification — V1.1.
- Lot 08 : gestion commerciale et administration — V1.0.

## 15. Ordre de réalisation
A. Fondations, dépôt, CI, Supabase, migrations, Auth, profils, rôles, RLS.  
B. Catalogue, produits, variantes, recherche et disponibilité.  
C. Modèles, zones, éditeur 2D, sauvegarde et validation.  
D. Prototype 3D, mesure sur appareils modestes, décision du moteur.  
E. Tarification serveur, panier, commandes et suivi.  
F. Administration Android/Web, commandes, clients, catalogue, tarifs, permissions.  
G. Production, fichiers, qualité, livraison et encaissement.  
H. Tests, sécurité, performance, pilote atelier et lancement.

Chaque phase se termine par des tests et une démonstration fonctionnelle avant la suivante.

## 16. Conditions d'acceptation générales
- Parcours client fonctionnel de l'inscription au suivi de commande.
- Brouillons persistants et récupérables après fermeture/interruption.
- Éditeur 2D respectant les zones et dimensions définies.
- Prix calculé et vérifié côté serveur.
- Aucun ordre de fabrication sans contrôle et validation humaine.
- Permissions contrôlées côté serveur, y compris via API directe.
- Administration Android et Web cohérentes.
- Paiement à la réception uniquement dans le MVP.
- Tests sur appareils modestes et réseau instable.
- Aucun secret sensible dans le code client ou le dépôt.

## 17. Éléments à confirmer avant la production atelier
1. Machines, marques et modèles exacts.
2. Logiciel de préparation/impression utilisé.
3. Formats, profils colorimétriques, résolutions et contraintes réellement acceptés.
4. Compatibilité des matières, supports et couleurs pour chaque technique.
5. Tarifs réels, coûts de préparation, seuils et remises.
6. Zones, frais et délais de livraison.
7. Politique d'inventaire/stock si un suivi physique est souhaité.

Ne pas bloquer le développement des modules indépendants ; isoler ces paramètres et les rendre configurables.
