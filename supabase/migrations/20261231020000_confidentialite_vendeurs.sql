-- Politique de confidentialité (accord de Toussaint le 31/12/2026 à 01:46) : documents de vérification des vendeurs, ce
-- que Google Play demande aussi. Ajout au texte en ligne, sans toucher au reste ; la version des conditions à accepter ne
-- change pas. Texte complet : docs/legal/confidentialite.md.
with maj as (
  update public.legal_documents set version = '2026-12-31.1', published_at = now(), published_by = null,
    body = replace(replace(replace(replace(body,
      $t$- **Utilisation** :$t$,
      $t$- **Vérification des vendeurs** : si vous ouvrez une boutique, la photo de votre pièce d'identité, ou le RCCM ou l'IFU de votre entreprise, pour obtenir le badge « Boutique vérifiée » ou avant votre premier retrait. Ces documents restent privés.
- **Utilisation** :$t$),
      $t$| Publier et modérer les avis |$t$,
      $t$| Vérifier l'identité des vendeurs et prévenir la fraude | Intérêt légitime |
| Publier et modérer les avis |$t$),
      $t$| Demandes de retour et leurs photos |$t$,
      $t$| Documents de vérification d'un vendeur | Tant que sa boutique est sur BurkiBuy, puis effacés |
| Demandes de retour et leurs photos |$t$),
      $t$et les opérations sensibles sont journalisées.$t$,
      $t$et les opérations sensibles sont journalisées. Seules les personnes chargées du contrôle peuvent ouvrir les documents de vérification d'un vendeur, et chaque ouverture est inscrite au journal.$t$)
  where id = 'confidentialite' and position($t$- **Vérification des vendeurs** :$t$ in body) = 0
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Documents de vérification des vendeurs' from maj;
