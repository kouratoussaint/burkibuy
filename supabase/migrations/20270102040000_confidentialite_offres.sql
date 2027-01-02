-- Politique de confidentialité (lot 11) : bons, parrainage, points de visite, rappel de panier. Ajout au texte en ligne ;
-- la version des conditions à accepter ne change pas. Texte complet : docs/legal/confidentialite.md.
with maj as (
  update public.legal_documents set version = '2027-01-02.1', published_at = now(), published_by = null,
    body = replace(replace(replace(body,
      $t$- **Vérification des vendeurs** :$t$,
      $t$- **Offres** : vos bons d'achat, le code de parrainage que vous donnez ou utilisez, et la date de vos visites dans l'application si les points de visite sont ouverts. Votre parrain voit seulement le nombre de personnes inscrites avec son code.
- **Vérification des vendeurs** :$t$),
      $t$| Publier et modérer les questions sur les articles | Exécution du contrat |$t$,
      $t$| Publier et modérer les questions sur les articles | Exécution du contrat |
| Donner les bons d'achat, les récompenses de parrainage et les points | Exécution du contrat |
| Vous rappeler un panier oublié, une seule fois | Intérêt légitime ; vous pouvez le couper dans Compte › Notifications |$t$),
      $t$| Questions sur les articles | Jusqu'à leur retrait$t$,
      $t$| Bons d'achat, parrainage et points | Jusqu'à la suppression du compte |
| Questions sur les articles | Jusqu'à leur retrait$t$)
  where id = 'confidentialite' and position($t$- **Offres** :$t$ in body) = 0
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Bons, parrainage, points de visite et rappel de panier' from maj;
