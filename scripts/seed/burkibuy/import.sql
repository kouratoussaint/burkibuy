-- Reprise des articles de l'ancien site (demande du 26/12/2026 à 00:49) et ajouts à FS SHOP (30/12/2026).
-- DONNEES : articles.json ou complement.json, e-mail et
-- WhatsApp du vendeur, action (verifier, importer, publier, accord ou marquer-test). Rejouable : rien n'est créé deux fois.
create function pg_temp.act_as(p uuid) returns void language sql as
$f$ select set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true) $f$;

create function pg_temp.reprise(d jsonb) returns jsonb language plpgsql as $f$
declare
  v_owner uuid := (select id from auth.users where lower(email) = lower(btrim(d ->> 'email')) limit 1);
  v_admin uuid := (select ur.user_id from public.user_roles ur join public.roles r on r.id = ur.role_id where r.code = 'super_admin' order by ur.user_id limit 1);
  v_shop public.shops;
  v_phone text;
  v_shop_id uuid;
  v_brand uuid;
  v_cat uuid;
  v_id uuid;
  a jsonb;
  m record;
  v_out jsonb := '[]';
begin
  select * into v_shop from public.shops where owner_id = v_owner and status <> 'closed';
  v_phone := coalesce((select whatsapp_e164 from public.profiles where id = v_owner), nullif(d ->> 'whatsapp', ''));
  if d ->> 'action' = 'verifier' then
    return jsonb_build_object('compte', v_owner is not null, 'equipe', v_admin is not null, 'a_deja_une_boutique', v_shop.id is not null,
      'deja_fs_shop', coalesce(v_shop.name = d #>> '{boutique,nom}', false), 'nom_libre', not exists (select 1 from public.shops where lower(name) = lower(d #>> '{boutique,nom}') and status <> 'closed'),
      'whatsapp', v_phone is not null, 'articles', (select count(*) from public.products),
      'types_manquants', (select coalesce(jsonb_agg(distinct x ->> 'type'), '[]') from jsonb_array_elements(d -> 'articles') x where not exists (select 1 from public.categories c where c.slug = x ->> 'type')));
  end if;
  if v_owner is null then raise exception 'Compte du vendeur introuvable.'; end if;
  if v_admin is null then raise exception 'Aucun super administrateur.'; end if;
  -- Accord du vendeur aux conditions, donné par lui à BurkiBuy : inscrit une fois, jamais remplacé.
  if d ->> 'action' = 'accord' then
    update public.shop_private set terms_accepted_at = now()
     where shop_id = v_shop.id and lower(v_shop.name) = lower(d #>> '{boutique,nom}') and terms_accepted_at is null;
    return jsonb_build_object('boutique', v_shop.name, 'accord_du', (select terms_accepted_at from public.shop_private where shop_id = v_shop.id));
  end if;

  -- Articles de la liste marqués « test » : toujours visibles, effaçables ensemble dans « Données de test » (B91).
  if d ->> 'action' = 'marquer-test' then
    if lower(v_shop.name) is distinct from lower(d #>> '{boutique,nom}') then raise exception 'Boutique introuvable.'; end if;
    update public.products p set is_test = true
     where p.shop_id = v_shop.id and p.status <> 'archived' and not p.is_test
       and p.name in (select x ->> 'nom' from jsonb_array_elements(d -> 'articles') x where x ->> 'boutique' = v_shop.name);
    return jsonb_build_object('marques', (select count(*) from public.products where shop_id = v_shop.id and is_test),
      'non_marques', (select coalesce(jsonb_agg(name order by name), '[]') from public.products where shop_id = v_shop.id and not is_test and status <> 'archived'),
      'test_ailleurs', (select count(*) from public.products where shop_id <> v_shop.id and is_test),
      'commandes_concernees', (select count(*) from private.test_order_ids()));
  end if;

  if d ->> 'action' = 'importer' then
    if v_shop.id is null then
      if v_phone is null then raise exception 'WhatsApp du vendeur manquant.'; end if;
      -- Conditions des vendeurs : l'accord reste à donner par le vendeur, il n'est pas inscrit à sa place.
      insert into public.shops (owner_id, name, seller_type, city, district)
      values (v_owner, d #>> '{boutique,nom}', d #>> '{boutique,type}', d #>> '{boutique,ville}', d #>> '{boutique,quartier}') returning * into v_shop;
      insert into public.shop_private (shop_id, whatsapp_e164) values (v_shop.id, v_phone);
    elsif lower(v_shop.name) <> lower(d #>> '{boutique,nom}') then
      raise exception 'Ce compte a déjà une autre boutique.';
    end if;
  end if;

  for a in select * from jsonb_array_elements(d -> 'articles') loop
    v_shop_id := case when a ->> 'boutique' = d #>> '{boutique,nom}' then v_shop.id else '00000000-0000-4000-8000-000000000001' end;
    select id into v_id from public.products where shop_id = v_shop_id and name = a ->> 'nom' and status <> 'archived';
    if d ->> 'action' = 'importer' and v_id is null then
      select id into strict v_cat from public.categories where slug = a ->> 'type';
      v_brand := null;
      if a ->> 'marque' is not null then
        perform pg_temp.act_as(v_admin);
        insert into public.brands (slug, name) values (replace(private.fold_text(a ->> 'marque'), ' ', '-'), a ->> 'marque') on conflict do nothing;
        select id into strict v_brand from public.brands where lower(btrim(name)) = lower(a ->> 'marque');
      end if;
      perform pg_temp.act_as(case when v_shop_id = v_shop.id then v_owner else v_admin end);
      v_id := (public.create_product_full(jsonb_strip_nulls(jsonb_build_object('name', a ->> 'nom', 'shop_id', v_shop_id, 'category_id', v_cat, 'brand_id', v_brand,
                 'description', a ->> 'description', 'price_fcfa', (a ->> 'prix')::integer, 'promo_price_fcfa', (a ->> 'promo')::integer)),
               coalesce(a -> 'couleurs', '[]'), coalesce(a -> 'tailles', '[]'), '{}', (a ->> 'stock')::integer, 2) ->> 'id')::uuid;
      -- Choix du client, prix par combinaison et caractéristiques (B72).
      if a ? 'choix' then perform public.set_product_choices(v_id, a -> 'choix', coalesce(a -> 'prix_choix', '[]')); end if;
      if a ? 'caracteristiques' then perform public.set_product_features(v_id, a -> 'caracteristiques'); end if;
    end if;
    if v_id is null then raise exception 'Article absent : %', a ->> 'nom'; end if;
    -- Photos déposées : rattachées, puis l'article est mis en vente.
    if d ->> 'action' = 'publier' and not exists (select 1 from public.product_media where product_id = v_id) then
      perform pg_temp.act_as(case when v_shop_id = v_shop.id then v_owner else v_admin end);
      for m in select f, o from jsonb_array_elements_text(a -> 'photos') with ordinality t(f, o) loop
        insert into public.product_media (product_id, kind, path, position, alt_text) values (v_id, 'photo', format('products/%s/%s.webp', v_id, m.f), m.o - 1, a ->> 'nom');
      end loop;
      perform private.publish_product(v_id);
    end if;
    v_out := v_out || jsonb_build_object('id', v_id, 'nom', a ->> 'nom', 'photos', case when exists (select 1 from public.product_media where product_id = v_id) then '[]' else a -> 'photos' end,
      'etat', (select status from public.products where id = v_id));
  end loop;
  return v_out;
end;
$f$;
select pg_temp.reprise({{DONNEES}}) as r;
