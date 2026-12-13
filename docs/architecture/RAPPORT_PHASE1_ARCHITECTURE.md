# MON MOOD. — Phase 1 & 2 : Rapport d'analyse et proposition d'architecture

13 décembre 2026 · Architecture validée le 13 décembre 2026.

## Synthèse exécutive

Le dossier est assez complet pour lancer les fondations, le catalogue et l'éditeur 2D. Onze points doivent toutefois être tranchés avant ou pendant le jalon 2, dont un critique : **les fichiers « logo officiel » fournis (violet) ne correspondent pas au Design System Thème B validé (orange)**.

Périmètre de l'analyse : dossier maître v1.1, lots 06 (v1.0), 07 (v1.1) et 08 (v1.0), registre des décisions, questions atelier, 13 planches de maquettes et 5 planches d'identité. Aucune ligne de code de production n'a été écrite. Toutes les données visibles dans les maquettes (noms, prix, commandes, dimensions de zones) sont traitées comme fictives.

### Décisions demandées avant implémentation

| # | Sujet | Constat | Recommandation | Bloque |
| --- | --- | --- | --- | --- |
| D1 | Logo officiel | Les fichiers 04 et 05 (« LOGO OFFICIEL ») sont violet #635BFF et corail. Le Design System V1 validé et toutes les maquettes Thème B utilisent un logo orange #FF7A00 et noir. | Le logo orange/noir du Design System fait foi. Fournir son fichier source (SVG ou PNG haute définition). | Intégration du logo (J2) |
| D2 | Contraste | Texte blanc sur orange #FF7A00 : 2,61:1. Blanc sur vert #10B981 : 2,54:1. Sous le seuil WCAG AA (4,5:1, ou 3:1 en gros caractères). | Appliquer la règle déjà écrite au dossier §3 : texte #111827 sur orange (6,79:1) et sur vert (6,99:1). Sinon, accepter formellement l'écart. | Composants du Design System (J2) |
| D3 | Admin Android | Les maquettes montrent l'accès « Administration » dans le profil client. | Un seul APK. Le module admin s'affiche selon les permissions vérifiées côté serveur. | Structure de l'app (J2) |
| D4 | Moteur de tarification | Le dossier impose un calcul serveur sans fixer où. | Fonctions PL/pgSQL appelées en RPC : atomicité avec la création de commande, pas de démarrage à froid, tests pgTAP. | J6 |
| D5 | Fichiers de production | Formats atelier inconnus. Les Edge Functions sont limitées à 2 s de CPU et 256 Mo de mémoire par requête. | Au MVP, un « paquet de production » : manifeste JSON en mm + sources originales + aperçus. L'export prêt à imprimer attend l'audit atelier (ADR-005). | J8 |
| D6 | Notifications push | Supabase ne fournit pas de push mobile. | Notifications in-app (table + Realtime) et push via Firebase Cloud Messaging. Nouveau fournisseur à valider. | J6 |
| D7 | E-mails d'authentification | Le SMTP par défaut de Supabase est réservé aux tests (débit très faible, destinataires restreints). | Fournisseur SMTP dédié et domaine d'envoi MON MOOD. dès le staging. | J2 |
| D8 | Règles de mot de passe | Trois variantes selon les planches 02, 11 et 13. | 8 caractères minimum, une majuscule, une minuscule, un chiffre (planche 02, la plus détaillée). | J2 |
| D9 | Stock | L'admin Web affiche un onglet « Stocks » et une colonne de quantités. Le dossier exclut tout ERP de stock. | Au MVP, statut de disponibilité commerciale uniquement. | J3 |
| D10 | Écran « Compléter mon profil » | Il n'existe que dans la planche violette 12. | Le décliner en Thème B à partir des composants validés, puis le soumettre à validation visuelle. | J2 |
| D11 | Planning | Le séquencement du dossier place le prototype 3D après l'éditeur 2D. | Lancer le prototype 3D en parallèle dès J3, car c'est le risque technique principal. | J3 à J5 |

La section 4 détaille 21 contradictions et 13 risques. La section 5 liste les informations à obtenir de l'atelier et du métier.

### Arbitrages reçus le 13 décembre 2026

Onze décisions sont tranchées. Deux s'écartent de ma recommandation et modifient le périmètre ou le planning : le stock quantitatif entre au MVP (D9), et le prototype 3D suit l'éditeur 2D (D11).

| # | Choix | Conséquence |
| --- | --- | --- |
| D1 | A : logo orange et noir, seul utilisé partout | Fichiers 04 et 05 écartés ; fichier source attendu (T8) |
| D2 | A : texte #111827 sur orange et sur vert | Appliqué à tous les composants Flutter et React |
| D3 | A : un seul APK | Module admin affiché selon les permissions serveur |
| D4 | A : tarification en PL/pgSQL | ADR-008 accepté |
| D5 | A : paquet de production au MVP | ADR-005 reste en attente de l'atelier pour l'export final |
| D6 | A : FCM et notifications in-app | Projet Firebase à créer (T5) avant J6 |
| D7 | A : SMTP dédié | Brevo retenu (T3) |
| D8 | A : 8 caractères, majuscule, minuscule, chiffre | Règle appliquée côté app et dans Supabase Auth |
| D9 | B : stock quantitatif | Module Stock ajouté au MVP (section 7.2) ; questions S1 à S5 ci-dessous |
| D10 | A : écran « Compléter mon profil » en Thème B | Maquette soumise avant d'être codée |
| D11 | B : prototype 3D après l'éditeur 2D | Séquence du dossier conservée ; 2 à 3 semaines de plus au total |
| T1 | Samsung Galaxy S22 Ultra, Android 16 | Appareil haut de gamme ; appareil modeste de référence : Itel, Android 12, 32 Go |
| T2 | Projet Supabase gratuit créé | Suffit pour dev et staging ; plan payant à prévoir avant la production |
| T3 | Brevo, avec un domaine | Domaine d'envoi fasosoft.com, nom d'expéditeur « MON MOOD. » |
| T4 | GitHub disponible | Dépôt kouratoussaint/monmood, déjà créé, public par choix |
| T7 | Admin Web hébergé chez FasoSoft | Hébergement mutualisé : site statique déployé par FTP depuis GitHub Actions, avec règle de réécriture pour les routes |
| T8 | Logo à fournir | Bloque la sortie du J2, pas son démarrage |
| M9 | Ville, quartier, secteur, repère | Pas de position GPS dans le modèle d'adresse |
| M12 | Rôles du dossier confirmés | Super admin, manager, designer, production, livraison, caissier |

### Questions de suivi

- **S1.** Stock de quoi : les articles vierges par variante (taille × couleur) seulement, ou aussi les consommables (films DTF, encres, papier de sublimation) ?
- **S2.** Quand le stock baisse-t-il : réservation à la confirmation de commande, puis sortie au lancement en production ?
- **S3.** Stock insuffisant : la commande est-elle bloquée, ou acceptée avec un délai annoncé ?
- **S4.** Un seul lieu de stockage (l'atelier) ?
- **S5.** Faut-il une alerte de réapprovisionnement par variante ?
- **T1-bis.** Itel sous Android 12, 32 Go : reçu. Version minimale supportée : Android 8.0.
- **T3.** fasosoft.com : reçu.
- **T4.** kouratoussaint/monmood : reçu.
- **T7.** Hébergement mutualisé : reçu. Sous-domaine de l'admin décidé plus tard, avant le premier déploiement.

## 1. Rapport de compréhension

MON MOOD. vend des produits physiques personnalisés (textiles, casquettes, sacs, mugs, gourdes, coques, objets promotionnels) au Burkina Faso, en FCFA. Le client compose son visuel sur smartphone Android ; l'atelier vérifie, fabrique, livre et encaisse à la réception.

### Chaîne de valeur

1. Le client choisit un produit et une variante (taille, couleur), puis un parcours : modèle prédéfini personnalisable ou création libre.
2. Il compose dans l'éditeur 2D, zone par zone, sur des surfaces définies en millimètres.
3. Il vérifie le rendu en aperçu 3D (ou 2D de repli), enregistre, reprend, duplique ses créations.
4. Le serveur calcule le devis à partir de règles versionnées ; le client confirme la commande (unité ou série), en livraison ou retrait.
5. Un contrôle technique automatique classe chaque article : PASS, WARNING, BLOCK ou HUMAN\_REVIEW\_REQUIRED.
6. Une revue humaine est obligatoire. Elle approuve, refuse avec motif ou demande une correction ; toute correction qui change le design ou le prix repasse par l'accord du client.
7. L'atelier prépare le paquet de production, fabrique, contrôle la qualité, puis livre ou met à disposition.
8. Un rôle autorisé saisit l'encaissement ; la commande est clôturée.

### Acteurs

Sept rôles métier cumulables : super administrateur, manager, designer, responsable production, responsable livraison, caissier, client. Les permissions sont granulaires, configurables et vérifiées côté serveur. L'administration existe sur Android et sur le Web avec les mêmes données, règles et permissions.

### Sous-systèmes (Lot 07)

- **Design Engine** : éléments, calques, transformations, versions, sauvegarde.
- **Zone Engine** : géométrie physique, contraintes, compatibilités techniques.
- **Preview Engine** : rendu 2D et projection 3D.
- **Pricing Engine** : devis serveur versionnés.
- **Production Engine** : contrôle, revue humaine, livrables atelier.

### Contraintes structurantes

- Le serveur est l'unique autorité pour le prix, les permissions, les transitions de statut et la validation de fabrication.
- Téléphones Android modestes et réseau instable : brouillons locaux, reprise après interruption, requêtes idempotentes, aucune opération commerciale hors ligne.
- Les paramètres atelier (machines, logiciel, formats, DPI, profils ICC, tarifs, compatibilités) sont inconnus : ils doivent être configurables et ne jamais être codés en dur.
- Le moteur 3D sera choisi après un prototype mesuré ; un aperçu 2D de repli est obligatoire.

### Inventaire des références visuelles

Deux paires de planches sont des copies exactes (empreinte MD5 identique) et deux planches utilisent l'identité violette non retenue.

| Fichier | Contenu | Usage comme référence |
| --- | --- | --- |
| 03\_Identite/01 Design System V1 | Tokens, typographies, composants, statuts, icônes, navigation, animations | Référence principale, tamponnée « Validé » |
| 03\_Identite/02, 04, 05 | Logo et icône violet/corail, palette #635BFF | Contradictoire (voir D1) |
| 03\_Identite/03 | Logo « M couronné », violet #6A00FF, jaune | Contradictoire, non retenu |
| 02\_Maquettes/02, 11, 13 | Authentification, 6 écrans, états des champs, messages système | Référence, tamponnées « Validé » |
| 02\_Maquettes/01, 07 | Parcours complet client + admin Android + Web (Thème B) | Référence, sauf bouton Google |
| 02\_Maquettes/03 (= 08) | Admin Android ADM-06 à ADM-10 | Référence |
| 02\_Maquettes/05 | Admin Android ADM-11 à ADM-15 | Référence |
| 02\_Maquettes/04 (= 09), 10 | Admin Web (vue complète et tableau de bord détaillé) | Référence |
| 02\_Maquettes/06, 12 | Parcours client en thème violet | Contenu fonctionnel seulement |

Les données de démonstration (« M. KOURA Issa », « 1 245 000 FCFA », « Poitrine centrale 28 × 36 cm », frais « Ouagadougou 1 000 FCFA ») ne seront jamais reprises comme données réelles. Elles pourront servir de jeu de démonstration en staging, marqué comme tel.

## 2. Périmètre MVP

Le MVP couvre le parcours complet, de l'inscription à l'encaissement, sur Android (client + admin) et sur le Web (admin). Tout ce qui dépend d'une information atelier non confirmée est livré sous forme configurable, sans valeur inventée.

| Domaine | Inclus dans le MVP | Exclu ou ultérieur |
| --- | --- | --- |
| Authentification | E-mail et mot de passe, vérification obligatoire, renvoi du lien avec délai, changement d'adresse, mot de passe oublié, acceptation des CGU et de la politique de confidentialité | Google Sign-In, double authentification, connexion par SMS ou WhatsApp |
| Profil | Nom, prénom, WhatsApp (après inscription), avatar facultatif, adresses multiples, préférences sons/haptique | Suppression de compte en libre-service (à confirmer, voir Q-J4) |
| Catalogue | Catégories, produits, variantes taille/couleur, photos, recherche, filtres, favoris, disponibilité commerciale, stock quantitatif par variante (D9) | Avis clients |
| Personnalisation | Modèles prédéfinis versionnés, création libre, multi-zones, texte, image/logo, formes, déplacement, redimensionnement, rotation, duplication, suppression, calques (ordre, visibilité, verrou), annuler/rétablir, guides et alertes de zone | Édition directe sur la 3D, polices importées par le client, effets avancés |
| Brouillons | Autosave local, synchronisation, reprise après fermeture forcée, duplication, suppression, versions immuables pour devis et commandes | Partage public d'une création |
| Aperçu | 3D (rotation, zoom, faces, couleur du support, projection du design) si le prototype est validé ; aperçu 2D de repli dans tous les cas | Réalité augmentée |
| Tarification | Devis serveur à partir de règles versionnées (base, surface, zone, technique, préparation, couleurs/écrans, quantité, options, livraison), aperçu du calcul côté admin | Codes promo, remises avancées, groupes tarifaires |
| Commandes | Panier, livraison ou retrait, récapitulatif, confirmation idempotente, commandes unitaires et en série, suivi, demandes de modification avec accord client | Commande sans compte |
| Contrôle et production | Contrôle automatique, revue humaine obligatoire, tâches de production, contrôle qualité, paquet de production téléchargeable | Export prêt à imprimer définitif (après audit atelier), intégration RIP |
| Livraison | Zones et frais configurables, statuts, affectation d'un livreur, preuve ou note de remise | Suivi GPS en temps réel |
| Paiement | Encaissement à la réception saisi par un rôle autorisé, reçu, solde restant, annulation tracée | Orange Money, Moov Money, Wave, carte |
| Notifications | In-app et push sur les événements de commande, paramétrage des modèles de messages | WhatsApp Business, SMS (à confirmer) |
| Administration | Tous les modules sur Android et Web : tableau de bord, commandes, clients, catalogue, zones, modèles, tarifs, production, fichiers, livraisons, paiements, statistiques, utilisateurs et permissions, notifications, paramètres | Exports comptables, BI avancée |
| Qualité | Réseau instable, bouton retour Android, états de chargement/erreur/succès, sons et haptique paramétrables, réduction des animations, accessibilité | Mode sombre, multilingue |

**Hypothèse retenue :** l'application est en français uniquement au MVP. Les textes seront néanmoins externalisés pour permettre une traduction ultérieure.

## 3. Décisions validées

Ces décisions sont figées : aucune ne sera modifiée sans ton accord explicite. La colonne « Source » renvoie au document qui la fixe.

| Domaine | Décision | Source |
| --- | --- | --- |
| Marché | Burkina Faso, montants en FCFA | Dossier maître §2 |
| Plateformes | Android prioritaire ; administration sur Android et Web | Dossier §2, Registre |
| Stack mobile | Flutter / Dart | Registre, Lot 06 §2 |
| Stack Web | React / TypeScript / Vite | Registre, Lot 06 §2 |
| Backend | Supabase : PostgreSQL, Auth, Storage, Realtime au besoin, Edge Functions, RPC SQL | Registre, Dossier §12 |
| Outillage | GitHub et GitHub Actions ; environnements dev, staging, production | Lot 06 §2 et §11 |
| Sécurité | RLS sur toutes les tables exposées, refus par défaut, permissions vérifiées côté serveur, aucune clé service\_role côté client, fichiers privés par URL signée, audit des actions sensibles | Lot 06 §7 |
| Transactions | Prix, commande, version tarifaire, transitions et encaissements atomiques, avec clés d'idempotence | Lot 06 §8 |
| Identité | Nom « MON MOOD. », signature « Crée ton style. Affiche ton mood. », Thème B Dynamique & Moderne | Dossier §3, Registre |
| Palette | Orange #FF7A00, noir #111827, blanc cassé #F9FAFB, gris clair #E5E7EB, succès #10B981 ; couleurs fonctionnelles erreur #EF4444, alerte #F59E0B, information #3B82F6, accent #8B5CF6, désactivé #9CA3AF | Dossier §3, Design System V1 |
| Typographies | Poppins (titres, boutons) ; Inter (textes, données) | Dossier §3, Design System V1 |
| Tokens | Grille d'espacement 4 px ; rayons 6/10/12/16 px ; trois niveaux d'ombre | Design System V1 |
| Animations | Micro-interactions 100–150 ms ; feedback 150–200 ms ; transitions 180–250 ms ; succès 250–350 ms ; respect de la réduction des animations | Dossier §13 |
| Navigation client | Accueil, Boutique, Créer, Commandes, Profil | Dossier §5, Design System |
| Authentification | E-mail et mot de passe, vérification obligatoire, réinitialisation ; WhatsApp collecté après inscription ; Google Sign-In non validé | Dossier §6, Registre |
| Techniques | Sublimation (principale), DTF, sérigraphie, flex ; aucune compatibilité universelle supposée | Dossier §8, Lot 07 §7 |
| Tarification | Logique mixte configurable et versionnée ; calcul serveur ; prix figé à la confirmation | Dossier §8, Lot 07 §8 |
| Contrôle | Contrôle automatique (PASS, WARNING, BLOCK, HUMAN\_REVIEW\_REQUIRED) puis revue humaine obligatoire | Dossier §9, Lot 07 §9–10 |
| Commande confirmée | Non modifiable par le client ; demande de modification, analyse, nouveau récapitulatif, accord explicite | Dossier §10, Lot 08 §5 |
| Paiement MVP | À la réception ou à la livraison uniquement ; paiements en ligne non affichés | Dossier §10, Lot 08 §12 |
| Stock | Stock quantitatif par variante, décidé le 13 décembre 2026 (D9), en plus de la disponibilité commerciale | Dossier §10, Lot 08 §8 |
| Éditeur | Repère local normalisé 0..1 converti en mm ; document de création JSON versionné ; original importé conservé à part | Lot 07 §3, §4, §11 |
| 3D | Rotation, zoom, faces, couleur ; synchronisation 2D vers 3D ; pas d'édition directe ; moteur choisi après prototype ; repli 2D | Lot 07 §6 |
| Production | Fichiers de production distincts des aperçus ; PNG, SVG, PDF seulement candidats ; pas d'Illustrator, Corel ou RIP imposé | Dossier §9, Lot 07 §10 |
| Historique | Aucune suppression de l'historique de commandes ou de production ; archivage logique | Lot 06 §6, Lot 08 §2 |
| Statistiques | Ventes commandées et sommes encaissées toujours distinguées | Dossier §10, Lot 08 §14 |
| Definition of Done | Code relu, tests passants, autorisations vérifiées, erreurs traitées, logs non sensibles, documentation, accessibilité, test sur Android modeste, validation en staging | Registre |

## 4. Contradictions et risques

Vingt et une contradictions ont été relevées entre documents, planches d'identité et maquettes ; aucune ne bloque l'architecture, mais C1, C13 et C17 conditionnent le jalon 2. Selon la règle de lecture du dossier maître, une décision validée prévaut sur une maquette.

### Contradictions et incohérences

| # | Constat | Sources | Proposition |
| --- | --- | --- | --- |
| C1 | Les fichiers « logo officiel » 04 et 05 sont violet #635BFF et corail #FF6B4A ; le Design System et les maquettes Thème B utilisent un M orange et noir. | 03\_Identite/04, 05, 06\_NOTICE vs 01 Design System | Le Design System fait foi ; demander le fichier source du logo orange (D1). |
| C2 | La planche 03 présente une troisième identité (M couronné, violet #6A00FF, jaune #FFC700). | 03\_Identite/03 | L'écarter comme référence. |
| C3 | Les planches 06 et 12 reprennent le parcours client en thème violet. | 02\_Maquettes/06, 12 | Contenu fonctionnel seulement, jamais visuel. |
| C4 | Bouton « Continuer avec Google » présent sur plusieurs planches. | Maquettes 01, 06, 07, 12 vs Dossier §6 | Non implémenté ; écrans fondés sur 02, 11, 13. |
| C5 | Règles de mot de passe divergentes ; « Se souvenir de moi » présent seulement en 02. | Maquettes 02, 11, 13 | Voir D8 ; session persistante par défaut, sans case à cocher. |
| C6 | L'écran « Compléter mon profil » n'existe qu'en thème violet. | Maquette 12 | Version Thème B à valider (D10). |
| C7 | Onglet « Stocks » et colonne de quantités dans le catalogue Web. | Maquettes 04 / 09 vs Lot 08 §8 | Stock quantitatif retenu (D9) ; disponibilité conservée. |
| C8 | Rôles affichés « Support », « Catalogue », « Production », « Livraison » ; le dossier liste manager, designer, caissier. | Maquettes 05, 04 vs Lot 08 §3 | Rôles configurables ; matrice initiale à valider (Q-M12). |
| C9 | « Sécurité : mot de passe, sessions, 2FA » dans les paramètres. | Maquette 05 (ADM-15) | 2FA hors MVP sauf décision contraire. |
| C10 | Bouton « Nouvelle commande » côté admin : commande saisie pour un client, non spécifiée. | Maquettes 04, 10 | À confirmer (Q-M7). |
| C11 | Onglet « Groupes » dans la gestion des clients, non spécifié. | Maquette 03 (ADM-09) | Hors MVP sauf usage précisé. |
| C12 | Menu « Modèles 3D » dans l'admin Web. | Maquette 10 | Gestion des assets 3D après choix du moteur (ADR-004). |
| C13 | Trois vocabulaires de statuts : 15 statuts internes, badges admin (En attente, À vérifier, Validée…), frise client (Commande reçue, Vérification de la création, En confection…). | Lot 08 §4, maquettes 01, 04, 12 | Statut interne unique + correspondance client (section 7.5). |
| C14 | « Marquer comme prête » proposé depuis « En production », ce qui saute le contrôle qualité. | Maquette 04 (détail commande) | Boutons générés depuis les transitions autorisées par le serveur. |
| C15 | Le tableau de bord affiche un seul « Chiffre d'affaires ». | Maquettes 04, 05, 10 vs Lot 08 §14 | Deux indicateurs : ventes commandées et sommes encaissées. |
| C16 | Étape « Paiement » dans le tunnel de commande. | Maquettes 01, 07 | Une seule option affichée : paiement à la réception. |
| C17 | Texte blanc sur orange et sur vert sous le seuil de contraste WCAG AA. | Toutes les planches vs Dossier §3 | Voir D2. |
| C18 | La note de tarification fait dépendre les suppléments du type de contenu (texte, image, logo), absent du Lot 07. | Maquette 03 (ADM-08) | À confirmer (Q-M4). |
| C19 | L'aperçu 3D propose toutes les couleurs de support, y compris foncées, alors que la compatibilité dépend de la couleur et de la technique. | Maquettes 01, 12 vs Lot 07 §7 | Filtrer les couleurs selon les compatibilités configurées. |
| C20 | Deux paires de planches sont des copies exactes. | 03 = 08, 04 = 09 (MD5) | Aucune action, signalé pour le classement. |
| C21 | Notes obsolètes : NOTE\_IMPORTANTE dit le dossier maître absent, 04\_Technique/README dit les lots à ajouter ; ils sont présents. Le Lot 05 est « clôturé » mais seules 02, 11, 13 et le Design System portent le tampon « Validé ». | 01\_Dossier, 04\_Technique, Dossier §14 | Confirmer quelles planches sont validées. |

### Risques

| # | Risque | Effet possible | Mesure proposée |
| --- | --- | --- | --- |
| R1 | La 3D sature les téléphones modestes. Thermion (Filament) ne cible Android qu'en arm64 ; flutter\_scene repose sur Flutter GPU, encore en préversion. | Plantages, lenteur, appareils 32 bits exclus | Prototype comparatif mesuré en J5 ; repli 2D toujours disponible. |
| R2 | Écart de rendu entre l'éditeur Flutter et le fichier de production (polices, mise en page du texte). | Pièce imprimée différente de la validation client | Rendu canonique unique + tests de parité (ADR-009). |
| R3 | Polices sans licence d'impression commerciale. | Risque juridique | Catalogue fermé de polices sous licence OFL ou achetée. |
| R4 | Traitement d'images trop lourd pour les Edge Functions (2 s de CPU, 256 Mo). | Erreurs 546 | Pas de rendu lourd en Edge Function ; traitement côté admin ou worker dédié. |
| R5 | Images volumineuses sur réseau lent et forfaits data coûteux. | Abandon, coûts pour le client | Vignettes, WebP, cache, compression avant envoi. |
| R6 | E-mail de vérification non reçu ou en spam. | Inscription bloquée | SMTP dédié, SPF/DKIM/DMARC, renvoi et changement d'adresse. |
| R7 | Push dépendant de Firebase. | Nouveau fournisseur à gérer | ADR-010 ; in-app via Realtime en complément. |
| R8 | Informations atelier tardives. | Pilote bloqué au J9 | Tout paramètre atelier configurable ; audit atelier planifié avant J8. |
| R9 | Deux interfaces admin complètes (Android et Web). | Effort UI quasi doublé | Logique entièrement serveur ; composants partagés par plateforme. |
| R10 | Données personnelles (WhatsApp, adresses, images) soumises à la loi burkinabè sur la protection des données. | Non-conformité | Faire valider CGU et politique par un juriste (Q-J1 à Q-J3). |
| R11 | Clients important des logos ou images protégés. | Contrefaçon engageant l'atelier | Clause CGU ; motif de refus dédié en revue humaine. |
| R12 | Doubles soumissions sur réseau instable. | Commandes ou encaissements en double | Clés d'idempotence, contraintes d'unicité, transactions. |
| R13 | Plan Supabase inadapté (projets gratuits mis en pause, stockage et bande passante images). | Interruption, surcoûts | Plan payant en production ; budget à confirmer (Q-T2). |

## 5. Informations restant à confirmer

Trente-neuf questions sont ouvertes. Les comptes et environnements (T1 à T4, T7, T8) sont nécessaires dès J2 ; la structure du devis (M1 à M3) doit être connue avant J6. Les autres réponses peuvent arriver progressivement : chaque paramètre concerné sera configurable et vide tant qu'il n'est pas confirmé.

### Atelier

| # | Question | Impact | Requis avant |
| --- | --- | --- | --- |
| A1 | Machines : marque, modèle, largeur utile, technologie | Contrôles techniques, exports | J8 |
| A2 | Supports et matières traités ; couleurs compatibles par technique | Matrice de compatibilité | J4 (donnée), J6 (blocage) |
| A3 | Logiciel pilotant chaque machine | Format des exports | J8 |
| A4 | Formats d'entrée, DPI minimal par procédé, profils ICC, mode couleur, transparence, fonds perdus, repères | Contrôle technique, paquet de production | J8 |
| A5 | Fichiers séparés par couleur, zone ou article ? | Structure du paquet | J8 |
| A6 | Tarifs : prix de base, préparation, minimums, surface, zone, technique, paliers, remises, reprises, annulation | Règles tarifaires réelles | J6 (staging), J9 (prod) |
| A7 | Délais annoncés par produit et technique | Affichage client | J6 |
| A8 | Zones, frais et délais de livraison | Configuration livraison | J6 |
| A9 | Dimensions réelles des zones de chaque produit, en mm (celles des maquettes sont fictives) | Zone Engine | J4 |
| A10 | Qui fournit les photos par face et les modèles 3D des produits ? | Aperçu 2D/3D | J5 |

### Métier

| # | Question | Impact | Requis avant |
| --- | --- | --- | --- |
| M1 | Qui choisit la technique : le client, une règle automatique, ou l'atelier en revue ? | Devis, tunnel de commande | J6 |
| M2 | La surface facturée est-elle la zone entière, la boîte englobante du design, ou un format normalisé (A4, A3) ? | Moteur de tarification | J6 |
| M3 | Commande en série : un design décliné en plusieurs tailles ou couleurs sur une même ligne ? Données variables par pièce (noms, numéros) ? Quantité minimale ? | Modèle de commande | J6 |
| M4 | Le type de contenu (texte, image, logo) change-t-il le prix ? | Règles tarifaires | J6 |
| M5 | Durée de validité d'un devis | Expiration des devis | J6 |
| M6 | Jusqu'à quel statut le client peut-il annuler, et avec quels frais ? | Transitions de statut | J6 |
| M7 | L'équipe peut-elle saisir une commande pour un client (comptoir, téléphone) ? | Commande assistée | J7 |
| M8 | Format du numéro de commande (#MM-000125 ou #MM-1024) | Séquence | J6 |
| M9 | Format d'adresse : ville, quartier ou secteur, repère, position GPS ? Villes desservies ? | Modèle d'adresse | J2 |
| M10 | Canaux de notification en plus du push et de l'in-app : WhatsApp, SMS, e-mail ? | Fournisseurs | J6 |
| M11 | Le bouton « Contacter » du suivi ouvre-t-il WhatsApp de l'atelier ? Quel numéro ? | Paramètres | J6 |
| M12 | Rôles réels de l'équipe et matrice initiale des permissions | Seed des rôles | J2 |
| M13 | Liste des polices proposées dans l'éditeur | Licences, rendu | J4 |
| M14 | Formats et taille maximale des images importées ; politique sur les logos de marques | Validation des imports | J4 |
| M15 | Modes réels de remise à la réception : espèces seulement, ou aussi mobile money remis au livreur ? | Enregistrement des encaissements | J8 |
| M16 | Preuve de livraison ou de retrait : photo, code, signature, simple note ? | Module livraison | J8 |

### Technique et comptes

| # | Question | Impact | Requis avant |
| --- | --- | --- | --- |
| T1 | Appareils de référence pour les tests : modèles, mémoire, version Android minimale | Cible de performance | J2 |
| T2 | Plan Supabase, région d'hébergement, budget mensuel | Environnements | J2 |
| T3 | Fournisseur SMTP et domaine d'envoi des e-mails | Vérification d'e-mail | J2 |
| T4 | Organisation GitHub, accès, relecteurs des pull requests | CI, revues | J2 |
| T5 | Projet Firebase pour les notifications push | Push | J6 |
| T6 | Compte Google Play Console et identifiant d'application | Publication | J9 (test interne dès J3) |
| T7 | Hébergement de l'admin Web (non spécifié au dossier) | Déploiement | J2 |
| T8 | Fichier source du logo orange (SVG ou PNG haute définition) | Identité | J2 |
| T9 | Taille de l'équipe et date cible de lancement | Planning | Validation de cette proposition |

### Juridique

| # | Question | Impact | Requis avant |
| --- | --- | --- | --- |
| J1 | Rédaction et validation des CGU et de la politique de confidentialité | Écran d'inscription | J2 (staging), J9 (prod) |
| J2 | Formalités auprès de l'autorité burkinabè de protection des données, à vérifier par un juriste | Conformité | J9 |
| J3 | Durées de conservation des images clients, brouillons inactifs et commandes | Purges planifiées | J8 |
| J4 | Suppression de compte : Google Play l'exige pour les applications qui permettent d'en créer un. Je recommande de l'inclure au MVP. | Profil, conformité Play Store | J9 |

## 6. Proposition d'architecture technique

Toute la logique métier vit dans PostgreSQL (tables, RLS, fonctions RPC transactionnelles). Les applications Flutter et React sont des clients typés sans pouvoir de décision. Les Edge Functions ne traitent que ce qui sort de la base : push, validation de fichiers, intégrations futures.

&#91;embedded content: Architecture cible · clients, Supabase, services externes\]

Les deux applications n'écrivent jamais directement dans les tables critiques : elles appellent les mêmes fonctions RPC, qui vérifient la permission et les règles avant d'écrire.

### 6.1 Principes

1. Le serveur est l'unique autorité pour le prix, les permissions, les transitions et la validation de fabrication.
2. Les tables critiques (commandes, devis, paiements, revues, événements) sont en lecture seule pour les clients : toute écriture passe par une fonction RPC qui contrôle la permission, valide l'entrée et écrit l'audit dans la même transaction.
3. La logique de domaine est testable sans interface : métier en SQL (pgTAP), éditeur en Dart pur.
4. Les paramètres atelier sont des données de configuration versionnées, jamais des constantes de code.
5. Le hors-ligne se limite au catalogue en cache et aux brouillons. Devis, commande, transition et encaissement exigent le réseau.
6. L'admin Android et l'admin Web appellent exactement les mêmes RPC.

### 6.2 Backend Supabase

| Brique | Rôle | Exemples |
| --- | --- | --- |
| PostgreSQL + RLS | Source de vérité. Schéma public exposé sous RLS ; schéma private non exposé (audit, idempotence, fonctions internes). | Tables métier, contraintes, triggers d'audit |
| PostgREST | Lectures et écritures simples autorisées par RLS | Profil, adresses, brouillons, favoris, catalogue |
| RPC PL/pgSQL | Opérations critiques et atomiques. SECURITY DEFINER, search\_path vide, contrôle de permission en première ligne. | compute\_quote, place\_order, transition\_order, submit\_review, record\_payment, request\_order\_change, respond\_change\_proposal, publish\_template\_version, publish\_pricing\_rule\_set, set\_user\_roles |
| Edge Functions (Deno) | E/S externes et contrôles de fichiers, sans calcul lourd | send-push (FCM), validate-upload (type réel, dimensions, poids, empreinte), production-package (manifeste + URL signées) |
| Storage | Fichiers publics du catalogue et fichiers privés | Voir section 7.4 |
| Realtime | Mises à jour poussées | Statut de commande côté client, notifications, compteurs admin |
| Auth | E-mail et mot de passe, SMTP dédié, liens de vérification ouverts dans l'app (Android App Links) | Inscription, vérification, réinitialisation |
| pg\_cron | Tâches planifiées | Expiration des devis, purge des brouillons orphelins, relances |

### 6.3 Application Android (Flutter)

- **Structure** : organisation par fonctionnalité, couches présentation, application, domaine, données (Lot 06 §3).
- **État et navigation** : Riverpod ; go\_router avec liens profonds depuis les notifications ; bouton retour géré par PopScope (avertissement si l'éditeur a des modifications non enregistrées, double appui pour quitter).
- **Données** : supabase\_flutter ; cache et brouillons dans SQLite via drift ; jetons de session dans le stockage sécurisé Android.
- **Éditeur** : package Dart pur mm\_design\_engine (modèle de document, commandes annulables, géométrie mm ↔ 0..1, contraintes de zone) et rendu par CustomPainter.
- **Aperçu** : une interface ProductPreview, avec l'implémentation 2D de repli dès J4 et l'implémentation 3D après l'ADR-004.
- **Administration** : module admin dans le même APK, affiché selon les permissions renvoyées par le serveur. Ce filtrage est ergonomique ; la sécurité reste assurée par RLS et RPC.
- **Images** : compression et redimensionnement avant envoi, vignettes servies au catalogue, cache disque.

### 6.4 Administration Web (React)

- Vite, React, TypeScript strict, React Router, TanStack Query (cache, reprises), supabase-js.
- Validation des formulaires par zod, schémas générés depuis les contrats partagés.
- Tables de données avec TanStack Table ; graphiques avec Recharts ; tokens du Design System en variables CSS générées.
- Moteur de rendu canonique TypeScript utilisé pour la revue humaine et le paquet de production (ADR-009).
- Site statique sans aucun secret : clé publique anon et jeton de session uniquement.

### 6.5 Flux critiques

**Passer commande**

1. Le client confirme son panier ; l'app génère une clé d'idempotence conservée localement jusqu'à la réponse.
2. L'app appelle place\_order avec le panier, le mode de remise, l'adresse et la clé.
3. Dans une seule transaction, le serveur vérifie propriétaire, disponibilité et compatibilités, verrouille les versions de création, recalcule le devis avec les règles actives (le prix envoyé par l'app est ignoré), crée la commande avec ses instantanés, journalise RECEIVED et planifie le contrôle technique.
4. Un rejeu avec la même clé renvoie la même commande, sans doublon.

**Changer un statut** : transition\_order vérifie la transition dans la table des transitions autorisées, la permission requise et les préconditions (APPROVED exige une revue humaine approuvée et aucun résultat BLOCK). Il écrit l'événement et l'audit ; Realtime prévient les écrans concernés.

**Encaisser** : record\_payment exige la permission payments.record et une clé d'idempotence, met à jour le solde, émet un reçu numéroté. Une erreur se corrige par annulation tracée, jamais par suppression.

**Sauvegarder un brouillon** : chaque modification est enregistrée localement, puis synchronisée dès que le réseau revient, avec un numéro de révision. Si le serveur porte une révision plus récente (autre appareil), les deux versions sont conservées et le client choisit.

### 6.6 Protocole du prototype 3D

| Candidat | Principe | Atouts | Points de vigilance |
| --- | --- | --- | --- |
| model\_viewer\_plus | WebView avec model-viewer, fichiers GLB | Mature, textures modifiables à chaud | Mémoire de la WebView, délai de mise à jour de texture |
| Thermion | Moteur Filament natif, glTF | Rendu PBR de qualité | Android arm64 uniquement, poids de l'APK, projet jeune |
| flutter\_scene | Flutter GPU (Impeller) | Intégration native Flutter | Pré-version, canal master requis : non retenu pour la production, à surveiller |
| Repli 2D | Photos par face et projection du design | Aucun risque de performance | Rendu moins immersif |

Mesures sur deux appareils de référence (T1) et un milieu de gamme, avec le même modèle de t-shirt : temps de chargement, fluidité en rotation, mémoire maximale, poids ajouté à l'APK, délai de synchronisation 2D vers 3D, compatibilité 32 bits, stabilité sur 30 minutes. Les seuils d'acceptation seront fixés avec toi une fois les appareils connus.

### 6.7 Sécurité

- RLS sur toutes les tables du schéma public ; privilèges d'écriture révoqués pour anon et authenticated sur les tables critiques.
- Fonctions SECURITY DEFINER : search\_path vide, noms qualifiés, contrôle de permission puis validation des entrées.
- Storage : politiques fondées sur le préfixe de chemin égal à l'identifiant de l'utilisateur, et pour l'équipe sur la relation à une commande ; URL signées de courte durée.
- Imports : taille maximale, vérification du type réel du fichier côté serveur, limitation de fréquence.
- Audit par triggers sur les tables sensibles et par événements explicites dans les RPC.
- Secrets dans les environnements GitHub ; service\_role réservé aux Edge Functions et aux jobs de migration.
- Analyse automatique de sécurité et de performance de la base (advisors Supabase) et recherche de secrets (gitleaks) dans la CI.
- Aucune donnée personnelle sensible stockée en clair sur le téléphone en dehors des jetons, conservés dans le stockage sécurisé.

### 6.8 Registre des ADR

Les fiches complètes (contexte, décision, alternatives, conséquences) seront créées dans docs/adr dès l'ouverture du dépôt, avec le statut ci-dessous.

| ADR | Sujet | Proposition | Statut |
| --- | --- | --- | --- |
| 001 | Architecture Flutter, React, Supabase | Stack du dossier, logique métier centralisée en base | Validé, à consigner |
| 002 | Identité, rôles, permissions | Tables RBAC et fonction has\_permission lue par RLS et RPC ; aucun rôle dans le JWT au MVP, pour une révocation immédiate | Proposé |
| 003 | Document de création JSON | schema\_version, zones, éléments à boîte explicite (x, y, largeur, hauteur, rotation en 0..1 de la zone), texte ajusté dans sa boîte, assets référencés par identifiant ; JSON Schema validé des deux côtés | Proposé |
| 004 | Moteur 3D | Choix après le protocole 6.6 | À prototyper |
| 005 | Formats et pipeline de production | Paquet de production au MVP, export final après audit atelier | En attente atelier |
| 006 | Cache et synchronisation | drift, révisions, conflits non destructifs | Proposé |
| 007 | Paiements en ligne futurs | Interface fournisseur côté serveur, rien d'affiché au MVP | Différé |
| 008 | Moteur de tarification | Fonctions PL/pgSQL appelées en RPC | Proposé (D4) |
| 009 | Rendu canonique et parité | Rendu TypeScript canonique pour revue et production ; Flutter pour l'édition ; tests de parité sur jeux de référence ; mêmes fichiers de polices | Proposé |
| 010 | Notifications | In-app par table et Realtime ; push par Firebase Cloud Messaging | Proposé (D6) |
| 011 | État et navigation Flutter | Riverpod, go\_router | Proposé |
| 012 | Contrats partagés | JSON Schema comme source, génération Dart et TypeScript ; types de base générés par la CLI Supabase | Proposé |
| 013 | E-mails transactionnels | SMTP dédié, domaine authentifié (SPF, DKIM, DMARC) | Proposé (D7) |
| 014 | Hébergement de l'admin Web | Hébergement statique à choisir | À décider (T7) |

## 7. Schéma initial de la base de données

Le schéma compte 51 tables réparties en 12 modules, dont le module Stock ajouté par l'arbitrage D9. Il reprend les tables de départ du Lot 06, avec quatre écarts justifiés en 7.3. Les colonnes listées sont les colonnes structurantes ; les migrations ajouteront contraintes, index et commentaires.

### 7.1 Conventions

- Identifiants UUID ; colonnes created\_at, updated\_at (trigger) et created\_by sur toutes les tables métier.
- Archivage logique par archived\_at ; aucune suppression physique de l'historique de commandes, de production ou de paiement.
- Montants en entiers FCFA (le franc CFA n'a pas de subdivision) ; colonne currency = XOF sur devis et commandes pour l'avenir.
- Dimensions physiques en millimètres, numeric(8,2) ; coordonnées normalisées 0..1 dans le document JSON.
- Statuts stables en types enum PostgreSQL ; listes configurables (rôles, permissions, transitions) en tables.
- Instantanés jsonb pour figer produit, adresse et détail de prix au moment de la commande.
- Noms techniques en anglais (snake\_case) ; libellés français dans les interfaces.

### 7.2 Tables par module

| Module | Table | Colonnes structurantes | Accès |
| --- | --- | --- | --- |
| Identité | profiles | id (= auth.users), first\_name, last\_name, whatsapp\_e164, avatar\_path, status, profile\_completed\_at, terms\_version, terms\_accepted\_at, preferences | Client : sa ligne. Équipe : customers.read |
| Identité | addresses | user\_id, label, city, district, landmark, details, phone, latitude, longitude, is\_default | Propriétaire ; équipe via commande |
| Identité | roles, permissions, role\_permissions, user\_roles | code, name, module ; granted\_by, granted\_at | Lecture équipe ; écriture par RPC (roles.manage, users.manage) |
| Catalogue | categories | parent\_id, slug, name, position, status, image\_path | Public si publié |
| Catalogue | products | category\_id, slug, name, description, product\_kind, status | Public si publié |
| Catalogue | product\_variants | product\_id, sku, size, color\_name, color\_hex, material, availability, position | Public si publié |
| Catalogue | product\_media | product\_id, variant\_id, kind (photo, face\_front, face\_back, face\_left, face\_right, model\_3d), path, position | Public si publié |
| Catalogue | favorites | user\_id, product\_id | Propriétaire |
| Personnalisation | techniques | code (sublimation, dtf, screen\_print, flex), name, active | Public |
| Personnalisation | variant\_technique\_rules | variant\_id, technique\_code, status (allowed, review\_required, forbidden), notes | Public ; écriture zones.manage |
| Personnalisation | personalization\_zones | product\_id, variant\_id, code, name, face, width\_mm, height\_mm, origin\_x\_mm, origin\_y\_mm, rotation\_deg, safe\_margin\_mm, allowed\_element\_types, constraints, version, status | Public si active |
| Personnalisation | zone\_techniques | zone\_id, technique\_code | Public |
| Personnalisation | templates, template\_versions, template\_targets | code, status, current\_version\_id ; version\_no, document, locked\_elements, published\_at (immuable après publication) ; produit, variante, zone | Public si publié ; écriture templates.manage |
| Personnalisation | assets | owner\_id, kind, bucket, path, mime, width\_px, height\_px, bytes, sha256, scan\_status | Propriétaire ; équipe si lié à une commande |
| Personnalisation | creations | owner\_id, product\_id, variant\_id, template\_version\_id, title, status, current\_version\_id, revision | Propriétaire |
| Personnalisation | creation\_versions | creation\_id, version\_no, document, schema\_version, preview\_paths, locked\_at (immuable une fois verrouillée) | Propriétaire ; équipe si commandée |
| Personnalisation | creation\_version\_metrics | creation\_version\_id, zone\_id, bbox\_w\_mm, bbox\_h\_mm, area\_mm2, color\_count, element\_count, min\_effective\_dpi | Calculée par le serveur uniquement |
| Tarification | pricing\_rule\_sets | version\_no, status (draft, active, retired), effective\_from, published\_by ; une seule active | pricing.read |
| Tarification | pricing\_rules | rule\_set\_id, kind (base\_price, surface, zone\_fee, technique\_setup, technique\_unit, color\_count, screen\_count, quantity\_tier, option, delivery, minimum\_charge), scope, params, priority | pricing.read ; publication par RPC |
| Tarification | options | code, name, scope, active | Public |
| Tarification | price\_quotes | user\_id, rule\_set\_id, input, lines, total\_fcfa, currency, expires\_at (immuable) | Propriétaire ; équipe |
| Commandes | carts, cart\_items | user\_id ; creation\_version\_id, variant\_id, quantity, size\_breakdown, options | Propriétaire |
| Commandes | orders | number, customer\_id, status, fulfillment\_mode, address\_snapshot, delivery\_zone\_id, quote\_id, rule\_set\_id, items\_total\_fcfa, delivery\_fee\_fcfa, total\_fcfa, paid\_fcfa, idempotency\_key, assignee\_id, placed\_at | Client : lecture des siennes. Équipe : orders.read. Écriture par RPC |
| Commandes | order\_items | order\_id, product\_snapshot, variant\_id, creation\_version\_id, quantity, size\_breakdown, technique\_by\_zone, unit\_price\_fcfa, line\_total\_fcfa, price\_detail | Comme orders |
| Commandes | order\_events | order\_id, from\_status, to\_status, actor\_id, comment, client\_visible (ajout seul) | Client : événements visibles. Équipe |
| Commandes | order\_status\_transitions | from\_status, to\_status, permission\_code, preconditions | Équipe ; configuration |
| Commandes | change\_requests | order\_id, requested\_by, message, status, proposed\_creation\_version\_id, proposed\_quote\_id, price\_delta\_fcfa, decided\_by, client\_decision\_at | Client : les siennes. Équipe |
| Commandes | order\_notes | order\_id, author\_id, body, internal | Équipe ; client si non interne |
| Contrôle | technical\_checks | order\_item\_id, creation\_version\_id, result (PASS, WARNING, BLOCK, HUMAN\_REVIEW\_REQUIRED), findings, rules\_version | Client : résultat simplifié. Équipe |
| Contrôle | human\_reviews | order\_item\_id, reviewer\_id, decision (approved, rejected, correction\_requested), client\_reason, internal\_notes | Client : motif. Équipe : reviews.perform |
| Production | production\_jobs | order\_item\_id, technique\_code, zone\_id, quantity, status (to\_prepare, ready, in\_progress, quality\_control, done, blocked), assignee\_id, due\_at, instructions | production.read |
| Production | production\_files | job\_id, kind (package, manifest, source, preview, print\_file), bucket, path, format, checksum, generated\_by | production.files |
| Production | quality\_checks | job\_id, result, defects, rework\_count, checked\_by | production.read ; quality.record |
| Livraison | delivery\_zones | name, cities, active, lead\_time\_note, instructions | Public si active |
| Livraison | deliveries | order\_id, mode, status (to\_organize, awaiting\_pickup, out\_for\_delivery, delivered, failed, returned), courier\_id, scheduled\_at, delivered\_at, proof\_note, proof\_path | Client : la sienne. deliveries.manage |
| Paiement | payments | order\_id, amount\_fcfa, method, reference, received\_at, received\_by, status (recorded, voided), void\_reason, idempotency\_key | Client : lecture. Écriture par RPC (payments.record) |
| Paiement | payment\_receipts | payment\_id, number, issued\_at, pdf\_path | Comme payments |
| Notifications | notifications | user\_id, type, title, body, data (lien profond), read\_at | Destinataire |
| Notifications | notification\_templates, device\_tokens | code, channel, title\_tpl, body\_tpl ; user\_id, token, platform, last\_seen\_at | notifications.manage ; propriétaire |
| Système | app\_settings | key, value, updated\_by | Selon la clé ; settings.manage |
| Système | private.audit\_logs | actor\_id, action, entity, entity\_id, before, after, created\_at (ajout seul) | audit.read par RPC |
| Système | private.idempotency\_keys | key, user\_id, operation, response, created\_at | Interne |

**Module Stock (arbitrage D9).** Les quantités vivent dans deux tables ; un mouvement n'est jamais modifié, une erreur se corrige par un mouvement d'ajustement. Les règles de réservation et de sortie attendent les réponses S1 à S5.

| Module | Table | Colonnes structurantes | Accès |
| --- | --- | --- | --- |
| Stock | stock\_levels | variant\_id, on\_hand, reserved, reorder\_threshold, updated\_at | Équipe : stock.read ; écriture par RPC uniquement |
| Stock | stock\_movements | variant\_id, kind (receipt, reservation, release, issue, adjustment, return), quantity, order\_item\_id, reason, actor\_id, created\_at (ajout seul) | Équipe : stock.read ; création par RPC (stock.manage) |

### 7.3 Écarts avec la liste du Lot 06

| Écart | Raison |
| --- | --- |
| creation\_elements remplacée par le document JSON et creation\_version\_metrics | Un éditeur riche se sérialise mieux en document versionné (ADR-003). Les métriques utiles au prix et au contrôle sont recalculées par le serveur, jamais reçues de l'app. |
| product\_availability remplacée par une colonne availability sur product\_variants | La disponibilité commerciale reste une colonne ; les quantités sont suivies dans le module Stock (D9). |
| Frais de livraison portés par pricing\_rules (kind delivery) | Ils sont versionnés et figés avec le reste du devis ; delivery\_zones ne décrit que la géographie. |
| Tables ajoutées : techniques, variant\_technique\_rules, zone\_techniques, options, carts, order\_status\_transitions, order\_notes, product\_media, favorites, template\_targets, assets, notification\_templates, device\_tokens, app\_settings, idempotency\_keys | Elles portent des besoins explicites des lots 07 et 08 et des maquettes. |

### 7.4 Espaces de stockage

| Bucket | Contenu | Accès |
| --- | --- | --- |
| catalog-public | Photos produits, photos par face, modèles 3D publiés | Lecture publique ; écriture catalog.manage |
| template-assets | Ressources des modèles prédéfinis | Lecture authentifiée ; écriture templates.manage |
| user-uploads | Imports clients originaux, sous un préfixe égal à l'identifiant du client | Propriétaire ; équipe si une commande les référence |
| creation-previews | Aperçus par face des créations | Propriétaire ; équipe si commandée |
| production | Paquets et fichiers de production | production.files uniquement |
| admin-exports | Exports administratifs | exports.run |
| avatars | Photos de profil | Propriétaire ; customers.read |

### 7.5 Statuts de commande

Un statut interne unique fait foi ; la frise client et les badges admin en sont dérivés. Les transitions sont des données (order\_status\_transitions), donc ajustables sans redéploiement.

| Statut interne | Libellé client | Déclenché par |
| --- | --- | --- |
| RECEIVED | Commande reçue | Système (place\_order) |
| TECHNICAL\_CHECK, HUMAN\_REVIEW | Vérification de la création | Système |
| CORRECTION\_REQUESTED | Correction demandée | reviews.perform |
| APPROVED, PRODUCTION\_PREPARATION, IN\_PRODUCTION, QUALITY\_CONTROL | En confection | reviews.perform, puis production.manage |
| READY | Prête | quality.record (contrôle conforme) |
| READY\_FOR\_PICKUP | Prête au retrait | deliveries.manage |
| OUT\_FOR\_DELIVERY | En livraison | deliveries.manage |
| DELIVERED, COLLECTED | Livrée, Retirée | deliveries.manage |
| DELIVERY\_FAILED, RETURNED | Livraison à reprogrammer | deliveries.manage |
| CLOSED | Terminée | Système quand la remise est faite et le solde nul |
| CANCELLED | Annulée | orders.cancel ; client selon la règle M6 |

&#91;embedded content: Cycle de vie d'une commande · statuts internes\]

La revue humaine est le seul passage vers la fabrication ; une correction renvoie au contrôle technique une fois la nouvelle version acceptée par le client.

### 7.6 Permissions et rôles

Trente permissions (dont stock.read et stock.manage, ajoutées par D9) couvrent les actions listées au Lot 08 §3 : catalog.manage, zones.manage, templates.manage, templates.publish, pricing.read, pricing.manage, pricing.publish, orders.read, orders.manage, orders.cancel, reviews.perform, production.read, production.manage, production.files, quality.record, deliveries.manage, payments.record, payments.void, customers.read, customers.manage, users.manage, roles.manage, stats.read, stats.finance, notifications.manage, settings.manage, audit.read, exports.run.

Matrice initiale proposée, à valider avec la liste réelle des rôles (M12) :

| Capacité | Super admin | Manager | Designer | Production | Livraison | Caissier |
| --- | --- | --- | --- | --- | --- | --- |
| Catalogue et zones | Oui | Oui | Lecture | Lecture | Non | Non |
| Modèles (créer, publier) | Oui | Oui | Oui | Lecture | Non | Non |
| Tarifs (modifier, publier) | Oui | Oui | Non | Non | Non | Lecture |
| Commandes (lecture) | Oui | Oui | Oui | Oui | Oui | Oui |
| Revue humaine | Oui | Oui | Oui | Oui | Non | Non |
| Production et fichiers | Oui | Oui | Lecture | Oui | Non | Non |
| Contrôle qualité | Oui | Oui | Non | Oui | Non | Non |
| Livraisons | Oui | Oui | Non | Non | Oui | Lecture |
| Enregistrer un encaissement | Oui | Oui | Non | Non | À confirmer | Oui |
| Annuler un encaissement | Oui | Oui | Non | Non | Non | Non |
| Clients | Oui | Oui | Lecture | Lecture | Lecture | Lecture |
| Statistiques financières | Oui | Oui | Non | Non | Non | Oui |
| Utilisateurs et rôles | Oui | Non | Non | Non | Non | Non |
| Paramètres et audit | Oui | Lecture | Non | Non | Non | Non |

### 7.7 Modèle RLS

- **Refus par défaut** : RLS activée sur chaque table ; aucune politique ne signifie aucun accès.
- **Client** : accès aux lignes dont il est propriétaire (owner\_id ou user\_id égal à son identifiant), en lecture seule pour tout ce qui est commercial.
- **Équipe** : politiques fondées sur has\_permission, lue dans user\_roles et role\_permissions, jamais dans une donnée envoyée par l'app.
- **Catalogue public** : lecture limitée aux lignes publiées, pour les visiteurs comme pour les clients connectés.
- **Écritures critiques** : aucune politique d'insertion ou de modification sur commandes, devis, événements, revues et paiements ; seules les RPC écrivent.
- **Preuve** : une matrice de tests pgTAP couvre chaque rôle, chaque table et chaque opération, y compris les accès croisés entre deux clients.

## 8. Organisation du monorepo

Un dépôt GitHub unique, fidèle à l'arborescence du Lot 06, avec trois paquets partagés ajoutés : le moteur d'édition Dart, le moteur de rendu TypeScript et la génération des contrats. Melos orchestre la partie Dart, pnpm la partie TypeScript.

```text
mon-mood/
  apps/
    mobile/                      Flutter : client + module admin
      lib/
        core/                    config, erreurs, réseau, stockage local, sons/haptique
        design_system/           thème, composants Thème B, animations
        features/
          auth/ onboarding/ profile/ addresses/
          catalog/ favorites/ editor/ preview/
          cart/ checkout/ orders/ notifications/
          admin/                 dashboard, commandes, catalogue, zones,
                                 modèles, tarifs, production, livraisons,
                                 paiements, clients, utilisateurs, paramètres
      test/  integration_test/  assets/
    admin_web/                   React + TypeScript + Vite
      src/app/  src/features/  src/components/  src/services/
      tests/  e2e/
  packages/
    design_tokens/               source JSON unique → Dart + variables CSS
    api_contracts/               JSON Schema (document de création, payloads RPC)
                                 → modèles Dart + types et schémas zod TypeScript
    mm_design_engine/            Dart pur : document, commandes, géométrie, contraintes
    design_renderer_ts/          rendu canonique TypeScript (revue, production)
    test_fixtures/               créations de référence pour les tests de parité
  supabase/
    migrations/                  une migration par changement, jamais modifiée après fusion
    functions/                   send-push, validate-upload, production-package
    tests/                       pgTAP : RLS, RPC, tarification, transitions
    seed.sql                     référentiels techniques (rôles, permissions, techniques)
    seed_demo.sql                données fictives, staging uniquement
    config.toml
  docs/
    product/  ux/  architecture/  api/  security/  operations/  adr/
  .github/
    workflows/                   ci-db, ci-mobile, ci-web, deploy-staging, deploy-prod
    CODEOWNERS  pull_request_template.md
  scripts/                       génération des contrats et tokens, vérifications
  .env.example  .gitignore  README.md  SECURITY.md
```

### Règles du dépôt

- Branche main protégée : fusion par pull request relue, CI verte obligatoire.
- Commits conventionnels et petites pull requests, une par tâche d'un lot.
- Les fichiers générés (types, tokens) sont produits par la CI et vérifiés : une divergence fait échouer la build.
- Aucun secret dans le dépôt ; .env.example ne liste que des noms de variables.

### Intégration continue

| Workflow | Déclencheur | Contrôles |
| --- | --- | --- |
| ci-db | Changement sous supabase/ | Base locale Supabase, application des migrations depuis zéro, tests pgTAP, advisors sécurité et performance |
| ci-mobile | Changement sous apps/mobile ou packages Dart | Formatage, analyse statique, tests unitaires et widgets, tests golden, build APK |
| ci-web | Changement sous apps/admin\_web ou packages TS | Lint, vérification des types, Vitest, build, Playwright sur staging |
| ci-contracts | Changement sous packages/api\_contracts ou design\_tokens | Régénération et comparaison, tests de parité de rendu |
| security | Chaque pull request | gitleaks, audit des dépendances |
| deploy-staging | Fusion sur main | Migrations staging, Edge Functions, admin Web, APK de test interne |
| deploy-prod | Tag de version + validation manuelle | Mêmes étapes en production |

### Environnements

| Environnement | Supabase | Usage |
| --- | --- | --- |
| dev | Instance locale (CLI Supabase) | Développement et tests automatisés |
| staging | Projet dédié | Démonstrations de jalon, recette, données fictives |
| production | Projet dédié, plan payant | Exploitation réelle |

## 9. Lots et jalons

Neuf jalons, alignés sur le registre et sur l'ordre A à H du dossier maître, pour environ 31 à 43 semaines. Cette estimation suppose un développeur à temps plein assisté, hors attente des réponses atelier ; elle sera recalée dès que T9 sera connu. Le prototype 3D suit l'éditeur 2D, comme prévu au dossier (D11), et le catalogue intègre le stock (D9).

&#91;embedded content: Jalons J2 à J9 · trois points de décision\]

Trois décisions conditionnent la suite : ton accord sur l'architecture, le choix du moteur 3D avant la tarification, et l'audit atelier avant la production.

1. **J1 — Architecture validée** (en cours)
   - Contenu : ce document, les fiches ADR, tes réponses aux décisions D1 à D11.
   - Sortie : ton accord explicite. Aucune implémentation avant.
2. **J2 — Fondations et authentification** (3 à 4 semaines)
   - Contenu : monorepo, CI, projets Supabase dev et staging, SMTP, migrations identité, rôles, permissions, audit et RLS ; tokens et composants de base du Design System (Flutter et React) ; les 6 écrans d'authentification, la complétion du profil et les adresses ; coquilles admin Android et Web avec gestion des utilisateurs et des rôles.
   - Démonstration : inscription, vérification d'e-mail, profil complété sur l'appareil de référence ; menus admin différents selon le rôle.
   - Sortie : matrice RLS verte, aucun secret détecté, CI verte.
3. **J3 — Catalogue** (4 à 6 semaines, stock inclus)
   - Contenu : catégories, produits, variantes, médias, disponibilité, stock par variante et mouvements ; Accueil, Boutique, recherche, filtres, fiche produit, favoris ; catalogue admin Android et Web ; cache hors ligne.
   - Démonstration : un produit créé sur l'admin Web apparaît sur le téléphone en réseau lent.
4. **J4 — Personnalisation 2D** (6 à 8 semaines)
   - Contenu : zones et compatibilités côté admin, modèles versionnés, mm\_design\_engine, éditeur complet, imports validés, autosave, synchronisation et reprise, aperçu 2D de repli, rendu TypeScript et tests de parité.
   - Démonstration : création, fermeture forcée de l'app, reprise intacte ; modèle republié sans altérer une création existante.
5. **J5 — Prototype 3D validé** (2 à 3 semaines, après J4)
   - Contenu : mesures du protocole 6.6, ADR-004, intégration du moteur retenu ou confirmation du repli 2D.
   - Sortie : ta décision sur la base des mesures.
6. **J6 — Tarification et commandes** (5 à 6 semaines)
   - Contenu : règles tarifaires versionnées et leur administration, compute\_quote, panier, tunnel de commande, place\_order idempotent, suivi client, demandes de modification, notifications in-app et push.
   - Démonstration : commande de bout en bout avec un prix serveur reproductible ; une soumission rejouée après coupure ne crée aucun doublon.
7. **J7 — Administration** (4 à 5 semaines)
   - Contenu : gestion des commandes avec transitions pilotées par le serveur, contrôle technique automatique, revue humaine, clients, tableaux de bord avec définitions des indicateurs, notifications et paramètres.
   - Démonstration : une même commande traitée en partie sur Android, en partie sur le Web.
8. **J8 — Production, livraison et encaissement** (4 à 5 semaines)
   - Contenu : tâches de production, paquet de production, contrôle qualité, livraisons, encaissements, reçus, soldes, statistiques financières.
   - Démonstration : une commande menée jusqu'à CLOSED ; un rapport qui distingue montant commandé et montant encaissé.
9. **J9 — Pilote atelier et lancement** (3 à 4 semaines)
   - Contenu : audit atelier et ADR-005, exports vérifiés sur machine réelle, campagne de performance sur appareils modestes, audit de sécurité, test fermé sur Google Play puis mise en production.
   - Sortie : pilote atelier réussi et ta validation de lancement.

À chaque jalon, je livrerai : la liste des fichiers modifiés, les commandes de lancement, les variables d'environnement nécessaires (sans valeur secrète), les tests exécutés et leurs résultats, les limites connues et les tâches suivantes. Un jalon n'est déclaré terminé qu'après démonstration sur staging et respect de la Definition of Done.

## 10. Plan de tests et de validation

Chaque règle critique est prouvée au plus près de l'endroit où elle s'applique : la sécurité et le métier en base, l'éditeur en Dart pur, les parcours en bout en bout. La CI exécute tout sauf les campagnes sur appareils physiques, menées à chaque jalon.

### Niveaux de test

| Niveau | Outils | Portée | Quand |
| --- | --- | --- | --- |
| Base de données | pgTAP via la CLI Supabase | Matrice RLS (rôle × table × opération), RPC, transitions autorisées et interdites, tarification reproductible, idempotence, contraintes | Chaque pull request |
| Domaine éditeur | dart test, tests par propriétés | Conversion mm ↔ 0..1 sans déformation, annuler/rétablir, contraintes de zone, migration de schéma de document | Chaque pull request |
| Interface mobile | Tests widgets, tests golden | Composants du Design System, états chargement/erreur/succès, navigation et bouton retour | Chaque pull request |
| Interface Web | Vitest, React Testing Library | Composants, formulaires, garde de permissions | Chaque pull request |
| Contrats | Validation JSON Schema | Documents de création et payloads RPC identiques côté Dart et TypeScript | Chaque pull request |
| Parité de rendu | Rendu Dart et TypeScript sur jeux de référence, comparaison d'images | Écart de rendu entre l'éditeur et le paquet de production | Chaque pull request touchant l'éditeur ou le rendu |
| Bout en bout mobile | integration\_test et Patrol sur émulateur et appareils de référence | Inscription, création, commande, suivi, admin Android | Chaque jalon |
| Bout en bout Web | Playwright sur staging | Parcours admin complets | Fusion sur main |
| Sécurité | gitleaks, audit des dépendances, advisors Supabase, tests d'intrusion ciblés | Secrets, appels API directs avec rôles falsifiés, accès croisés, chemins de stockage, faux types de fichiers | CI, puis audit en J9 |
| Performance | Profils Flutter, émulation réseau 2G/3G et coupures, mesures mémoire | Démarrage, fluidité de l'éditeur, 3D, consommation de données, gros fichiers | Chaque jalon sur appareils de référence |
| Accessibilité | Contrôle de contraste, TalkBack, agrandissement du texte | Contrastes, zones tactiles d'au moins 48 dp, libellés, réduction des animations | Chaque jalon |
| Conformité visuelle | Captures comparées aux maquettes, liste de contrôle par écran | Écarts avec les planches validées | Chaque jalon |
| Recette atelier | Commandes réelles en pilote | Fichiers vérifiés sur logiciel et machine réels | J9 |

### Critères d'acceptation tracés

Chaque critère des documents de référence devient au moins un test automatisé ou une vérification de recette identifiée.

| Critère | Source | Preuve |
| --- | --- | --- |
| Un client ne voit que ses commandes, créations, adresses et fichiers | Lot 08 §16, Lot 06 §7 | pgTAP : deux clients, accès croisés refusés sur chaque table et bucket |
| Un rôle sans permission échoue aussi par appel API direct | Lot 08 §16, Dossier §16 | pgTAP et tests REST avec jeton de chaque rôle |
| Les transitions interdites sont rejetées | Lot 08 §16 | pgTAP sur toute la table des transitions |
| Aucune fabrication sans revue humaine approuvée | Lot 07 §12, Lot 08 §16 | pgTAP : APPROVED impossible sans revue ; E2E admin |
| Prix recalculé côté serveur et reproductible avec sa version de règles | Lot 07 §12 | pgTAP : même entrée et même version donnent le même total ; prix client ignoré |
| Commande confirmée non modifiable par le client ; modification avec historique et accord | Lot 08 §16 | pgTAP et E2E du flux de demande de modification |
| Encaissement traçable et réservé aux rôles autorisés | Lot 08 §16 | pgTAP, vérification de l'audit |
| Rapports distinguant valeur commandée et argent encaissé | Lot 08 §16 | Tests des requêtes statistiques sur jeu de données contrôlé |
| Dimensions en mm exactes, conversion sans déformation | Lot 07 §12 | Tests par propriétés du moteur Dart |
| Éléments maintenus dans les limites de zone | Lot 07 §12 | Tests du moteur et contrôle technique serveur |
| Rendus 2D et 3D correspondants | Lot 07 §12 | Tests de parité et revue visuelle sur appareil |
| Brouillon restauré après fermeture forcée | Lot 07 §12, Dossier §16 | E2E mobile avec arrêt forcé du processus |
| Modèle republié sans altérer les créations existantes | Lot 07 §12 | pgTAP sur l'immutabilité des versions |
| Incompatibilité technique bloquante | Lot 07 §12 | pgTAP du contrôle technique |
| Mêmes règles sur Android et Web | Lot 08 §16 | Une seule API ; E2E croisé Android puis Web |
| Paiement à la réception uniquement | Dossier §16 | Revue d'écran et absence de tout fournisseur en ligne actif |
| Aucun secret dans le client ou le dépôt | Dossier §16 | gitleaks, inspection de l'APK et du bundle Web |
| Tests sur appareils modestes et réseau instable | Dossier §16 | Campagne de performance à chaque jalon |
| Exports vérifiés sur logiciel et machine réels | Lot 07 §12 | Recette atelier en J9 |

### Décision attendue

Pour passer à l'implémentation du jalon 2, il me faut ton accord explicite sur cette architecture, tes réponses aux décisions D1 à D11, et au minimum les éléments T1 à T4, T7 et T8. Tant que cet accord n'est pas donné, aucun code de production ne sera écrit.
