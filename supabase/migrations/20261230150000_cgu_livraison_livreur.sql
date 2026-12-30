-- CGU du 30/12/2026 (B94, accord de Toussaint à 08:47) : frais de livraison payés en espèces au livreur (article 8,
-- règle B87) ; affichage de l'avis avec photo ou anonyme (article 10, B88). Texte complet : docs/legal/cgu.md.
-- L'ancienne version reste dans l'historique. Chaque compte accepte la nouvelle version à sa prochaine ouverture.
with maj as (
  update public.legal_documents set version = '2026-12-30', published_at = now(), published_by = null, body = $legal$Bienvenue sur BurkiBuy. Ces conditions encadrent l'utilisation de l'application et du site BurkiBuy, ainsi que les achats que vous y faites auprès des boutiques présentes sur BurkiBuy. En créant un compte ou en passant commande, vous les acceptez. Lisez-les attentivement.

## 1. Qui sommes-nous

L'application et le site BurkiBuy sont édités et exploités par BURKIBUY. Ils ont été développés par FasoSoft.

- Nom légal : BURKIBUY
- Adresse : Ouagadougou, Burkina Faso
- E-mail : contact@burkibuy.com
- Téléphone et WhatsApp : +226 65 25 82 01
- Site web : burkibuy.com

Dans ces conditions, « BurkiBuy » ou « nous » désigne BURKIBUY, qui exploite la place de marché ; « la boutique » ou « le vendeur » désigne la boutique qui vend un article ; « vous » désigne la personne qui utilise l'application ou le site.

## 2. Ce que propose BurkiBuy

BurkiBuy est une place de marché en ligne. Elle réunit des boutiques tenues par des vendeurs, particuliers ou entreprises, ainsi que la boutique officielle BurkiBuy.

- Chaque article est vendu par une boutique. Son nom est indiqué sur la fiche de l'article, dans le panier, sur la commande et sur le reçu.
- La boutique qui vend est responsable de son article : description, photos, prix, choix proposés (taille, couleur, stockage, poids…), caractéristiques, disponibilité et conformité.
- BurkiBuy ne vérifie pas les articles avant leur mise en ligne. Les articles interdits par la loi ou par les règles des magasins d'applications sont interdits sur BurkiBuy. Vous pouvez signaler un article ou une boutique depuis l'application ou le site ; BurkiBuy peut retirer un article et suspendre une boutique.
- Le badge « Boutique vérifiée » signifie que BurkiBuy a contrôlé les pièces du vendeur (pièce d'identité, ou RCCM et IFU). Il ne garantit pas les articles.
- BurkiBuy fournit l'application et le site, encaisse les paiements mobiles faits à l'avance, suit les commandes et reste votre interlocuteur en cas de difficulté avec une boutique.

Les fonctions de création personnalisée, lorsqu'elles seront proposées, feront l'objet de conditions complémentaires.

## 3. Votre compte

- Pour commander, vous créez un compte avec une adresse e-mail valide et un mot de passe. Vous complétez ensuite votre profil : nom, prénom et numéro WhatsApp.
- Vous devez avoir au moins 18 ans, ou l'accord d'un parent ou d'un représentant légal.
- Les informations fournies doivent être exactes et à jour. Vous êtes responsable de la confidentialité de votre mot de passe et de l'usage de votre compte.
- Prévenez-nous sans délai en cas d'utilisation non autorisée de votre compte.
- Le même compte permet d'ouvrir une boutique. La vente est alors soumise, en plus, aux Conditions des vendeurs.
- Vous pouvez supprimer votre compte à tout moment depuis l'application (Compte → Réglages → Supprimer mon compte) ou en nous écrivant. Les effets de la suppression sont décrits dans la politique de confidentialité.

## 4. Articles et prix

- Les prix sont fixés par chaque boutique et indiqués en francs CFA (FCFA).
- Le prix d'un article peut dépendre du choix que vous faites : taille, stockage, poids, contenance, etc. Le prix affiché correspond au choix sélectionné. Une combinaison marquée « Indisponible » ne peut pas être commandée.
- Un prix barré indique le prix habituel de l'article pendant une promotion. Une promotion datée prend fin à la date affichée.
- Les frais de livraison dépendent de votre ville et de la boutique. Ils s'affichent, boutique par boutique, avant la confirmation de la commande.
- Le prix applicable est celui affiché au moment où vous confirmez la commande.
- Les photos sont fournies par la boutique. De légères différences de couleur peuvent exister selon l'écran utilisé.

## 5. Commande

1. Vous ajoutez au panier des articles d'une ou de plusieurs boutiques, puis vous choisissez la livraison ou le retrait.
2. Avant de confirmer, vous vérifiez le récapitulatif : articles, choix (taille, couleur…), quantités, prix, frais de livraison de chaque boutique et total.
3. En touchant « Confirmer la commande », vous passez une commande ferme. Vous recevez un numéro de commande (par exemple BB-000123). Une commande passée auprès de plusieurs boutiques est divisée en une part par boutique (BB-000123-1, BB-000123-2…), suivie séparément.
4. Chaque boutique confirme sa part. Elle peut la refuser en indiquant un motif : seule sa part est alors annulée, et vous êtes remboursé si elle était payée. Si une boutique ne répond pas, BurkiBuy peut la relancer, confirmer à sa place ou annuler sa part.

Une boutique ou BurkiBuy peut refuser ou annuler une commande pour un motif légitime, par exemple une adresse incomplète, un client injoignable, une erreur manifeste de prix ou une suspicion de fraude. Vous en êtes informé.

## 6. Annulation par le client

Vous pouvez annuler la part d'une boutique depuis l'application ou le site tant qu'elle n'est pas confirmée ; le bouton « Annuler » n'est proposé que dans ce cas. Au-delà, contactez BurkiBuy par WhatsApp ou par e-mail : nous ferons notre possible si la commande n'est pas encore partie.

## 7. Livraison et retrait

- **Qui livre** : selon la boutique et votre ville, la livraison est assurée par la boutique ou par BurkiBuy. Chaque boutique livre sa part de la commande, avec ses propres frais de livraison.
- **Délais indicatifs** à compter de la confirmation de la part de la boutique : 6 heures quand la boutique et vous êtes à Ouagadougou, 24 heures dans les autres cas. La date estimée s'affiche sur la fiche de l'article et dans le suivi. Pendant la livraison, le prénom du livreur et un bouton pour l'appeler ou lui écrire s'affichent dans le suivi.
- **Retrait** : chez la boutique, si elle le propose, au lieu indiqué, quand la commande est « Prête au retrait ».
- Les délais sont indicatifs. En cas d'absence ou si vous êtes injoignable, la livraison peut être reprogrammée. Après plusieurs tentatives sans succès, la commande peut être annulée.
- Vérifiez vos articles à la réception et signalez immédiatement tout problème visible au livreur ou à BurkiBuy.
- Une fois la commande reçue, confirmez-le avec le bouton « J'ai bien reçu ». Vous gardez ensuite votre droit de retour (article 9).

## 8. Paiement

- **À la réception** (livraison ou retrait), quand la boutique le propose : vous payez chaque boutique séparément, en espèces ou par un moyen qu'elle accepte, pour la commande passée sur BurkiBuy.
- **À l'avance** : vous payez à BurkiBuy, par Orange Money ou Moov Money, aux numéros marchands BurkiBuy affichés dans l'application ou sur le site, puis vous envoyez la capture de la transaction. Si votre commande réunit plusieurs boutiques, vous choisissez pour chacune de payer maintenant ou à la réception, quand elle le propose. Une boutique qui n'accepte pas le paiement à la réception ne reçoit votre commande qu'une fois votre paiement vérifié. BurkiBuy vérifie la capture : le paiement est enregistré et un reçu vous est remis, ou la capture est refusée avec un motif. BurkiBuy reverse ensuite à chaque boutique sa part.
- **Frais de livraison** : vous les payez en espèces au livreur, à la réception, pour chaque boutique qui vous livre. Ils ne sont pas compris dans le paiement à l'avance, qui couvre seulement les articles. Ils s'affichent à part avant la confirmation de la commande et dans son suivi.
- N'envoyez jamais votre code secret : ni BurkiBuy ni une boutique ne vous le demandera.
- Un paiement peut se faire en plusieurs fois, jusqu'au total des articles. Chaque paiement donne lieu à un reçu numéroté, visible dans le suivi de la commande.
- **Aucune garantie en cas de paiement en dehors de BurkiBuy.** Ne payez jamais une boutique en dehors de BurkiBuy : envoi d'argent sur son numéro personnel, acompte demandé par message, achat conclu sans commande sur BurkiBuy. Dans ce cas, BurkiBuy ne donne aucune garantie : ni livraison, ni retour, ni échange, ni remboursement, ni aide en cas de litige. Vous payez à vos propres risques. Si une boutique vous le demande, refusez et signalez-la depuis l'application ou le site.

## 9. Retours, échanges et réclamations

- **Délai** : vous disposez d'au moins 7 jours à compter de la réception pour demander un retour ou un échange. Une boutique peut offrir un délai plus long : il est indiqué sur la fiche de l'article. La demande se fait depuis l'application ou le site (Commandes → la commande → « Retourner un article ») ou par WhatsApp.
- **Motifs acceptés** : article défectueux, article non conforme à la commande (modèle, couleur, taille, caractéristiques annoncées), taille qui ne convient pas.
- **État de l'article** : non porté, non lavé, non utilisé, avec ses étiquettes et, le cas échéant, son emballage.
- **Exclusions** : pour des raisons d'hygiène ou de conservation, les sous-vêtements, maillots de bain, articles portés près du corps, produits d'hygiène et de beauté ouverts et denrées alimentaires ne sont ni repris ni échangés, sauf défaut. Les articles personnalisés ne sont repris qu'en cas de défaut.
- **Qui décide** : la boutique répond à votre demande dans les 48 heures. Sans réponse, ou si vous n'êtes pas d'accord avec sa réponse, BurkiBuy examine la demande et décide.
- **Article défectueux ou non conforme** : échange ou remboursement au choix, nouvel envoi à la charge de la boutique.
- **Transport de l'article rendu** : si votre retour est accepté, le transport de l'article rendu est à votre charge.
- **Échange de taille** : gratuit si l'article est rapporté à la boutique ; en cas de livraison, les frais du nouvel envoi sont à votre charge.
- **Remboursement** : par celui qui a reçu votre paiement, avec le même moyen de paiement : BurkiBuy pour un paiement mobile fait à l'avance, la boutique pour un paiement à la réception. Il intervient dans les 7 jours suivant la réception et le contrôle de l'article retourné.
- **Réclamation** : BurkiBuy répond à toute demande dans les 48 heures ouvrées. Contact : WhatsApp au +226 65 25 82 01 ou contact@burkibuy.com, avec votre numéro de commande.
- Ces règles valent uniquement pour les commandes passées et payées selon l'article 8. Un paiement fait en dehors de BurkiBuy n'ouvre droit à aucun retour, échange ou remboursement par BurkiBuy.

## 10. Avis clients

- Vous pouvez noter et commenter un article une fois la commande livrée ou retirée, y joindre jusqu'à 8 photos de l'article, et modifier ou retirer votre avis.
- Un avis et ses photos doivent porter sur l'article et rester courtois. Sont interdits les propos injurieux, discriminatoires ou diffamatoires, les données personnelles d'autrui, la publicité et les liens.
- La boutique peut répondre publiquement à votre avis. BurkiBuy peut masquer un avis, une réponse ou une seule photo qui ne respecte pas ces règles. Le motif vous est communiqué dans le suivi de votre commande.
- Votre avis s'affiche avec votre photo de profil, si vous en avez une, votre prénom et l'initiale de votre nom. Si vous cochez « Avis anonyme », vos initiales remplacent votre photo et votre nom est masqué (par exemple « A*i Z***o ») ; l'équipe BurkiBuy voit toujours l'auteur. Vous pouvez changer ce choix en modifiant votre avis.

## 11. Vos informations et les boutiques

- La boutique qui vend voit vos coordonnées (nom, numéro, adresse de livraison) seulement après votre commande, et uniquement pour la préparer, la livrer et la suivre. Il lui est interdit de les garder pour un autre usage ou de les transmettre.
- Pour toute question, vous pouvez écrire à BurkiBuy plutôt qu'à la boutique.

## 12. Bon usage de l'application et du site

Il est interdit :

- d'utiliser BurkiBuy à des fins frauduleuses ou contraires à la loi ;
- de passer de fausses commandes ;
- de tenter d'accéder aux données d'autres utilisateurs, aux espaces des boutiques ou aux fonctions réservées à l'équipe ;
- de perturber le fonctionnement du service.

En cas de manquement, nous pouvons suspendre votre compte. Un compte suspendu ne peut plus passer de commande ni publier d'avis. Ses commandes en cours sont menées à leur terme.

## 13. Propriété intellectuelle

La marque et le logo BurkiBuy, l'application, le site et leurs textes sont protégés. Les photos et descriptions des articles appartiennent aux boutiques qui les publient. Toute reproduction sans autorisation écrite est interdite.

## 14. Responsabilité

- La boutique qui vend est responsable de l'article vendu, de sa description et de sa conformité.
- BurkiBuy fait son possible pour que l'application et le site fonctionnent sans interruption, pour suivre les commandes et pour traiter les réclamations, y compris quand une boutique ne répond pas.
- BurkiBuy ne peut être tenu responsable d'une indisponibilité due à une maintenance, au réseau ou à un cas de force majeure, ni d'un dommage causé par une mauvaise utilisation de l'application, du site ou de votre compte.
- BurkiBuy n'est pas responsable d'un paiement ou d'un achat fait en dehors de BurkiBuy, même si la boutique ou l'article a été trouvé sur BurkiBuy.

## 15. Données personnelles

Le traitement de vos données est décrit dans la politique de confidentialité, accessible dans l'application et sur le site.

## 16. Modification des conditions

Nous pouvons faire évoluer ces conditions. La nouvelle version vous est présentée dans l'application et sur le site, et vous l'acceptez pour continuer à les utiliser. Une commande reste soumise aux conditions en vigueur au moment où elle a été passée.

## 17. Droit applicable et litiges

Ces conditions sont soumises au droit burkinabè, notamment à la loi n° 045-2009/AN portant réglementation des services et des transactions électroniques au Burkina Faso. En cas de différend avec une boutique ou avec BurkiBuy, contactez-nous d'abord : nous chercherons une solution amiable. À défaut, les tribunaux compétents du Burkina Faso seront saisis.
$legal$
  where id = 'cgu' and version < '2026-12-30'
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Frais de livraison payés en espèces au livreur ; avis avec photo ou anonyme' from maj;
update public.app_settings set value = '"2026-12-30"'
where key = 'legal.terms_version' and exists (select 1 from public.legal_documents where id = 'cgu' and version = '2026-12-30');
