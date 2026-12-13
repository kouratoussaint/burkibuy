# LOT 08 — Gestion commerciale et administration
Version 1.0 — Référence fonctionnelle

## 1. Objectif
Fournir aux équipes les outils pour traiter le parcours complet, de la commande à l'encaissement, sur Android et Web à travers un système central unique.

## 2. Règles structurantes
- Administration Android et Web ; mêmes données, API, statuts et permissions.
- Rôles cumulables et permissions configurables.
- Autorisations vérifiées côté serveur.
- Historique immuable des étapes critiques.
- La validation humaine précède toute fabrication.
- Paiement à la réception/livraison uniquement au lancement.

## 3. Rôles proposés
Super administrateur, manager/responsable, designer, responsable production, responsable livraison, caissier, client. Les permissions doivent être granulaires (lecture, création, modification, validation, annulation, export, encaissement, gestion des utilisateurs). Un utilisateur peut avoir plusieurs rôles. Journaliser les changements de rôles.

## 4. Gestion des commandes
Fonctions : liste, recherche, filtres, détail, historique, client, articles, variantes, quantités, créations, prix figé, livraison/retrait, notes internes, pièces jointes, statut et responsable.

Cycle de statuts recommandé : RECEIVED → TECHNICAL_CHECK → HUMAN_REVIEW → CORRECTION_REQUESTED (si besoin) → APPROVED → PRODUCTION_PREPARATION → IN_PRODUCTION → QUALITY_CONTROL → READY → OUT_FOR_DELIVERY ou READY_FOR_PICKUP → DELIVERED/COLLECTED → CLOSED. Prévoir CANCELLED et DELIVERY_FAILED/RETURNED selon règles. Les transitions autorisées sont définies côté serveur.

Chaque transition enregistre auteur, date, ancien/nouveau statut, commentaire et événement. Les statuts affichés au client peuvent être simplifiés, sans perdre l'état interne.

## 5. Demandes de modification
Après confirmation, le client soumet une demande. Un administrateur analyse l'impact sur design, coût, délai et production. Si le prix ou la création change, un nouveau récapitulatif est présenté au client. La modification n'est acceptée qu'après accord explicite. Conserver l'ancienne version.

## 6. Contrôle et validation des créations
Voir Lot 07. Les erreurs bloquantes empêchent l'approbation. Les avertissements sont documentés. Une revue humaine obligatoire est attribuée à un profil autorisé. Les motifs de refus/correction sont visibles par le client avec un langage clair.

## 7. Production
Créer des tâches de production par commande/article/technique/zone/quantité. Suivre responsable, échéance, statut, instructions et fichiers. Statuts : à préparer, prêt, en cours, contrôle qualité, terminé, bloqué. Enregistrer les défauts, reprises et validations qualité. Ne pas considérer le statut « terminé » comme une livraison.

## 8. Catalogue, variantes et disponibilité
Administrer catégories, produits, variantes, photos, descriptions, tailles, couleurs, prix de base, statut publié/brouillon et disponibilité. La disponibilité commerciale est distincte d'un stock physique. N'implémenter un inventaire quantitatif que si une décision métier ultérieure le demande.

## 9. Zones et modèles
Créer et maintenir les zones de personnalisation, mesures, compatibilités et contraintes. Gérer les modèles, leurs zones, produits compatibles, champs modifiables, statut brouillon/publié et version. La publication ne modifie pas les commandes existantes.

## 10. Tarification
Gérer les prix de base, suppléments, règles par surface/zone/technique, préparation, paliers de quantité, remises, options et livraison. Prévisualiser un calcul. Versionner les règles. Seul le moteur serveur calcule le prix autoritatif. Ne pas modifier rétroactivement les commandes confirmées.

## 11. Livraison et retrait
Configurer zones, frais, modes, délais indicatifs et instructions. Assigner un livreur/responsable si nécessaire. Suivre à organiser, attente retrait, en livraison, livré, échec et retour atelier. Enregistrer preuve ou note de remise selon le processus retenu.

## 12. Paiements et encaissements
Au MVP, paiement à la réception/livraison. Un rôle autorisé enregistre montant reçu, date, mode réel de remise, référence/reçu et utilisateur ayant encaissé. Empêcher un encaissement non autorisé et conserver l'audit. Distinguer montant commandé, montant encaissé et solde éventuel. Ne pas activer de paiement en ligne dans le MVP. Architecture extensible à de futurs prestataires sans les afficher comme actifs.

## 13. Clients et communication
Consulter profil, coordonnées, WhatsApp, adresses, commandes, créations et historique utile. Limiter l'accès selon rôle. Notifications sur événements importants : vérification/correction, validation, production, prêt, livraison, annulation. Les canaux et modèles de messages doivent être configurables ; ne pas exposer de données personnelles dans les notifications lock-screen inutilement.

## 14. Tableau de bord et statistiques
Indicateurs à définir précisément : commandes par statut/période, temps de traitement, production en cours, commandes à livrer, commandes livrées, nouveaux clients, ventes commandées, sommes encaissées, produits demandés. Les métriques financières doivent avoir des définitions documentées et ne pas confondre ventes et encaissements. Les chiffres présents dans les maquettes sont fictifs.

## 15. Audit et sécurité
Journaliser les changements de prix, permissions, utilisateurs, commandes, validation, production, livraison et encaissement. Restreindre les exports et fichiers sensibles. Les interfaces ne doivent pas pouvoir forcer un statut en appelant directement la base.

## 16. Tests d'acceptation
- Un client ne consulte que ses propres commandes.
- Un rôle sans permission ne peut pas exécuter l'action via API.
- Les transitions interdites sont rejetées côté serveur.
- La validation humaine est obligatoire.
- Une demande de modification conserve l'historique et exige l'accord client.
- L'encaissement est traçable et limité aux rôles autorisés.
- Les mêmes règles sont appliquées sur Android et Web.
- Les rapports distinguent valeur des commandes et argent encaissé.
