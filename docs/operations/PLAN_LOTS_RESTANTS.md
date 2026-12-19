# Lots restants : ordre validé

Date : 19/12/2026 · Validé le 19/12/2026 à 11:35 (décision D110) · État de départ : `main` au commit 7e309db.

## A. Lots codés sans attendre d'élément extérieur

| Ordre | Lot | Contenu | Maquettes | État |
| --- | --- | --- | --- | --- |
| 1 | **R1 Console Web au niveau d'Android** | Aperçus client et commande (D106) sur Captures, Paiements, Livraisons, Retours, Statistiques › Clients ; nom du client (au lieu de « Client ») dans le journal des paiements et les retours, Android et Web ; glisser-déposer de la tournée des livraisons sur le Web (10.8) | Non : composants validés, écrans existants | Livré le 19/12/2026 (D111) |
| 2 | **R2 Photos dans les avis** (10.4) | Photos jointes par le client à son avis, affichées sur la fiche article, modérées dans la console ; stockage privé, effacées avec le compte | Oui, validées le 19/12/2026 | Livré le 19/12/2026 (D112) |
| 3 | **R3 Sons et animations sur la console Web** | Pendant Web de D108 et D109 pour la console | Non : intégré directement, à la demande du 19/12/2026 | Livré le 19/12/2026 (D116) |

## B. Lancement (jalon 9) : éléments à fournir

| Ordre | Lot | Contenu | Élément attendu |
| --- | --- | --- | --- |
| 4 | **9.4 et 10.9 Performance** | Mesures sur l'Itel (démarrage, défilement, photos, réseau lent), réglages après mesure | Téléphone Itel |
| 5 | **9.6 Production** | Projet Supabase de production, migrations, Brevo, Firebase, sauvegardes, aucune donnée de test | Plan Supabase payant (T2), clés de production |
| 6 | **9.5 Google Play** | Paquet AAB signé, fiche, captures, test fermé (sur la base de production) | Compte Google Play Console (T6) |
| 7 | **9.7 Pilote et lancement** | Premières commandes réelles accompagnées, corrections, validation du lancement | Lots 4 à 6 |

## C. À valider par l'utilisateur (hors code)

- Démonstrations sur téléphone des jalons 2 à 10, et de Mon compte, sons et animations (D108, D109) ; sons et animations de la console Web (D116).
- Relecture juridique (J1) et formalités ARCOD (J2) ; code Moov Money ; guide des tailles d'exemple ; politique de retour de 7 jours.
- Interrupteur général des e-mails aux clients (coupé au déploiement) ; suivi des clics Brevo désactivé pour les e-mails transactionnels.

## D. Après le lancement ou en pause

- Priorité 3 restante, **après le lancement** : parrainage, ventes en lot, cartes cadeaux, précommande. Chacune demande des règles métier et des maquettes.
- Personnalisation en pause (D20) : production, paquet de fabrication, contrôle qualité, audit atelier, ADR-005.
