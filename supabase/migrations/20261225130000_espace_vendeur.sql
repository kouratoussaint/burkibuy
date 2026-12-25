-- Lot V1-C (décisions B28 et B29) : ce que l'application Android du vendeur et du client lit en plus.

-- La boutique de la plateforme est à Ouagadougou (B26).
update public.shops set city = 'Ouagadougou' where is_platform and city = 'Bobo-Dioulasso';

-- Conditions des vendeurs : texte public, modifiable dans la console comme les autres. Accepté à l'ouverture d'une
-- boutique ; les clients n'ont pas à l'accepter.
alter table public.legal_documents drop constraint legal_documents_id_check;
alter table public.legal_documents add constraint legal_documents_id_check
  check (id in ('cgu', 'confidentialite', 'suppression-compte', 'vendeurs'));
insert into public.legal_documents (id, title, body, version, requires_acceptance) values
  ('vendeurs', 'Conditions des vendeurs', $legal$Ces conditions s'appliquent à toute personne qui ouvre une boutique sur BurkiBuy. Elles complètent les conditions générales d'utilisation et de vente et la politique de confidentialité. En ouvrant votre boutique, vous les acceptez.

## 1. Votre boutique

- L'ouverture est gratuite, pour un particulier comme pour une entreprise.
- Chaque compte peut avoir une seule boutique.
- Vous donnez des informations exactes : nom, ville, numéro WhatsApp. Votre numéro est réservé à BurkiBuy ; les clients ne le voient pas.
- Le nom de votre boutique ne doit pas imiter celui de BurkiBuy, d'une autre boutique ou d'une marque qui ne vous appartient pas.

## 2. Vos articles

- Un article est en vente dès que vous le publiez. BurkiBuy ne le contrôle pas avant : vous êtes responsable de ce que vous vendez, de vos photos, de vos descriptions, de vos prix et de votre stock.
- Les articles interdits par la loi du Burkina Faso ou par les règles de Google Play sont refusés, par exemple la drogue, le tabac, les armes, les médicaments et les contrefaçons.
- Les clients peuvent signaler un article ou une boutique. BurkiBuy peut retirer un article ; vous recevez le motif et cet article ne peut pas être remis en ligne.

## 3. Le badge « Boutique vérifiée »

Le badge est facultatif. Pour l'obtenir, un particulier envoie sa pièce d'identité et une entreprise son RCCM ou son IFU. Vos documents restent privés : seules les personnes de BurkiBuy chargées du contrôle peuvent les ouvrir. Ils sont gardés tant que votre boutique est sur BurkiBuy.

## 4. La commission de BurkiBuy

- La commission est un pourcentage du prix des articles vendus, après remise et sans les frais de livraison.
- Elle est due quand la commande est livrée et payée.
- Le taux appliqué à votre boutique est affiché dans Ma boutique, Réglages de la boutique.

## 5. Vos paiements

- Le client paie par mobile money à BurkiBuy, ou en espèces à la livraison.
- BurkiBuy vous reverse votre part à votre demande, une fois passé le délai de retour de votre boutique. Un montant minimum peut être demandé ; les frais de transfert sont à votre charge.
- Une pièce d'identité est demandée avant votre premier retrait, même sans badge.
- Si vous avez encaissé des espèces, la commission due à BurkiBuy est retenue sur vos prochains versements. Au-delà d'un plafond, votre boutique peut être suspendue jusqu'au règlement.

## 6. Livraison et retours

- La livraison est assurée par vous ou par BurkiBuy, selon la commande.
- Vous pouvez proposer le retrait chez vous.
- Vous acceptez les retours pendant 7 jours au moins ; vous pouvez offrir un délai plus long.
- Vous répondez à une demande de retour dans les 48 heures. Sans réponse, BurkiBuy décide.

## 7. Les informations des clients

Vous voyez les coordonnées d'un client seulement après sa commande. Elles servent uniquement à préparer, livrer et suivre cette commande. Il est interdit de les garder pour un autre usage ou de les transmettre.

## 8. Vos promotions

Le coût des remises et des codes promo que vous créez est à votre charge. BurkiBuy paie les siens.

## 9. Suspension et fermeture

- BurkiBuy peut suspendre une boutique qui ne respecte pas ces conditions. Vous recevez le motif.
- Vous pouvez fermer votre boutique à tout moment, une fois vos commandes en cours terminées. Vos documents et votre numéro sont alors effacés.

## 10. Nous contacter

- E-mail : contact@burkibuy.com
- Téléphone et WhatsApp : +226 65 25 82 01
$legal$, '2026-12-25', false);
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Version de départ (docs/legal)' from public.legal_documents where id = 'vendeurs';

-- CGU : BurkiBuy n'est plus le seul vendeur.
with maj as (
  update public.legal_documents set version = '2026-12-25.2', published_at = now(), body = replace(body,
    $t$BurkiBuy est une boutique en ligne de vêtements et d'accessoires. BurkiBuy est le seul vendeur des articles proposés.$t$,
    $t$BurkiBuy est une place de marché en ligne. Les articles sont vendus par BurkiBuy ou par des vendeurs, particuliers ou entreprises, qui y ont ouvert leur boutique ; la boutique qui vend est indiquée sur la fiche de l'article. BurkiBuy encaisse les paiements par mobile money et reste votre interlocuteur pour toute question.$t$)
  where id = 'cgu' and strpos(body, 'BurkiBuy est le seul vendeur des articles proposés.') > 0
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'BurkiBuy est une place de marché : plusieurs vendeurs' from maj;
update public.app_settings set value = '"2026-12-25.2"'
where key = 'legal.terms_version' and exists (select 1 from public.legal_documents where id = 'cgu' and version = '2026-12-25.2');

create or replace function public.admin_legal_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission « Paramètres » requise.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', d.id, 'title', d.title, 'version', d.version, 'requires_acceptance', d.requires_acceptance,
      'published_at', d.published_at, 'published_by', private.person_name(d.published_by),
      'draft_at', dr.updated_at, 'draft_by', private.person_name(dr.updated_by),
      'versions', (select count(*) from public.legal_versions v where v.document_id = d.id))
      order by array_position(array['cgu', 'confidentialite', 'suppression-compte', 'vendeurs'], d.id))
    from public.legal_documents d left join public.legal_drafts dr on dr.document_id = d.id), '[]'::jsonb);
end;
$$;

-- Options de la place de marché lues par l'application ; la commission générale est montrée avant d'ouvrir une boutique.
create or replace function public.marketplace_info()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'open_enabled', private.setting_on('marketplace.open_enabled'),
    'badge_enabled', private.setting_on('marketplace.badge_enabled'),
    'pickup_enabled', private.setting_on('marketplace.pickup_enabled'),
    'reports_enabled', private.setting_on('marketplace.reports_enabled'),
    'commission_rate', (select m.commission_rate from private.marketplace m));
$$;
revoke all on function public.marketplace_info() from public, anon;
grant execute on function public.marketplace_info() to authenticated;

-- Ma boutique : le taux de commission appliqué, en plus (null = pas encore réglé par BurkiBuy).
create or replace function public.my_shop()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', s.id, 'name', s.name, 'description', s.description, 'seller_type', s.seller_type, 'city', s.city,
    'district', s.district, 'logo_path', s.logo_path, 'pickup_enabled', s.pickup_enabled, 'return_days', s.return_days,
    'return_days_common', private.setting_int('returns.window_days', 7),
    'return_days_max', private.setting_int('marketplace.return_days_max', 90),
    'status', s.status, 'verified', s.verified_at is not null, 'created_at', s.created_at,
    'suspended_reason', case when s.status = 'suspended' then v.suspended_reason end,
    'whatsapp', v.whatsapp_e164,
    'commission_rate', private.shop_commission_rate(s.id),
    'badge', (select jsonb_build_object('status', b.status, 'reason', b.reason, 'created_at', b.created_at)
              from public.shop_badge_requests b where b.shop_id = s.id order by b.created_at desc limit 1))
  from public.shops s
  join public.shop_private v on v.shop_id = s.id
  where s.owner_id = (select auth.uid()) and s.status <> 'closed';
$$;
