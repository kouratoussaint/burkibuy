# Jalon 10 — Standards internationaux : plan

Date : 15/12/2026 · Origine : retour utilisateur « UX 4/10, UI 6/10 » et audit `AUDIT_UX_2026-12-15.md`.

## Décisions du 15/12/2026

| # | Question | Réponse |
| --- | --- | --- |
| D22 | Méthode | Maquettes v2 d'abord, validées avant tout code |
| D23 | Références | AliExpress et Jumia |
| D24 | Priorités | Notifications et suivi ; recherche et accueil ; finition et fiche article (le paiement en ligne intégré n'est pas prioritaire) |
| D25 | Paiement mobile | Afficher, pour chaque moyen, le numéro marchand et un code court USSD cliquable (Orange Money, Moov Money), réglés par la boutique ; pas d'intégration d'un compte marchand |
| D26 | Preuve de paiement (15/12, 22:29) | Le client envoie une **capture de la transaction**, et non une référence. Il a le choix entre « Prendre une photo » et « Choisir une image ». L'équipe valide la capture (encaissement et reçu) ou la refuse avec un motif |
| D28 | Console (15/12, 22:39) | « La priorité est mise sur l'application » : la console Android de l'équipe passe avant la console Web ; 12 écrans Android proposés |
| D27 | Maquettes v2 | « J'aime bien le nouveau design » : application v2 approuvée, sauf le changement D26 ; console d'administration v2 proposée le 15/12, à valider |

## Maquettes v2

Le canevas https://claude.ai/artifact/3CV1oZ6UYyhakfkVTANcRr contient une rangée « Maquettes v2 », générée par `design-monmood/gen/v2.py`. Elle comprend 11 écrans :
- système de design ;
- accueil, recherche, résultats, filtres ;
- fiche article (haut et bas) ;
- commande reçue et paiement mobile ;
- suivi ;
- notifications (avec l'aperçu push) ;
- compte.

Statut : application v2 **approuvée** (D27). Console d'administration v2 **proposée**, à valider. Elle compte 8 écrans Web (tableau de bord, commandes, fiche commande avec capture à vérifier, paiements à vérifier, livraisons par livreur, articles, éditeur d'article, accueil et bannières) et 12 écrans Android pour l'équipe, **prioritaires** (D28). Générateur : `design-monmood/gen/admin.py`.

## Lots (après validation des maquettes)

| Lot | Contenu | Critère d'acceptation |
| --- | --- | --- |
| 10.1 | Système de design v2 et finitions : composant prix (jamais tronqué), carte de hauteur fixe avec note, ventes et livraison, squelettes, états vides et erreurs, transitions, retours haptiques, accessibilité | Aucun texte tronqué à 360 dp et à 130 % ; libellés TalkBack ; contraste AA ; captures avant/après |
| 10.2 | Fiche article v2 : galerie avec miniatures et zoom, couleurs nommées, guide des tailles, stock restant et alerte de retour en stock, date de livraison estimée selon la ville, résumé paiement, retours et protection, avis avec photos et filtres, similaires, partage avec lien direct, barre d'achat | Toutes les informations d'achat sur la fiche |
| 10.3 | Recherche et accueil : recherche plein écran (suggestions, historique, tendances, tolérance aux fautes), filtres en feuille (prix, taille, couleur, note, offres), tri ; accueil avec bannières et sections gérées depuis l'admin, catégories illustrées, mentions de confiance, vus récemment, défilement infini | « tshrt nior » trouve « T-shirt noir » ; l'équipe change l'accueil sans nouvelle version |
| 10.4 | Notifications et suivi : push (Firebase), suivi WhatsApp au choix du client, centre de notifications par catégorie, suivi v2 (carte livreur, heure prévue, paiement, reçu PDF, retour ou échange, racheter), invitation à noter | Le client est prévenu à chaque étape hors de l'application |
| 10.5 | Paiement mobile par code court (D25, D26) : numéros et codes réglés dans Paramètres, codes cliquables après la commande et dans le suivi ; capture de la transaction (photo ou image de la galerie) envoyée par le client dans un stockage privé ; l'équipe la valide (encaissement et reçu, capture jointe) ou la refuse avec un motif, et le client peut en renvoyer une | Payer sans quitter le parcours ; aucun numéro inventé dans le code ; captures visibles seulement par le client et l'équipe autorisée |
| 10.6 | Compte v2 : raccourcis de commandes par étape, favoris avec alerte de prix, centre d'aide et FAQ, retours et réclamations | — |
| 10.8 | Console d'administration v2, **Android d'abord** (D28) : accueil, commandes, fiche commande, vérification de capture en plein écran, livraisons (confier), tournée du livreur, articles et éditeur (photo prise sur le téléphone), stock, accueil de la boutique, menu Plus selon le rôle, réglages du paiement mobile ; puis la console Web : menu par métier avec compteurs, recherche globale, tableau de bord « À traiter », commandes avec actions groupées, vérification des captures, livraisons par glisser-déposer, éditeur d'article avec aperçu, gestion de l'accueil | Après validation des maquettes de la console |
| 10.7 | Performance et pilotage : images redimensionnées, mesures sur l'Itel, suivi des plantages | Démarrage < 2,5 s sur l'Itel |

## Ce qu'il faut fournir

- **Pour 10.4** : le fichier Firebase (`google-services.json` et un compte de service) et un fournisseur WhatsApp Business.
- **Pour 10.5** : les numéros marchands et les codes courts exacts d'Orange Money et de Moov Money.
