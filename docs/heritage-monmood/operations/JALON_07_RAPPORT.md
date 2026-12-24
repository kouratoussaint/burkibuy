# Rapport du jalon 7 — Boutique (façon AliExpress, vendeur unique)

Date : 15/12/2026 · Lots 7.1 à 7.5, plus nettoyage, textes et design A · Plan : `JALON_07_PLAN.md` ·
Maquettes du design A : https://claude.ai/artifact/3CV1oZ6UYyhakfkVTANcRr

## Statut

**Développé, fusionné, déployé sur staging ; démonstration sur appareil à faire.**
Critère du plan : « je publie un T-shirt en promotion, un client le commande, la boutique confirme, le client laisse
un avis ». Il est couvert par les tests de la base (fichiers 18 à 21) et par le scénario de démonstration ci-dessous.

Ce jalon remplace en priorité le jalon 7 « Administration » du rapport de phase 1 (réorientation D20 du 15/12/2026).
La personnalisation (éditeur, modèles, 3D, contrôle technique, revue humaine) est **masquée, pas supprimée** :
interrupteur `features.personalization`, faux par défaut.

## Livré

| Lot | Contenu |
| --- | --- |
| Icône | Symbole du logo officiel, sans retouche, sur fond blanc : icône Android classique et adaptative, icône Google Play 512 px, favicon de l'admin Web. Validée par l'utilisateur |
| 7.1 | Prix de l'article et prix propre par variante ; promotion (prix barré, dates de début et de fin) ; devis, panier et commande des articles de la boutique sans grille tarifaire (la grille ne sert plus qu'aux frais de livraison par ville) ; saisie dans l'admin Android et Web |
| 7.2 | Accueil en sections (promotions, nouveautés, meilleures ventes sur 90 jours, tous les articles) ; tri par prix et nouveautés ; filtre « En promotion » ; RPC publique `shop_best_sellers` |
| 7.3 | Avis clients : note de 1 à 5 et commentaire facultatif, une fois la commande livrée ou retirée, un avis par article commandé, modifiable ou retirable ; moyenne sur les cartes, répartition et derniers avis sur la fiche ; modération (masquer avec un motif communiqué au client, remettre en ligne) dans l'admin Android et Web |
| Nettoyage | Retirés des menus : personnalisation (module admin, crédits des modèles 3D, vues par face) et modules admin pas encore livrés. L'admin Web s'ouvre sur le premier module disponible |
| Textes | Présentation au premier lancement adaptée à la boutique ; « atelier » remplacé par « boutique » dans tous les textes lus par les clients et l'équipe, messages du serveur et modèles de notification compris |
| Design A, lot 1 | Barre du bas Accueil, Boutique, Panier (avec le nombre d'articles), Commandes, Compte ; accueil façon AliExpress : recherche à bordure orange, raccourcis ronds, bannière « Ventes flash » avec compte à rebours, sections sur cartes blanches, « Recommandé pour vous » ; cartes d'article redessinées |
| Design A, lot 2 | Boutique : recherche toujours visible, onglets de catégories, pastilles Trier / En promotion / Taille / Couleur, nombre d'articles. Fiche article : grande photo avec boutons ronds, compte à rebours des promotions datées, prix en premier, couleurs, tailles, quantité, livraison, paiement, question sur WhatsApp, avis, barre « Ajouter au panier » + « Commander » |
| 7.4 | Parcours de la boutique : Reçue → Confirmée par la boutique → En préparation → Prête au retrait ou En livraison → Retirée ou Livrée, sans vérification de création. Stock réservé à la confirmation et sorti à la préparation. Une préparation sans stock suffisant est permise, avec une alerte. Une commande annulée libère sa réservation ou réintègre ses articles au stock. Messages client adaptés. Panier, validation et suivi au design A |
| 7.5 | Ce rapport et le scénario de démonstration |

Migrations du jalon : `20261215160000_prix_boutique` → `20261215260000_stock_preparation` (7 fichiers), toutes
déployées sur staging.

## Décisions et réponses du jalon

| # | Question | Réponse | Mise en œuvre |
| --- | --- | --- | --- |
| D20 | Priorité | « Une marketplace en priorité… comme AliExpress » ; vendeur unique ; prix par article, différent possible par variante ; promotions, avis, nouveautés et meilleures ventes ; personnalisation masquée | Lots 7.1 à 7.4 |
| D21 | Design | Proposition **A « Marché »** retenue parmi 3 propositions de 6 écrans | Design A lots 1 et 2, écrans du lot 7.4 ; logo, palette et polices inchangés, ajout du gris clair `surfaceMuted` #F3F4F6 |
| — | Vocabulaire | « Atelier » et « rayon » deviennent « boutique » | Textes, migration `20261215220000_libelles_boutique` |
| — | Logo et icône | « Le logo intégré est bon » | Question close |
| S-prép. | Préparation sans stock | « Autorise la préparation même sans stock » | Ce qui est en stock sort, le manque est libéré, alerte « Préparée sans stock suffisant » |
| S-réint. | Annulation après préparation | « On le réintègre automatiquement » | Mouvement d'entrée journalisé « Réintégration : commande … annulée » |

## Réglages provisoires (à confirmer par la boutique)

| Réglage | Valeur actuelle |
| --- | --- |
| M6 — Annulation par le client | Seulement tant que la commande est « reçue », sans frais |
| M8 — Numéro de commande | MM-000001, MM-000002… |
| Lieu de retrait | Vide : le client lit « Lieu de retrait communiqué par la boutique. » |
| Frais de livraison | Il faut une grille publiée contenant une règle « Livraison » ; sans elle, seul le retrait est proposé |

## Scénario de démonstration (APK staging, un téléphone + l'admin Web ou Android)

Préparation, côté équipe (compte manager ou super admin) :

1. Catalogue → un article publié avec ses photos, ses tailles et ses couleurs : prix 5 000, prix promotionnel
   4 000, fin de promotion demain → **Enregistrer**.
2. Catalogue → Stock : enregistrer la réception de **1** pièce pour une variante (ex. Noir · M).
3. Facultatif, pour tester la livraison : Tarification → ajouter une règle « Livraison » pour votre ville → Publier.

Client, sur le téléphone :

4. Premier lancement : les trois écrans de présentation parlent de la boutique.
5. Accueil : bannière orange « Ventes flash » avec compte à rebours, sections Ventes flash, Nouveautés et Meilleures
   ventes. Toucher la recherche : la Boutique s'ouvre, curseur dans le champ. Essayer les pastilles Trier et
   En promotion.
6. Fiche de l'article : prix 4 000 barré à 5 000 et −20 %, compte à rebours, choisir Noir · M et une quantité de
   **2** → **Ajouter au panier**.
7. Panier : « Vous économisez 2 000 FCFA » ; changer la quantité sur place → **Commander (2)**.
8. Validation : Retrait à la boutique (ou Livraison) → **Confirmer la commande** → « Commande MM-… reçue ».
9. Onglet Commandes → la commande : « La boutique va confirmer votre commande », frise à l'étape « Reçue ».

Équipe :

10. Cloche : « Nouvelle commande ».
11. Commandes → la commande → **Confirmer la commande**. Le client reçoit « Commande confirmée ». Avec 1 pièce en stock
    pour 2 commandées, l'équipe stock reçoit « Stock insuffisant… (manque 1) ».
12. **Passer à « En préparation »** : la pièce en stock sort, alerte « Préparée sans stock suffisant ».
13. **Prête au retrait** puis **Retirée** (ou En livraison puis Livrée).

Client :

14. Suivi : frise complète ; « Donner mon avis » sur l'article : 5 étoiles et un commentaire.
15. Fiche de l'article et carte de l'accueil : la note moyenne et l'avis apparaissent.

Équipe :

16. Avis clients : **Masquer** l'avis avec un motif (le client voit le motif dans son suivi), puis le remettre en
    ligne.
17. Facultatif : une seconde commande confirmée puis préparée, puis annulée avec un motif : Stock → historique de la
    variante : « Réintégration : commande … annulée ».

## Commandes

| Usage | Commande |
| --- | --- |
| Tests base | `su postgres -c "PGHOST=/var/run/postgresql bash scripts/db-test-local.sh"` |
| Tests Android | `flutter analyze && flutter test` (dans `apps/mobile`) |
| Tests Web | `pnpm typecheck && pnpm lint && pnpm test && pnpm build` (dans `apps/admin_web`) |
| Jetons de design | `node scripts/generate-tokens.mjs` après chaque formatage, `--check` avant commit |
| Migrations staging / APK | `git push origin HEAD:deploy/staging` / `git push origin HEAD:build/apk-staging` |

## Variables d'environnement

Aucune nouvelle. Aucune nouvelle dépendance.

## Tests à la clôture

| Suite | Résultat |
| --- | --- |
| Base (pgTAP) | 476 / 476 (21 fichiers, dont 4 nouveaux : 18 à 21) |
| Android | 236 / 236, analyse sans remarque |
| Admin Web | 65 / 65, typecheck, lint et build propres |
| CI GitHub | ci-db, ci-mobile, ci-web, security au vert sur main |

Couverts par les tests de la base : prix et promotions calculés par le serveur (dates comprises), commande sans
grille, meilleures ventes sans les commandes annulées, avis réservés aux articles reçus de son propre compte,
modération avec motif obligatoire, parcours de la boutique et étapes refusées (fabrication, mauvais mode de remise),
réservation, sortie, libération et réintégration du stock, alertes à l'équipe stock.

## Incidents

| Incident | Correction |
| --- | --- |
| Construction de l'APK refusée par Maven Central (429), lot 7.3 | Relance ; aucune modification du code |
| CI « Jetons à jour » en échec après la livraison des textes (jetons non régénérés après formatage) | Corrigé dans la livraison suivante ; régénération systématique |
| CI mobile : NDK téléchargé corrompu chez GitHub (lot 7.4) | Relance ; aucune modification du code |
| Nouveau logo PNG demandé mais jamais reçu | Icône faite avec le logo officiel, validée par l'utilisateur |

## Limites connues

- **Personnalisation en pause** (éditeur, modèles, 3D, contrôle technique, revue humaine) : code conservé, masqué.
- **Admin** : les écrans de l'équipe (Android et Web) gardent leur présentation ; le design A concerne l'espace client.
- **Écran Paramètres** (lieu de retrait, numéro WhatsApp, modes de remise, réglages provisoires) : non fait ; ces
  valeurs se changent en base.
- **Frais de livraison** : dépendent encore d'une grille tarifaire publiée avec une règle « Livraison ».
- **Canaux push, WhatsApp, SMS, e-mail** : activables, mais rien ne part tant que les fournisseurs ne sont pas branchés
  (fichier Firebase, fournisseurs WhatsApp et SMS, clé Brevo).
- **Clients et tableau de bord** (prévus au jalon 7 du rapport de phase 1) : non faits.
- **Démonstration sur appareil** et mesures de l'Itel : à faire.

## Suite (proposition, à valider)

Jalon 8 du rapport de phase 1 : production, livraison et encaissement. La production est en pause avec la
personnalisation. Proposition pour la boutique :

| Lot | Contenu |
| --- | --- |
| 8.1 | Écran Paramètres (Android et Web) : lieu de retrait, numéro WhatsApp, modes de remise, frais de livraison par ville sans passer par la grille, réglages M6 et M8 |
| 8.2 | Livraisons : affectation d'un livreur, liste du livreur, remise avec note ou preuve, échec et reprogrammation |
| 8.3 | Encaissements : paiement à la réception saisi par un rôle autorisé, reçu, solde, annulation tracée |
| 8.4 | Clients : liste, fiche, historique des commandes |
| 8.5 | Tableau de bord et statistiques : commandes, chiffre commandé et encaissé, meilleures ventes, stock en alerte, avec la définition de chaque indicateur |
| 8.6 | Clôture : une commande menée jusqu'à « Clôturée » ; un rapport qui distingue montant commandé et montant encaissé |

## Après la clôture : données de test (15/12/2026, demandé)

- 20 T-shirts de démonstration sur staging (4 catégories de test, 7 à 9 photos par article, prix, 8 promotions dont
  5 datées, variantes taille × couleur, XXL à +500, stock de démonstration), marqués `is_test`.
  Création : `public.seed_test_tshirts()` (rôle serveur uniquement), lancée par le workflow `seed-staging`
  (pousser sur `seed/staging`) qui dépose aussi les photos. Migration `20261215280000_donnees_test.sql`.
- Administration → **Données de test** (Android et Web, permission settings.manage) : choix de ce qu'on efface
  (commandes contenant des articles de test, avis, articles et photos, catégories) ; les articles commandés ne
  partent qu'avec leurs commandes ; les données réelles ne sont jamais touchées. 19 tests pgTAP.
