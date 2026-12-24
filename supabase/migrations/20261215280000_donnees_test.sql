-- =============================================================================
-- Données de test (demande du 15/12/2026) : une vingtaine de T-shirts de démonstration, marqués « test »,
-- et leur effacement choisi depuis l'admin (commandes, avis, articles et photos, catégories).
--   - Création : public.seed_test_tshirts(), réservée au rôle serveur (workflow GitHub « seed-staging »),
--     qui renvoie les chemins des photos à déposer dans le bucket catalog-public.
--   - Effacement : public.admin_purge_test_data(...), permission settings.manage, journalisé.
-- Les données réelles ne sont jamais touchées : seules les lignes is_test (et ce qui en dépend) le sont.
-- =============================================================================

alter table public.categories add column is_test boolean not null default false;
alter table public.products add column is_test boolean not null default false;
comment on column public.products.is_test is 'Article de démonstration, effaçable depuis l''admin (Données de test).';

-- Le journal du stock reste en ajout seul, sauf pendant l'effacement des données de test.
create or replace function private.stock_movements_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' and current_setting('burkibuy.test_purge', true) = 'on' then
    return old;
  end if;
  raise exception 'Le journal du stock est en ajout seul.' using errcode = '42501';
end;
$$;
revoke all on function private.stock_movements_guard() from public;
drop trigger stock_movements_append_only on public.stock_movements;
create trigger stock_movements_append_only
  before update or delete on public.stock_movements
  for each row execute function private.stock_movements_guard();

-- -----------------------------------------------------------------------------
-- Création des T-shirts de test (idempotente : un article déjà présent n'est pas recréé)
-- -----------------------------------------------------------------------------
create or replace function public.seed_test_tshirts()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  c record;
  p record;
  v_cat uuid;
  v_pid uuid;
  v_vid uuid;
  v_first_of_color uuid;
  v_sizes text[];
  v_size text;
  v_color text;
  v_hex text;
  v_code text;
  v_pos integer;
  v_media integer;
  v_img integer;
  v_on_hand integer;
  v_created integer := 0;
  v_uploads jsonb := '[]';
  v_path text;
  v_desc text;
  v_colors jsonb := '{"Noir":"#111827","Blanc":"#FFFFFF","Orange":"#FF7A00","Vert":"#10B981","Sable":"#E9DCC7",
    "Bleu nuit":"#1E3A8A","Rouge":"#DC2626","Gris chiné":"#9CA3AF","Rose":"#F9A8D4","Jaune":"#FACC15"}';
  v_codes jsonb := '{"Noir":"NOIR","Blanc":"BLANC","Orange":"ORANGE","Vert":"VERT","Sable":"SABLE",
    "Bleu nuit":"BLEU","Rouge":"ROUGE","Gris chiné":"GRIS","Rose":"ROSE","Jaune":"JAUNE"}';
begin
  -- Catégories de test (créées si absentes).
  for c in select * from (values
      ('test-t-shirts-homme', 'T-shirts Homme', 1),
      ('test-t-shirts-femme', 'T-shirts Femme', 2),
      ('test-t-shirts-enfant', 'T-shirts Enfant', 3),
      ('test-t-shirts-oversize', 'T-shirts Oversize', 4)) as t(slug, name, pos)
  loop
    insert into public.categories (slug, name, description, position, status, is_test)
    values (c.slug, c.name, 'Catégorie de démonstration (données de test).', 100 + c.pos, 'published', true)
    on conflict (slug) do nothing;
  end loop;

  for p in select * from (values
      -- n, catégorie, nom, prix, promo, fin de promo (jours), couleurs, gamme
      (1, 'homme', 'T-shirt Burkina Fière', 5000, 4000, 3, array['Noir', 'Blanc', 'Vert'], 'adulte'),
      (2, 'homme', 'T-shirt Ouaga Vibes', 6000, null, null, array['Blanc', 'Noir'], 'adulte'),
      (3, 'homme', 'T-shirt Faso Dan Fani', 6500, 5500, null, array['Sable', 'Noir', 'Orange'], 'adulte'),
      (4, 'homme', 'T-shirt Sahel Sunset', 5000, null, null, array['Orange', 'Sable'], 'adulte'),
      (5, 'homme', 'T-shirt Wend Kuuni', 5500, null, null, array['Bleu nuit', 'Blanc'], 'adulte'),
      (6, 'homme', 'T-shirt Kadiogo Street', 6000, 5000, 5, array['Gris chiné', 'Noir'], 'adulte'),
      (7, 'femme', 'T-shirt Yennenga', 6000, 4800, 2, array['Rouge', 'Noir', 'Blanc'], 'adulte'),
      (8, 'femme', 'T-shirt Bobo Groove', 5500, null, null, array['Jaune', 'Blanc'], 'adulte'),
      (9, 'femme', 'T-shirt Kongoussi Bloom', 5500, null, null, array['Rose', 'Blanc', 'Vert'], 'adulte'),
      (10, 'femme', 'T-shirt Faso Queen', 6000, null, null, array['Noir', 'Orange'], 'adulte'),
      (11, 'femme', 'T-shirt Karité Doux', 5500, 4500, null, array['Sable', 'Rose'], 'adulte'),
      (12, 'femme', 'T-shirt Mood Pastel', 5000, null, null, array['Rose', 'Jaune', 'Blanc'], 'adulte'),
      (13, 'enfant', 'T-shirt Petit Étalon', 3500, 3000, 4, array['Vert', 'Rouge'], 'enfant'),
      (14, 'enfant', 'T-shirt Mini Mood', 3500, null, null, array['Orange', 'Blanc'], 'enfant'),
      (15, 'enfant', 'T-shirt Lion du Faso', 4000, null, null, array['Jaune', 'Vert', 'Bleu nuit'], 'enfant'),
      (16, 'enfant', 'T-shirt Récré', 3000, null, null, array['Bleu nuit', 'Rouge'], 'enfant'),
      (17, 'oversize', 'T-shirt Oversize Harmattan', 8000, 6500, 1, array['Sable', 'Noir'], 'oversize'),
      (18, 'oversize', 'T-shirt Oversize Laafi', 7500, null, null, array['Blanc', 'Vert'], 'oversize'),
      (19, 'oversize', 'T-shirt Oversize Nuit de Ouaga', 9000, null, null, array['Noir', 'Bleu nuit'], 'oversize'),
      (20, 'oversize', 'T-shirt Oversize Barka', 8500, 7500, null, array['Gris chiné', 'Orange', 'Noir'], 'oversize'))
    as t(n, cat, name, price, promo, promo_days, colors, gamme)
  loop
    continue when exists (select 1 from public.products where slug = 'test-t-shirt-' || p.n);
    select id into v_cat from public.categories where slug = 'test-t-shirts-' || p.cat;
    v_desc := case p.gamme
      when 'enfant' then 'Coton peigné 160 g/m², doux pour la peau des enfants. Coupe droite confortable, col rond côtelé, coutures renforcées pour la récré.'
      when 'oversize' then 'Coton épais 220 g/m², tombé ample et structuré. Coupe oversize, épaules tombantes, col rond large. Taille grand : prenez votre taille habituelle pour un effet ample.'
      else 'Coton peigné 180 g/m², doux et respirant. Coupe droite, col rond côtelé, coutures renforcées. Impression résistante au lavage.'
    end || E'\n\nEntretien : lavage à 30 °C sur l''envers, pas de sèche-linge, repassage doux sur l''envers.'
      || E'\n\nArticle de démonstration (données de test).';
    insert into public.products (category_id, slug, name, description, product_kind, position, status, published_at,
                                 price_fcfa, promo_price_fcfa, promo_starts_at, promo_ends_at, is_test)
    values (v_cat, 'test-t-shirt-' || p.n, p.name, v_desc, 'textile', 100 + p.n, 'published',
            now() - make_interval(hours => (20 - p.n) * 36),
            p.price, p.promo,
            case when p.promo is not null then now() - interval '1 day' end,
            case when p.promo_days is not null then now() + make_interval(days => p.promo_days) end,
            true)
    returning id into v_pid;
    v_created := v_created + 1;

    v_sizes := case p.gamme
      when 'enfant' then array['4 ans', '6 ans', '8 ans', '10 ans', '12 ans']
      when 'oversize' then array['M', 'L', 'XL', 'XXL']
      else array['S', 'M', 'L', 'XL', 'XXL'] end;
    v_pos := 0;
    v_media := 0;
    -- Trois photos générales.
    for v_img in 1..3 loop
      v_path := 'products/' || v_pid || '/test-' || v_img || '.webp';
      insert into public.product_media (product_id, kind, path, alt_text, position, created_by)
      values (v_pid, 'photo', v_path, p.name || ', vue ' || v_img, v_media, null);
      v_uploads := v_uploads || jsonb_build_object('path', v_path, 'image', v_img);
      v_media := v_media + 1;
    end loop;

    foreach v_color in array p.colors loop
      v_hex := v_colors ->> v_color;
      v_code := v_codes ->> v_color;
      v_first_of_color := null;
      foreach v_size in array v_sizes loop
        insert into public.product_variants (product_id, sku, size, color_name, color_hex, material, availability,
                                             position, price_fcfa, promo_price_fcfa, created_by)
        values (v_pid,
                'TST-' || lpad(p.n::text, 2, '0') || '-' || v_code || '-' || upper(replace(replace(v_size, ' ans', 'A'), ' ', '')),
                v_size, v_color, v_hex,
                case p.gamme when 'oversize' then '100 % coton, 220 g/m²' when 'enfant' then '100 % coton peigné, 160 g/m²'
                             else '100 % coton peigné, 180 g/m²' end,
                -- Une combinaison indisponible sur un article sur cinq, pour voir l'affichage.
                case when p.n % 5 = 0 and v_pos = 1 then 'unavailable' else 'available' end::public.variant_availability,
                v_pos,
                case when v_size = 'XXL' then p.price + 500 end,
                case when v_size = 'XXL' and p.promo is not null then p.promo + 500 end,
                null)
        returning id into v_vid;
        v_first_of_color := coalesce(v_first_of_color, v_vid);
        -- Stock de démonstration (0 à 14 pièces), seuil d'alerte 3.
        v_on_hand := (p.n * 7 + v_pos * 5) % 15;
        insert into public.stock_levels (variant_id, on_hand, reorder_threshold) values (v_vid, v_on_hand, 3);
        if v_on_hand > 0 then
          insert into public.stock_movements (variant_id, kind, quantity, on_hand_after, reserved_after, note, actor_id)
          values (v_vid, 'receipt', v_on_hand, v_on_hand, 0, 'Stock de démonstration (données de test)', null);
        end if;
        v_pos := v_pos + 1;
      end loop;
      -- Deux photos par couleur.
      for v_img in 1..2 loop
        v_path := 'products/' || v_pid || '/test-' || v_code || '-' || v_img || '.webp';
        insert into public.product_media (product_id, variant_id, kind, path, alt_text, position, created_by)
        values (v_pid, v_first_of_color, 'photo', v_path, p.name || ', ' || lower(v_color) || ', vue ' || v_img, v_media, null);
        v_uploads := v_uploads || jsonb_build_object('path', v_path, 'image', 1 + (v_media % 3));
        v_media := v_media + 1;
      end loop;
    end loop;
  end loop;

  return jsonb_build_object('created', v_created, 'uploads', v_uploads);
end;
$$;
revoke all on function public.seed_test_tshirts() from public, anon, authenticated;
grant execute on function public.seed_test_tshirts() to service_role;

-- -----------------------------------------------------------------------------
-- Résumé et effacement (Administration → Données de test)
-- -----------------------------------------------------------------------------
create or replace function private.test_order_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select distinct i.order_id
  from public.order_items i
  join public.products p on p.id = i.product_id
  where p.is_test;
$$;
revoke all on function private.test_order_ids() from public;

create or replace function public.admin_test_data_summary()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'products', (select count(*) from public.products where is_test),
    'photos', (select count(*) from public.product_media m join public.products p on p.id = m.product_id where p.is_test),
    'categories', (select count(*) from public.categories where is_test),
    'orders', (select count(*) from private.test_order_ids()),
    'reviews', (select count(*) from public.product_reviews r join public.products p on p.id = r.product_id where p.is_test));
end;
$$;
revoke all on function public.admin_test_data_summary() from public, anon;
grant execute on function public.admin_test_data_summary() to authenticated;

create or replace function public.admin_purge_test_data(
  p_orders boolean default false,
  p_reviews boolean default false,
  p_products boolean default false,
  p_categories boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids uuid[];
  v_orders integer := 0;
  v_reviews integer := 0;
  v_products integer := 0;
  v_categories integer := 0;
  v_skipped integer := 0;
  v_paths jsonb := '[]';
  v_order uuid;
  r record;
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if not (coalesce(p_orders, false) or coalesce(p_reviews, false) or coalesce(p_products, false)
          or coalesce(p_categories, false)) then
    raise exception 'Choisissez au moins une donnée à effacer.' using errcode = '22023';
  end if;
  if p_products and not p_orders and exists (select 1 from private.test_order_ids()) then
    raise exception 'Des commandes contiennent ces articles : cochez aussi « Commandes ».' using errcode = '22023';
  end if;

  if p_orders then
    select coalesce(array_agg(id), '{}') into v_ids from private.test_order_ids() id;
    -- Réservations encore actives rendues au stock avant l'effacement.
    foreach v_order in array v_ids loop
      for r in select * from private.order_reserved(v_order) loop
        perform private.stock_release(r.variant_id, r.quantity, v_order);
      end loop;
    end loop;
    delete from public.notifications where data ->> 'order_id' = any (select x::text from unnest(v_ids) x);
    delete from public.orders where id = any (v_ids);
    get diagnostics v_orders = row_count;
  end if;

  if p_reviews then
    delete from public.product_reviews rv using public.products p where p.id = rv.product_id and p.is_test;
    get diagnostics v_reviews = row_count;
  end if;

  if p_products then
    select coalesce(jsonb_agg(m.path), '[]') into v_paths
    from public.product_media m join public.products p on p.id = m.product_id where p.is_test;
    perform set_config('burkibuy.test_purge', 'on', true);
    delete from public.products where is_test;
    get diagnostics v_products = row_count;
    perform set_config('burkibuy.test_purge', 'off', true);
  end if;

  if p_categories then
    -- Des sous-catégories vers les catégories mères ; une catégorie qui contient encore des articles est gardée.
    loop
      delete from public.categories c
      where c.is_test
        and not exists (select 1 from public.products x where x.category_id = c.id)
        and not exists (select 1 from public.categories k where k.parent_id = c.id);
      get diagnostics v_skipped = row_count;
      exit when v_skipped = 0;
      v_categories := v_categories + v_skipped;
    end loop;
    select count(*) into v_skipped from public.categories where is_test;
  end if;

  return jsonb_build_object('orders', v_orders, 'reviews', v_reviews, 'products', v_products,
                            'categories', v_categories, 'kept_categories', v_skipped, 'media_paths', v_paths);
end;
$$;
revoke all on function public.admin_purge_test_data(boolean, boolean, boolean, boolean) from public, anon;
grant execute on function public.admin_purge_test_data(boolean, boolean, boolean, boolean) to authenticated;
