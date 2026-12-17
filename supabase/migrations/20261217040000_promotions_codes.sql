-- Lot C3 (17/12/2026) : promotions groupées et codes promo.
-- 1. Promotion groupée : un montant ou un pourcentage appliqué d'un coup à plusieurs articles ou à une catégorie, avec
--    dates. Elle écrit le prix promotionnel des articles (mécanisme existant, D20) ; la retirer les remet au prix normal.
-- 2. Code promo : montant ou pourcentage sur les articles d'une commande, montant minimum, nombre d'utilisations, dates.
--    Appliqué par le serveur à la commande (place_order), enregistré sur la commande et affiché sur les reçus.
-- Gestion : permission catalog.manage (gérant, super administrateur).

-- -----------------------------------------------------------------------------
-- 1. Promotions groupées
-- -----------------------------------------------------------------------------
create table public.promotions (
  id           uuid primary key default gen_random_uuid(),
  name         text not null check (char_length(btrim(name)) between 2 and 80),
  kind         text not null check (kind in ('percent', 'amount')),
  value        integer not null check (value > 0),
  category_id  uuid references public.categories (id) on delete set null,
  product_ids  uuid[] not null default '{}',
  starts_at    timestamptz,
  ends_at      timestamptz,
  ended_at     timestamptz,
  created_by   uuid references auth.users (id) on delete set null,
  created_at   timestamptz not null default now(),
  check (kind <> 'percent' or value between 1 and 90),
  check (starts_at is null or ends_at is null or ends_at > starts_at)
);
comment on table public.promotions is 'Promotions groupées (lot C3) : historique ; le prix promotionnel est écrit sur les articles.';
alter table public.promotions enable row level security;
create policy "promotions: lecture équipe" on public.promotions for select to authenticated
  using (private.has_permission('catalog.manage'));
create trigger promotions_audit after insert or update or delete on public.promotions
  for each row execute function private.audit_row();

-- Prix promotionnel d'un prix normal (arrondi aux 5 FCFA inférieurs ; jamais sous 0, toujours sous le prix normal).
create or replace function private.promo_price(p_regular integer, p_kind text, p_value integer)
returns integer
language sql
immutable
set search_path = ''
as $$
  select case when p_regular is null then null
              else greatest(0, (floor((case when p_kind = 'percent' then p_regular * (100 - p_value) / 100.0
                                            else p_regular - p_value end) / 5) * 5)::integer) end;
$$;
revoke all on function private.promo_price(integer, text, integer) from public, anon;

create or replace function public.admin_create_promotion(
  p_name text,
  p_kind text,
  p_value integer,
  p_product_ids uuid[] default null,
  p_category_id uuid default null,
  p_starts_at timestamptz default null,
  p_ends_at timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
    and (p.id = any(coalesce(p_product_ids, '{}')) or (p_category_id is not null and p.category_id = p_category_id));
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
$$;

-- Fin d'une promotion : les articles qu'elle couvre reviennent au prix normal.
create or replace function public.admin_end_promotion(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_promo public.promotions;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_promo from public.promotions where id = p_id for update;
  if not found then
    raise exception 'Promotion introuvable.' using errcode = 'P0002';
  end if;
  if v_promo.ended_at is not null then
    return;
  end if;
  update public.promotions set ended_at = now() where id = p_id;
  update public.products set promo_price_fcfa = null, promo_starts_at = null, promo_ends_at = null
   where id = any(v_promo.product_ids)
     and promo_price_fcfa is not distinct from private.promo_price(price_fcfa, v_promo.kind, v_promo.value);
  update public.product_variants set promo_price_fcfa = null
   where product_id = any(v_promo.product_ids) and price_fcfa is not null
     and promo_price_fcfa is not distinct from private.promo_price(price_fcfa, v_promo.kind, v_promo.value);
end;
$$;

create or replace function public.admin_list_promotions()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'name', p.name, 'kind', p.kind, 'value', p.value, 'starts_at', p.starts_at, 'ends_at', p.ends_at,
      'ended_at', p.ended_at, 'created_at', p.created_at, 'category', c.name,
      'products', (select coalesce(jsonb_agg(x.name order by x.name), '[]') from public.products x where x.id = any(p.product_ids)),
      'state', case when p.ended_at is not null or (p.ends_at is not null and p.ends_at <= now()) then 'ended'
                    when p.starts_at is not null and p.starts_at > now() then 'scheduled' else 'active' end)
    order by p.created_at desc), '[]')
    from public.promotions p left join public.categories c on c.id = p.category_id);
end;
$$;

-- -----------------------------------------------------------------------------
-- 2. Codes promo
-- -----------------------------------------------------------------------------
create table public.promo_codes (
  id              uuid primary key default gen_random_uuid(),
  code            text not null unique check (code ~ '^[A-Z0-9_-]{3,20}$'),
  kind            text not null check (kind in ('percent', 'amount')),
  value           integer not null check (value > 0),
  min_order_fcfa  integer not null default 0 check (min_order_fcfa >= 0),
  max_uses        integer check (max_uses is null or max_uses > 0),
  once_per_customer boolean not null default true,
  starts_at       timestamptz,
  ends_at         timestamptz,
  active          boolean not null default true,
  created_by      uuid references auth.users (id) on delete set null,
  created_at      timestamptz not null default now(),
  check (kind <> 'percent' or value between 1 and 90),
  check (starts_at is null or ends_at is null or ends_at > starts_at)
);
comment on table public.promo_codes is 'Codes promo (lot C3), appliqués par le serveur à la commande.';
alter table public.promo_codes enable row level security;
create policy "codes promo: lecture équipe" on public.promo_codes for select to authenticated
  using (private.has_permission('catalog.manage'));
create trigger promo_codes_audit after insert or update or delete on public.promo_codes
  for each row execute function private.audit_row();

create table public.promo_code_uses (
  id         bigint generated always as identity primary key,
  code_id    uuid not null references public.promo_codes (id) on delete cascade,
  order_id   uuid not null unique references public.orders (id) on delete cascade,
  user_id    uuid references auth.users (id) on delete set null,
  discount_fcfa integer not null check (discount_fcfa >= 0),
  created_at timestamptz not null default now()
);
create index promo_code_uses_code_idx on public.promo_code_uses (code_id, user_id);
alter table public.promo_code_uses enable row level security;
create policy "codes promo: usages lus par l'équipe" on public.promo_code_uses for select to authenticated
  using (private.has_permission('catalog.manage'));

-- Remise d'un code pour un montant d'articles (erreur claire si le code ne s'applique pas).
-- Une commande annulée libère son utilisation.
create or replace function private.promo_discount(p_code text, p_items_total integer, p_user uuid)
returns table (code_id uuid, code text, discount integer)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  c public.promo_codes;
  v_uses integer;
begin
  select * into c from public.promo_codes pc where pc.code = upper(btrim(p_code));
  if not found or not c.active then
    raise exception 'Ce code promo n''existe pas.' using errcode = '22023';
  end if;
  if c.starts_at is not null and c.starts_at > now() then
    raise exception 'Ce code promo n''est pas encore valable.' using errcode = '22023';
  end if;
  if c.ends_at is not null and c.ends_at <= now() then
    raise exception 'Ce code promo a expiré.' using errcode = '22023';
  end if;
  if p_items_total < c.min_order_fcfa then
    raise exception 'Ce code est valable dès % FCFA d''articles.',
      replace(to_char(c.min_order_fcfa, 'FM999,999,999'), ',', U&'\202F') using errcode = '22023';
  end if;
  if c.max_uses is not null then
    select count(*) into v_uses from public.promo_code_uses u join public.orders o on o.id = u.order_id
    where u.code_id = c.id and o.status <> 'cancelled';
    if v_uses >= c.max_uses then
      raise exception 'Ce code promo a déjà été utilisé autant de fois que prévu.' using errcode = '22023';
    end if;
  end if;
  if c.once_per_customer and p_user is not null and exists (
       select 1 from public.promo_code_uses u join public.orders o on o.id = u.order_id
       where u.code_id = c.id and u.user_id = p_user and o.status <> 'cancelled') then
    raise exception 'Vous avez déjà utilisé ce code promo.' using errcode = '22023';
  end if;
  return query select c.id, c.code,
    least(p_items_total, case when c.kind = 'percent' then (p_items_total * c.value / 100)::integer else c.value end);
end;
$$;
revoke all on function private.promo_discount(text, integer, uuid) from public, anon, authenticated;

create table private.promo_checks (
  user_id uuid not null,
  at      timestamptz not null default now()
);
create index promo_checks_user_idx on private.promo_checks (user_id, at);
revoke all on private.promo_checks from public, anon, authenticated;

-- Vérification au panier (client) : remise prévue pour le panier actuel, ou { error } si le code ne s'applique pas.
create or replace function public.check_promo_code(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_total integer := 0;
  r record;
  v_item record;
  v_quote jsonb;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  -- Essais limités (10 par heure) pour qu'on ne devine pas les codes.
  if (select count(*) from private.promo_checks where user_id = v_uid and at > now() - interval '1 hour') >= 10 then
    raise exception 'Trop d''essais de code promo. Réessayez dans une heure.' using errcode = '22023';
  end if;
  insert into private.promo_checks (user_id) values (v_uid);
  for v_item in
    select i.*, (select jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'quantity', l.quantity))
                 from public.cart_item_lines l where l.cart_item_id = i.id) as lines
    from public.cart_items i where i.owner_id = v_uid
  loop
    begin
      v_quote := private.compute_quote_core(v_item.product_id, coalesce(v_item.lines, '[]'), null,
        v_item.creation_version_id, v_item.template_version_id, v_item.techniques, false);
      v_total := v_total + (v_quote ->> 'total_fcfa')::integer;
    exception when others then
      null;
    end;
  end loop;
  -- Le refus est renvoyé (et non levé) pour que l'essai reste compté.
  begin
    select * into r from private.promo_discount(p_code, v_total, v_uid);
  exception when sqlstate '22023' then
    return jsonb_build_object('error', sqlerrm, 'items_total_fcfa', v_total);
  end;
  return jsonb_build_object('code', r.code, 'discount_fcfa', r.discount, 'items_total_fcfa', v_total);
end;
$$;
revoke all on function public.check_promo_code(text) from public, anon;
grant execute on function public.check_promo_code(text) to authenticated;

create or replace function public.admin_save_promo_code(p_code jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid := nullif(p_code ->> 'id', '')::uuid;
  v_code text := upper(btrim(coalesce(p_code ->> 'code', '')));
  v_kind text := p_code ->> 'kind';
  v_value integer := (p_code ->> 'value')::integer;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_code !~ '^[A-Z0-9_-]{3,20}$' then
    raise exception 'Code : 3 à 20 lettres, chiffres, tirets (ex. TABASKI25).' using errcode = '22023';
  end if;
  if v_kind not in ('percent', 'amount') or v_value is null or v_value <= 0 or (v_kind = 'percent' and v_value > 90) then
    raise exception 'Réduction invalide : pourcentage de 1 à 90, ou montant positif.' using errcode = '22023';
  end if;
  if exists (select 1 from public.promo_codes pc where pc.code = v_code and pc.id is distinct from v_id) then
    raise exception 'Le code % existe déjà.', v_code using errcode = '22023';
  end if;
  if (p_code ->> 'ends_at') is not null
     and (p_code ->> 'ends_at')::timestamptz <= coalesce((p_code ->> 'starts_at')::timestamptz, now()) then
    raise exception 'La fin du code doit suivre son début.' using errcode = '22023';
  end if;
  if v_id is null then
    insert into public.promo_codes (code, kind, value, min_order_fcfa, max_uses, once_per_customer, starts_at, ends_at,
                                    active, created_by)
    values (v_code, v_kind, v_value, coalesce((p_code ->> 'min_order_fcfa')::integer, 0),
            nullif((p_code ->> 'max_uses')::integer, 0), coalesce((p_code ->> 'once_per_customer')::boolean, true),
            (p_code ->> 'starts_at')::timestamptz, (p_code ->> 'ends_at')::timestamptz,
            coalesce((p_code ->> 'active')::boolean, true), auth.uid())
    returning id into v_id;
  else
    update public.promo_codes
       set code = v_code, kind = v_kind, value = v_value,
           min_order_fcfa = coalesce((p_code ->> 'min_order_fcfa')::integer, 0),
           max_uses = nullif((p_code ->> 'max_uses')::integer, 0),
           once_per_customer = coalesce((p_code ->> 'once_per_customer')::boolean, true),
           starts_at = (p_code ->> 'starts_at')::timestamptz, ends_at = (p_code ->> 'ends_at')::timestamptz,
           active = coalesce((p_code ->> 'active')::boolean, true)
     where id = v_id;
    if not found then
      raise exception 'Code introuvable.' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
end;
$$;

create or replace function public.admin_list_promo_codes()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(to_jsonb(c) || jsonb_build_object(
      'uses', (select count(*) from public.promo_code_uses u join public.orders o on o.id = u.order_id
               where u.code_id = c.id and o.status <> 'cancelled'),
      'discount_total_fcfa', (select coalesce(sum(u.discount_fcfa), 0) from public.promo_code_uses u
                              join public.orders o on o.id = u.order_id where u.code_id = c.id and o.status <> 'cancelled'))
    order by c.created_at desc), '[]') from public.promo_codes c);
end;
$$;

-- -----------------------------------------------------------------------------
-- 3. Commande avec code promo (place_order) ; affichage de la remise au client et sur les reçus
-- -----------------------------------------------------------------------------
alter function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer) rename to place_order_core;
alter function public.place_order_core(uuid, public.fulfillment_mode, uuid, text, integer) set schema private;
revoke all on function private.place_order_core(uuid, public.fulfillment_mode, uuid, text, integer) from public, anon, authenticated;

create or replace function public.place_order(
  p_idempotency_key uuid,
  p_fulfillment public.fulfillment_mode,
  p_address_id uuid default null,
  p_note text default null,
  p_expected_total_fcfa integer default null,
  p_promo_code text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_result jsonb;
  v_order public.orders;
  r record;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  v_result := private.place_order_core(p_idempotency_key, p_fulfillment, p_address_id, p_note,
                                       case when nullif(btrim(p_promo_code), '') is null then p_expected_total_fcfa end);
  if (v_result ->> 'replayed')::boolean or nullif(btrim(p_promo_code), '') is null then
    return v_result;
  end if;
  select * into v_order from public.orders where id = (v_result ->> 'id')::uuid for update;
  select * into r from private.promo_discount(p_promo_code, v_order.items_total_fcfa, v_uid);
  update public.orders set discount_fcfa = r.discount, promo_code = r.code,
                           total_fcfa = items_total_fcfa + delivery_fee_fcfa - r.discount
   where id = v_order.id returning * into v_order;
  insert into public.promo_code_uses (code_id, order_id, user_id, discount_fcfa) values (r.code_id, v_order.id, v_uid, r.discount);
  if p_expected_total_fcfa is not null and p_expected_total_fcfa <> v_order.total_fcfa then
    raise exception 'Le total a changé (nouveau total : % FCFA). Vérifiez votre panier avant de valider.',
      v_order.total_fcfa using errcode = '22023';
  end if;
  return v_result || jsonb_build_object('total_fcfa', v_order.total_fcfa, 'discount_fcfa', r.discount);
end;
$$;
revoke all on function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer, text) from public, anon;
grant execute on function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer, text) to authenticated;

alter function public.get_order(uuid) rename to get_order_c3;
alter function public.get_order_c3(uuid) set schema private;
revoke all on function private.get_order_c3(uuid) from public, anon, authenticated;
create or replace function public.get_order(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return private.get_order_c3(p_order_id) || (select jsonb_build_object('discount_fcfa', o.discount_fcfa,
                                                                         'promo_code', o.promo_code)
                                              from public.orders o where o.id = p_order_id);
end;
$$;
revoke all on function public.get_order(uuid) from public, anon;
grant execute on function public.get_order(uuid) to authenticated;

alter function public.get_receipt(uuid) rename to get_receipt_c3;
alter function public.get_receipt_c3(uuid) set schema private;
revoke all on function private.get_receipt_c3(uuid) from public, anon, authenticated;
create or replace function public.get_receipt(p_payment_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v jsonb;
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  v := private.get_receipt_c3(p_payment_id);
  return jsonb_set(v, '{order}', (v -> 'order') || (select jsonb_build_object('discount_fcfa', o.discount_fcfa,
                                                                               'promo_code', o.promo_code)
                                                    from public.payments p join public.orders o on o.id = p.order_id
                                                    where p.id = p_payment_id));
end;
$$;
revoke all on function public.get_receipt(uuid) from public, anon;
grant execute on function public.get_receipt(uuid) to authenticated;

-- Droits des fonctions d'administration (vérification de permission dans chaque fonction).
revoke all on function public.admin_create_promotion(text, text, integer, uuid[], uuid, timestamptz, timestamptz) from public, anon;
grant execute on function public.admin_create_promotion(text, text, integer, uuid[], uuid, timestamptz, timestamptz) to authenticated;
revoke all on function public.admin_end_promotion(uuid) from public, anon;
grant execute on function public.admin_end_promotion(uuid) to authenticated;
revoke all on function public.admin_list_promotions() from public, anon;
grant execute on function public.admin_list_promotions() to authenticated;
revoke all on function public.admin_save_promo_code(jsonb) from public, anon;
grant execute on function public.admin_save_promo_code(jsonb) to authenticated;
revoke all on function public.admin_list_promo_codes() from public, anon;
grant execute on function public.admin_list_promo_codes() to authenticated;
