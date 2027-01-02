-- Politique de confidentialité (lot 10, validé le 02/01/2027 à 03:35) : position, repère vocal, questions, notification du
-- jour. Ajout au texte en ligne, sans toucher au reste ; la version des conditions à accepter ne change pas.
-- Texte complet : docs/legal/confidentialite.md.
with maj as (
  update public.legal_documents set version = '2027-01-02', published_at = now(), published_by = null,
    body = replace(replace(replace(replace(replace(replace(body,
      $t$- **Commandes** : articles, tailles,$t$,
      $t$- **Position et repère vocal** : si vous le souhaitez, l'emplacement de votre porte sur une carte et un message vocal de 30 secondes au plus pour expliquer le chemin. C'est facultatif. L'application demande l'accès à votre position ou à votre micro seulement quand vous appuyez sur le bouton, jamais en arrière-plan. Seuls vous, l'équipe BurkiBuy, le vendeur et le livreur de votre commande y ont accès.
- **Commandes** : articles, tailles,$t$),
      $t$- **Vérification des vendeurs** :$t$,
      $t$- **Questions** : vos questions sur un article. La question et la réponse de la boutique sont visibles de tous, avec votre prénom et l'initiale de votre nom. Les numéros de téléphone et les liens sont masqués.
- **Vérification des vendeurs** :$t$),
      $t$| Vérifier l'identité des vendeurs$t$,
      $t$| Retrouver votre porte grâce à la position et au repère vocal | Consentement, retirable à tout moment en les supprimant de votre adresse |
| Publier et modérer les questions sur les articles | Exécution du contrat |
| Vous proposer une promotion ou une nouveauté par notification, une fois par jour au plus, et savoir si elle a été ouverte | Intérêt légitime ; vous pouvez la couper dans Compte › Notifications |
| Vérifier l'identité des vendeurs$t$),
      $t$  - Google Play, pour$t$,
      $t$  - OpenStreetMap, pour les fonds de carte : l'adresse IP de votre appareil et la zone affichée lui parviennent quand une carte s'affiche ;
  - Google Play, pour$t$),
      $t$| Commandes et paiements | 10 ans$t$,
      $t$| Position et repère vocal d'une commande | Effacés dès que la commande est terminée ; ceux de votre adresse restent jusqu'à ce que vous les retiriez |
| Questions sur les articles | Jusqu'à leur retrait ou la suppression du compte |
| Envois et ouvertures des notifications de promotion | 12 mois |
| Commandes et paiements | 10 ans$t$),
      $t$les avis et leurs photos, les favoris$t$,
      $t$les positions et repères vocaux, les avis et leurs photos, les questions, les favoris$t$)
  where id = 'confidentialite' and position($t$- **Position et repère vocal** :$t$ in body) = 0
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Position, repère vocal, questions et notification du jour' from maj;
