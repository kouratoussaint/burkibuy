-- Marques et types de produits (demande du 25/12/2026 à 20:51 : « intègre directement »).
--  * Types de produits : 73 sous-catégories de départ, modifiables dans la console comme les autres catégories.
--  * Marques : liste tenue par l'équipe. Le vendeur choisit ou propose ; une marque proposée ne se voit sur le site
--    qu'une fois acceptée. L'article, lui, est en vente tout de suite (BurkiBuy ne vérifie pas les articles).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Types de produits de départ
-- -----------------------------------------------------------------------------
insert into public.categories (parent_id, slug, name, position, status)
select c.id, t.slug, t.name, t.pos, 'published'
from (values
  ('telephone-electronique', 'smartphones', 'Smartphones', 1),
  ('telephone-electronique', 'telephones-a-touches', 'Téléphones à touches', 2),
  ('telephone-electronique', 'tablettes', 'Tablettes', 3),
  ('telephone-electronique', 'ordinateurs', 'Ordinateurs', 4),
  ('telephone-electronique', 'televisions-et-video', 'Télévisions et vidéo', 5),
  ('telephone-electronique', 'casques-ecouteurs-et-enceintes', 'Casques, écouteurs et enceintes', 6),
  ('telephone-electronique', 'montres-connectees', 'Montres connectées', 7),
  ('telephone-electronique', 'chargeurs-et-batteries', 'Chargeurs et batteries', 8),
  ('telephone-electronique', 'coques-et-accessoires', 'Coques et accessoires', 9),
  ('telephone-electronique', 'appareils-photo-et-cameras', 'Appareils photo et caméras', 10),
  ('mode-accessoires', 'vetements-femme', 'Vêtements femme', 1),
  ('mode-accessoires', 'vetements-homme', 'Vêtements homme', 2),
  ('mode-accessoires', 'vetements-enfant', 'Vêtements enfant', 3),
  ('mode-accessoires', 'pagnes-et-tissus', 'Pagnes et tissus', 4),
  ('mode-accessoires', 'chaussures', 'Chaussures', 5),
  ('mode-accessoires', 'sacs', 'Sacs', 6),
  ('mode-accessoires', 'bijoux-et-montres', 'Bijoux et montres', 7),
  ('mode-accessoires', 'chapeaux-ceintures-et-lunettes', 'Chapeaux, ceintures et lunettes', 8),
  ('beaute-sante', 'soins-du-visage-et-du-corps', 'Soins du visage et du corps', 1),
  ('beaute-sante', 'cheveux-et-coiffure', 'Cheveux et coiffure', 2),
  ('beaute-sante', 'maquillage', 'Maquillage', 3),
  ('beaute-sante', 'parfums', 'Parfums', 4),
  ('beaute-sante', 'hygiene', 'Hygiène', 5),
  ('beaute-sante', 'karite-et-produits-naturels', 'Karité et produits naturels', 6),
  ('beaute-sante', 'rasage-et-appareils-de-beaute', 'Rasage et appareils de beauté', 7),
  ('maison-electromenager', 'cuisine-et-vaisselle', 'Cuisine et vaisselle', 1),
  ('maison-electromenager', 'petit-electromenager', 'Petit électroménager', 2),
  ('maison-electromenager', 'refrigerateurs-et-congelateurs', 'Réfrigérateurs et congélateurs', 3),
  ('maison-electromenager', 'ventilateurs-et-climatiseurs', 'Ventilateurs et climatiseurs', 4),
  ('maison-electromenager', 'meubles', 'Meubles', 5),
  ('maison-electromenager', 'literie-et-linge-de-maison', 'Literie et linge de maison', 6),
  ('maison-electromenager', 'decoration', 'Décoration', 7),
  ('maison-electromenager', 'nettoyage', 'Nettoyage', 8),
  ('maison-electromenager', 'bricolage-et-jardin', 'Bricolage et jardin', 9),
  ('alimentation-boisson', 'riz-cereales-et-farines', 'Riz, céréales et farines', 1),
  ('alimentation-boisson', 'huiles-et-condiments', 'Huiles et condiments', 2),
  ('alimentation-boisson', 'boissons', 'Boissons', 3),
  ('alimentation-boisson', 'fruits-et-legumes', 'Fruits et légumes', 4),
  ('alimentation-boisson', 'viandes-et-poissons', 'Viandes et poissons', 5),
  ('alimentation-boisson', 'miel-sucre-et-confitures', 'Miel, sucre et confitures', 6),
  ('alimentation-boisson', 'conserves-et-epicerie', 'Conserves et épicerie', 7),
  ('alimentation-boisson', 'biscuits-et-gouters', 'Biscuits et goûters', 8),
  ('energie-solaire', 'panneaux-solaires', 'Panneaux solaires', 1),
  ('energie-solaire', 'batteries-solaires', 'Batteries solaires', 2),
  ('energie-solaire', 'lampes-solaires', 'Lampes solaires', 3),
  ('energie-solaire', 'kits-solaires', 'Kits solaires', 4),
  ('energie-solaire', 'onduleurs-et-regulateurs', 'Onduleurs et régulateurs', 5),
  ('energie-solaire', 'pompes-solaires', 'Pompes solaires', 6),
  ('bebe-jouets', 'vetements-bebe', 'Vêtements bébé', 1),
  ('bebe-jouets', 'couches-et-soins', 'Couches et soins', 2),
  ('bebe-jouets', 'repas-du-bebe', 'Repas du bébé', 3),
  ('bebe-jouets', 'poussettes-et-porte-bebes', 'Poussettes et porte-bébés', 4),
  ('bebe-jouets', 'jouets', 'Jouets', 5),
  ('bebe-jouets', 'jeux-educatifs', 'Jeux éducatifs', 6),
  ('sport-loisirs', 'football', 'Football', 1),
  ('sport-loisirs', 'fitness-et-musculation', 'Fitness et musculation', 2),
  ('sport-loisirs', 'velos', 'Vélos', 3),
  ('sport-loisirs', 'tenues-et-chaussures-de-sport', 'Tenues et chaussures de sport', 4),
  ('sport-loisirs', 'camping-et-plein-air', 'Camping et plein air', 5),
  ('sport-loisirs', 'instruments-de-musique', 'Instruments de musique', 6),
  ('sport-loisirs', 'jeux-de-societe', 'Jeux de société', 7),
  ('auto-moto', 'pieces-moto', 'Pièces moto', 1),
  ('auto-moto', 'pieces-auto', 'Pièces auto', 2),
  ('auto-moto', 'casques-et-protections', 'Casques et protections', 3),
  ('auto-moto', 'pneus', 'Pneus', 4),
  ('auto-moto', 'huiles-et-entretien', 'Huiles et entretien', 5),
  ('auto-moto', 'accessoires-auto-et-moto', 'Accessoires auto et moto', 6),
  ('ecole-bureau', 'cahiers-et-papeterie', 'Cahiers et papeterie', 1),
  ('ecole-bureau', 'sacs-d-ecole', 'Sacs d’école', 2),
  ('ecole-bureau', 'livres', 'Livres', 3),
  ('ecole-bureau', 'calculatrices', 'Calculatrices', 4),
  ('ecole-bureau', 'fournitures-de-bureau', 'Fournitures de bureau', 5),
  ('ecole-bureau', 'imprimantes-et-encre', 'Imprimantes et encre', 6)
) t(parent, slug, name, pos)
join public.categories c on c.slug = t.parent
on conflict (slug) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Marques proposées par les vendeurs
-- -----------------------------------------------------------------------------
alter table public.brands
  add column pending boolean not null default false,
  add column shop_id uuid references public.shops (id) on delete set null,
  add constraint brands_pending_hidden check (not pending or status = 'draft');
create index brands_shop_idx on public.brands (shop_id);
create index brands_pending_idx on public.brands (created_at) where pending;

insert into private.setting_specs (key, kind, is_public, label) values
  ('marketplace.brand_proposals', 'boolean', true, 'Les vendeurs peuvent proposer une marque'),
  ('marketplace.brand_auto', 'boolean', false, 'Marques proposées acceptées sans contrôle'),
  ('marketplace.brand_pending_max', 'integer', false, 'Marques en attente par boutique'),
  ('site.empty_types', 'boolean', true, 'Types de produits sans article visibles sur le site')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values
  ('marketplace.brand_proposals', 'true', true),
  ('marketplace.brand_auto', 'false', false),
  ('marketplace.brand_pending_max', '10', false),
  ('site.empty_types', 'true', true)
on conflict (key) do nothing;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('shop.brand_accepted', 'account', 'client', 'Marque acceptée', 'La marque « {{marque}} » s''affiche maintenant sur vos articles.',
   'La marque « {{marque}} » est acceptée.', 'Vendeur : marque proposée acceptée'),
  ('shop.brand_refused', 'account', 'client', 'Marque non retenue', '« {{marque}} » n''est pas ajoutée aux marques. Motif : {{motif}}. Vos articles restent en vente.',
   '« {{marque}} » n''est pas ajoutée aux marques.', 'Vendeur : marque proposée refusée, avec le motif'),
  ('team.brand.proposed', 'account', 'team', 'Marque à vérifier', '{{boutique}} propose la marque « {{marque}} ».',
   '{{boutique}} propose « {{marque}} ».', 'Équipe : marque proposée par un vendeur')
on conflict (code) do nothing;

-- Marques que le vendeur connecté utilise ou a proposées, même en attente.
create function private.my_brand_ids()
returns setof uuid language sql stable security definer set search_path = '' as $$
  select b.id from public.brands b where b.shop_id in (select private.my_shop_ids())
  union
  select p.brand_id from public.products p where p.brand_id is not null and p.shop_id in (select private.my_shop_ids());
$$;
create policy "brands: lecture par son vendeur" on public.brands for select to authenticated
  using (id in (select private.my_brand_ids()));

-- Une marque choisie doit exister, et être en ligne ou en attente.
create function private.check_brand(p_id uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if p_id is not null and not exists (select 1 from public.brands where id = p_id and (status = 'published' or pending))
     and not private.has_permission('catalog.manage') then
    raise exception 'Marque introuvable : choisissez-la de nouveau.' using errcode = 'P0002';
  end if;
end;
$$;
create function private.new_brand_slug(p_name text)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare
  v_slug text := coalesce(nullif(btrim(left(replace(private.fold_text(p_name), ' ', '-'), 50), '-'), ''), 'marque');
begin
  if v_slug = 'marque' or exists (select 1 from public.brands where slug = v_slug) then
    v_slug := v_slug || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6);
  end if;
  return v_slug;
end;
$$;
-- Boutiques concernées par une marque : celle qui l'a proposée et celles qui l'utilisent.
create function private.brand_owners(p_id uuid)
returns setof uuid language sql stable security definer set search_path = '' as $$
  select s.owner_id from public.shops s
  where not s.is_platform and s.owner_id is not null and s.status <> 'closed'
    and (s.id = (select b.shop_id from public.brands b where b.id = p_id) or s.id in (select p.shop_id from public.products p where p.brand_id = p_id));
$$;

-- Le vendeur propose une marque ; si elle existe déjà (même nom, accents et majuscules mis à part), elle est rendue telle quelle.
create function public.propose_brand(p_name text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  v_shop uuid := private.my_shop_id();
  v_name text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  v_brand public.brands;
  v_auto boolean := private.setting_on('marketplace.brand_auto');
  v_word text;
  v_team uuid;
begin
  if auth.uid() is null or v_shop is null then
    raise exception 'Vous n''avez pas de boutique.' using errcode = '42501';
  end if;
  if char_length(v_name) not between 1 and 60 or private.fold_text(v_name) = '' then
    raise exception 'Le nom de la marque doit avoir entre 1 et 60 caractères.' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtext('brands'));
  select * into v_brand from public.brands b where private.fold_text(b.name) = private.fold_text(v_name)
  order by (b.status = 'published') desc, b.pending desc limit 1;
  if found then
    if v_brand.status <> 'published' and not v_brand.pending then
      raise exception 'Cette marque n''est pas proposée sur BurkiBuy.' using errcode = '22023';
    end if;
    return jsonb_build_object('id', v_brand.id, 'name', v_brand.name, 'pending', v_brand.pending);
  end if;
  if not private.setting_on('marketplace.brand_proposals') then
    raise exception 'Choisissez une marque de la liste.' using errcode = '22023';
  end if;
  v_word := private.blocked_word_in(v_name);
  if v_word is not null then
    raise exception 'Le mot « % » n''est pas accepté.', v_word using errcode = '22023';
  end if;
  if not v_auto and (select count(*) from public.brands where shop_id = v_shop and pending)
                    >= greatest(private.setting_int('marketplace.brand_pending_max', 10), 1) then
    raise exception 'BurkiBuy vérifie déjà vos dernières marques. Réessayez un peu plus tard.' using errcode = '22023';
  end if;
  insert into public.brands (slug, name, status, pending, shop_id)
  values (private.new_brand_slug(v_name), v_name, case when v_auto then 'published' else 'draft' end::public.publication_status, not v_auto, v_shop)
  returning * into v_brand;
  if v_brand.pending then
    for v_team in select private.users_with_permission('catalog.manage') loop
      perform private.notify(v_team, 'team.brand.proposed',
        jsonb_build_object('boutique', (select name from public.shops where id = v_shop), 'marque', v_name),
        jsonb_build_object('route', '/admin/marques', 'brand_id', v_brand.id));
    end loop;
  end if;
  return jsonb_build_object('id', v_brand.id, 'name', v_brand.name, 'pending', v_brand.pending);
end;
$$;

-- Liste de l'équipe : à vérifier d'abord, avec le nombre d'articles et la boutique qui propose.
create function public.admin_brands()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'slug', b.slug, 'name', b.name, 'logo_path', b.logo_path, 'status', b.status,
                    'pending', b.pending, 'position', b.position, 'created_at', b.created_at, 'products', coalesce(n.n, 0), 'shop', s.name)
                  order by b.pending desc, case when b.pending then b.created_at end, b.position, lower(b.name)), '[]')
          from public.brands b
          left join public.shops s on s.id = b.shop_id
          left join (select p.brand_id, count(*) as n from public.products p where p.brand_id is not null and p.status <> 'archived' group by 1) n on n.brand_id = b.id);
end;
$$;

-- accept : la marque passe en ligne (nom corrigé au besoin) ; merge : ses articles passent à une autre marque ;
-- refuse : elle disparaît, ses articles restent en vente sans marque.
create function public.admin_decide_brand(p_id uuid, p_action text, p_name text default null, p_into uuid default null, p_reason text default null)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  v_brand public.brands;
  v_into public.brands;
  v_name text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_owner uuid;
  v_owners uuid[];
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_brand from public.brands where id = p_id for update;
  if not found then
    raise exception 'Cette marque n''existe plus.' using errcode = 'P0002';
  end if;
  if p_action is null or p_action not in ('accept', 'refuse', 'merge') then
    raise exception 'Action inconnue.' using errcode = '22023';
  end if;
  if p_action in ('accept', 'refuse') and not v_brand.pending then
    raise exception 'Cette marque a déjà été traitée.' using errcode = '22023';
  end if;
  v_owners := array(select private.brand_owners(p_id));
  if p_action = 'accept' then
    v_name := coalesce(nullif(v_name, ''), v_brand.name);
    if char_length(v_name) > 60 then
      raise exception 'Le nom de la marque doit avoir entre 1 et 60 caractères.' using errcode = '22023';
    end if;
    if exists (select 1 from public.brands b where b.id <> p_id and private.fold_text(b.name) = private.fold_text(v_name)) then
      raise exception 'La marque « % » existe déjà : réunissez-les.', v_name using errcode = '22023';
    end if;
    update public.brands set status = 'published', pending = false, name = v_name,
           slug = case when v_name = v_brand.name then slug else private.new_brand_slug(v_name) end
    where id = p_id;
  elsif p_action = 'merge' then
    select * into v_into from public.brands where id = p_into and id <> p_id and not pending;
    if not found then
      raise exception 'Choisissez la marque à garder.' using errcode = '22023';
    end if;
    update public.products set brand_id = v_into.id where brand_id = p_id;
    delete from public.brands where id = p_id;
    v_name := v_into.name;
  else
    if v_reason is null or char_length(v_reason) > 300 then
      raise exception 'Indiquez un motif (300 caractères au plus).' using errcode = '22023';
    end if;
    delete from public.brands where id = p_id;
  end if;
  if v_brand.pending then
    foreach v_owner in array v_owners loop
      perform private.notify(v_owner, case when p_action = 'refuse' then 'shop.brand_refused' else 'shop.brand_accepted' end,
        jsonb_build_object('marque', case when p_action = 'refuse' then v_brand.name else v_name end, 'motif', v_reason),
        jsonb_build_object('route', '/ma-boutique/articles'));
    end loop;
  end if;
end;
$$;

-- -----------------------------------------------------------------------------
-- 3. Marque dans la fiche article ; compteur de la console ; options lues par les vendeurs
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_product_full(p_product jsonb, p_colors jsonb DEFAULT '[]'::jsonb, p_sizes jsonb DEFAULT '[]'::jsonb, p_size_prices jsonb DEFAULT '{}'::jsonb, p_stock integer DEFAULT 0, p_threshold integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid;
  -- Sans boutique précisée : BurkiBuy.
  v_shop uuid := coalesce(nullif(p_product ->> 'shop_id', '')::uuid, '00000000-0000-4000-8000-000000000001');
  v_owner boolean := private.owns_shop(v_shop);
  v_slug text := nullif(btrim(coalesce(p_product ->> 'slug', '')), '');
begin
  if not (v_owner or (private.has_permission('catalog.manage') and private.staff_edits_shop(v_shop))) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if coalesce(p_stock, 0) < 0 or coalesce(p_stock, 0) > 100000 then
    raise exception 'Stock de départ entre 0 et 100 000.' using errcode = '22023';
  end if;
  if (coalesce(p_stock, 0) > 0 or coalesce(p_threshold, 0) > 0) and not (v_owner or private.has_permission('stock.manage')) then
    raise exception 'La saisie du stock demande la permission « Stock ».' using errcode = '42501';
  end if;
  perform private.check_brand(nullif(p_product ->> 'brand_id', '')::uuid);
  if v_slug is null then
    v_slug := private.new_product_slug(p_product ->> 'name');
  end if;
  insert into public.products (shop_id, brand_id, category_id, slug, name, description, product_kind, position, price_fcfa,
                               promo_price_fcfa, promo_starts_at, promo_ends_at, status)
  values (v_shop, nullif(p_product ->> 'brand_id', '')::uuid, nullif(p_product ->> 'category_id', '')::uuid,
          v_slug,
          btrim(p_product ->> 'name'),
          nullif(btrim(coalesce(p_product ->> 'description', '')), ''),
          nullif(btrim(coalesce(p_product ->> 'product_kind', '')), ''),
          coalesce((p_product ->> 'position')::integer, 0),
          (p_product ->> 'price_fcfa')::integer,
          (p_product ->> 'promo_price_fcfa')::integer,
          (p_product ->> 'promo_starts_at')::timestamptz,
          (p_product ->> 'promo_ends_at')::timestamptz,
          'draft')
  returning id into v_id;
  perform public.set_product_options(v_id, p_colors, p_sizes, p_size_prices);
  if coalesce(p_stock, 0) > 0 then
    perform private.stock_apply(v_id, 'receipt', p_stock, 0, 'Stock de départ', null);
  end if;
  if coalesce(p_threshold, 0) > 0 then
    update public.product_stock set reorder_threshold = p_threshold where product_id = v_id;
  end if;
  -- « Publier » : en vente tout de suite (B6).
  if coalesce((p_product ->> 'publish')::boolean, false) then
    perform private.publish_product(v_id);
  end if;
  return private.product_options_json(v_id) || jsonb_build_object('id', v_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.save_shop_product(p_product_id uuid, p_changes jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.products;
  v_status text := p_changes ->> 'status';
begin
  if not private.can_edit_product(p_product_id) then
    raise exception 'Cet article n''est pas à vous.' using errcode = '42501';
  end if;
  if p_changes is null or jsonb_typeof(p_changes) <> 'object'
     or exists (select 1 from jsonb_object_keys(p_changes) k
                where k not in ('name', 'description', 'category_id', 'price_fcfa', 'promo_price_fcfa', 'promo_starts_at',
                                'promo_ends_at', 'status', 'brand_id')) then
    raise exception 'Modification inconnue.' using errcode = '22023';
  end if;
  if p_changes ? 'status' and (v_status is null or v_status not in ('published', 'draft', 'archived')) then
    raise exception 'État inconnu.' using errcode = '22023';
  end if;
  select * into p from public.products where id = p_product_id for update;
  if not found then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  if p_changes ? 'name' and char_length(btrim(coalesce(p_changes ->> 'name', ''))) not between 1 and 120 then
    raise exception 'Le nom doit avoir entre 1 et 120 caractères.' using errcode = '22023';
  end if;
  if p_changes ? 'category_id' and p_changes ->> 'category_id' is not null
     and not exists (select 1 from public.categories where id = (p_changes ->> 'category_id')::uuid and status = 'published') then
    raise exception 'Catégorie introuvable.' using errcode = 'P0002';
  end if;
  if p_changes ? 'brand_id' and (p_changes ->> 'brand_id')::uuid is distinct from p.brand_id then
    perform private.check_brand((p_changes ->> 'brand_id')::uuid);
  end if;
  update public.products set
    brand_id = case when p_changes ? 'brand_id' then (p_changes ->> 'brand_id')::uuid else p.brand_id end,
    name = case when p_changes ? 'name' then btrim(p_changes ->> 'name') else p.name end,
    description = case when p_changes ? 'description' then nullif(btrim(p_changes ->> 'description'), '') else p.description end,
    category_id = case when p_changes ? 'category_id' then (p_changes ->> 'category_id')::uuid else p.category_id end,
    price_fcfa = case when p_changes ? 'price_fcfa' then (p_changes ->> 'price_fcfa')::integer else p.price_fcfa end,
    promo_price_fcfa = case when p_changes ? 'promo_price_fcfa' then (p_changes ->> 'promo_price_fcfa')::integer else p.promo_price_fcfa end,
    promo_starts_at = case when p_changes ? 'promo_starts_at' then (p_changes ->> 'promo_starts_at')::timestamptz else p.promo_starts_at end,
    promo_ends_at = case when p_changes ? 'promo_ends_at' then (p_changes ->> 'promo_ends_at')::timestamptz else p.promo_ends_at end,
    status = case when v_status in ('draft', 'archived') then v_status::public.publication_status else p.status end,
    hidden_by_shop = case when p_changes ? 'status' then false else p.hidden_by_shop end
  where id = p_product_id;
  if coalesce(v_status, p.status::text) = 'published' then
    perform private.publish_product(p_product_id);
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.console_header()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from public.user_roles where user_id = auth.uid()) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'name', private.person_name(auth.uid()),
    'roles', (select coalesce(jsonb_agg(r.name order by r.name), '[]') from public.user_roles ur
              join public.roles r on r.id = ur.role_id and r.active
              where ur.user_id = auth.uid()),
    'returns_open', case when private.has_permission('orders.manage')
                         then (select count(*) from public.return_requests where status = 'pending') end,
    'reports_open', case when private.has_permission('shops.read')
                         then (select count(*) from public.shop_reports where status = 'open') end,
    'payouts_pending', case when private.has_permission('shops.payouts')
                            then (select count(*) from public.shop_payouts where status = 'requested')
                                 + (select count(*) from public.shop_settlements where status = 'pending') end,
    'brands_pending', case when private.has_permission('catalog.manage')
                           then (select count(*) from public.brands where pending) end,
    'badges_pending', case when private.has_permission('shops.verify')
                           then (select count(*) from public.shop_badge_requests where status = 'pending') end
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.marketplace_info()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'open_enabled', private.setting_on('marketplace.open_enabled'),
    'badge_enabled', private.setting_on('marketplace.badge_enabled'),
    'pickup_enabled', private.setting_on('marketplace.pickup_enabled'),
    'reports_enabled', private.setting_on('marketplace.reports_enabled'),
    'commission_rate', (select m.commission_rate from private.marketplace m),
    'payout_min_fcfa', greatest(private.setting_int('payouts.min_amount', 5000), 1),
    'payout_delay_hours', greatest(private.setting_int('payouts.delay_hours', 24), 1),
    'brand_proposals', private.setting_on('marketplace.brand_proposals'),
    'max_photos', greatest(private.setting_int('marketplace.max_photos', 10), 0));
$function$;

-- Promotion sur une catégorie : ses types de produits en font partie.
CREATE OR REPLACE FUNCTION public.admin_create_promotion(p_name text, p_kind text, p_value integer, p_product_ids uuid[] DEFAULT NULL::uuid[], p_category_id uuid DEFAULT NULL::uuid, p_starts_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ids uuid[];
  v_promo public.promotions;
  v_skipped integer;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_kind not in ('percent', 'amount') or p_value is null or p_value <= 0 or (p_kind = 'percent' and p_value > 90) then
    raise exception 'Réduction invalide : pourcentage de 1 à 90, ou montant positif.' using errcode = '22023';
  end if;
  if p_ends_at is not null and p_ends_at <= coalesce(p_starts_at, now()) then
    raise exception 'La fin de la promotion doit suivre son début.' using errcode = '22023';
  end if;
  select coalesce(array_agg(p.id), '{}') into v_ids from public.products p
  where p.status <> 'archived' and p.price_fcfa is not null
    and private.staff_edits_shop(p.shop_id)
    and (p.id = any(coalesce(p_product_ids, '{}')) or (p_category_id is not null and p_category_id = any (private.category_path(p.category_id))));
  if cardinality(v_ids) = 0 then
    raise exception 'Choisissez au moins un article avec un prix (ou une catégorie qui en contient).' using errcode = '22023';
  end if;
  -- Un montant supérieur ou égal au prix ne laisse pas de prix promotionnel valable : article ignoré.
  select count(*) into v_skipped from public.products p
  where p.id = any(v_ids) and private.promo_price(p.price_fcfa, p_kind, p_value) not between 1 and p.price_fcfa - 1;

  insert into public.promotions (name, kind, value, category_id, product_ids, starts_at, ends_at, created_by)
  values (btrim(p_name), p_kind, p_value, p_category_id, v_ids, p_starts_at, p_ends_at, auth.uid())
  returning * into v_promo;

  update public.products p
     set promo_price_fcfa = private.promo_price(p.price_fcfa, p_kind, p_value),
         promo_starts_at = p_starts_at, promo_ends_at = p_ends_at
   where p.id = any(v_ids)
     and private.promo_price(p.price_fcfa, p_kind, p_value) between 1 and p.price_fcfa - 1;
  -- Prix propre par taille : sa promotion suit la même règle.
  update public.product_variants v
     set promo_price_fcfa = case when private.promo_price(v.price_fcfa, p_kind, p_value) between 1 and v.price_fcfa - 1
                                 then private.promo_price(v.price_fcfa, p_kind, p_value) end
   where v.product_id = any(v_ids) and v.price_fcfa is not null;

  return jsonb_build_object('id', v_promo.id, 'products', cardinality(v_ids) - v_skipped, 'skipped', v_skipped);
end;
$function$;

-- -----------------------------------------------------------------------------
-- 4. Droits
-- -----------------------------------------------------------------------------
revoke all on function private.my_brand_ids() from public, anon, authenticated;
grant execute on function private.my_brand_ids() to authenticated;
revoke all on function private.check_brand(uuid) from public, anon, authenticated;
revoke all on function private.new_brand_slug(text) from public, anon, authenticated;
revoke all on function private.brand_owners(uuid) from public, anon, authenticated;
revoke all on function public.propose_brand(text) from public, anon, authenticated;
revoke all on function public.admin_brands() from public, anon, authenticated;
revoke all on function public.admin_decide_brand(uuid, text, text, uuid, text) from public, anon, authenticated;
grant execute on function public.propose_brand(text), public.admin_brands(), public.admin_decide_brand(uuid, text, text, uuid, text) to authenticated;
