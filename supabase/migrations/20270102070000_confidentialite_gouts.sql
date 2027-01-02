-- Politique de confidentialité : articles selon les goûts. Ajout au texte en ligne ; la version des conditions à accepter ne
-- change pas. Texte complet : docs/legal/confidentialite.md.
with maj as (
  update public.legal_documents set version = '2027-01-02.2', published_at = now(), published_by = null,
    body = replace(replace(replace(replace(replace(body,
      $t$- **Données techniques** :$t$,
      $t$- **Goûts** : si vous avez un compte, des points par catégorie d'articles, par marque et par niveau de prix, calculés à partir des articles et catégories que vous ouvrez, de vos recherches, de vos favoris, de votre panier et de vos achats. Nous ne gardons pas la liste des articles que vous avez ouverts.
- **Données techniques** :$t$),
      $t$| Vérifier l'identité des vendeurs et prévenir la fraude |$t$,
      $t$| Classer les articles selon vos goûts, dans l'application et sur le site | Intérêt légitime ; vous pouvez le couper et effacer vos goûts dans Compte › Mes préférences (application) ou Compte › Réglages (site) |
| Vérifier l'identité des vendeurs et prévenir la fraude |$t$),
      $t$| Questions sur les articles | Jusqu'à leur retrait$t$,
      $t$| Goûts | Jusqu'à ce que vous les effaciez, 6 mois sans nouveau geste, ou la suppression du compte |
| Questions sur les articles | Jusqu'à leur retrait$t$),
      $t$les favoris et alertes, le panier,$t$,
      $t$les favoris et alertes, les goûts, le panier,$t$),
      $t$Vous pouvez effacer les recherches récentes depuis l'écran de recherche.$t$,
      $t$Vous pouvez effacer les recherches récentes depuis l'écran de recherche. Sans compte, les articles vus récemment servent à classer les articles affichés, sans être conservés par BurkiBuy.$t$)
  where id = 'confidentialite' and position($t$- **Goûts** :$t$ in body) = 0
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Articles selon les goûts' from maj;
