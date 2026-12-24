-- Fiche article v6 (maquettes FP validées le 16/12/2026 à 23:45, lot F1).
-- 1. Réglages d'affichage de la boutique, publics et modifiables en console :
--    remise en montant ou en pourcentage, « N vendus » (seuil, cartes, fiche), message et lien du partage
--    (lien de l'application), quantité limitée au stock, maximum par article, « Plus que N en stock ».
-- 2. Stock disponible d'un article publié, lisible par la boutique (limite de la quantité sur la fiche).
-- 3. Le devis (panier et commande) refuse une quantité au-delà du stock disponible ou du maximum réglé.

-- -----------------------------------------------------------------------------
-- 1. Réglages
-- -----------------------------------------------------------------------------
alter table private.setting_specs drop constraint setting_specs_kind_check;
alter table private.setting_specs add constraint setting_specs_kind_check
  check (kind in ('boolean', 'text', 'long_text', 'e164', 'money', 'hours', 'integer',
                  'city_money', 'city_hours', 'string_list', 'json'));

create or replace function private.validate_setting(p_kind text, p_label text, p_value jsonb)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  c record;
  v jsonb := p_value;
begin
  if jsonb_typeof(v) = 'string' and p_kind in ('text', 'long_text', 'e164') then
    v := to_jsonb(btrim(v #>> '{}'));
    if v #>> '{}' = '' then v := 'null'; end if;
  end if;
  case p_kind
    when 'boolean' then
      if jsonb_typeof(v) <> 'boolean' then raise exception '% : oui ou non.', p_label using errcode = '22023'; end if;
    when 'text' then
      if jsonb_typeof(v) not in ('string', 'null') or char_length(coalesce(v #>> '{}', '')) > 200 then
        raise exception '% : 200 caractères au plus.', p_label using errcode = '22023';
      end if;
    when 'long_text' then
      if jsonb_typeof(v) not in ('string', 'null') or char_length(coalesce(v #>> '{}', '')) > 5000 then
        raise exception '% : 5 000 caractères au plus.', p_label using errcode = '22023';
      end if;
    when 'e164' then
      if jsonb_typeof(v) not in ('string', 'null')
         or (jsonb_typeof(v) = 'string' and (v #>> '{}') !~ '^\+[1-9][0-9]{7,14}$') then
        raise exception '% : numéro au format international, ex. +22670000000.', p_label using errcode = '22023';
      end if;
    when 'money', 'hours', 'integer' then
      if jsonb_typeof(v) <> 'number' or (v #>> '{}')::numeric < 0 or (v #>> '{}')::numeric > 1000000
         or (v #>> '{}')::numeric <> trunc((v #>> '{}')::numeric) then
        raise exception '% : un nombre entier positif.', p_label using errcode = '22023';
      end if;
    when 'city_money', 'city_hours' then
      if jsonb_typeof(v) <> 'object' then raise exception '% : valeurs par ville attendues.', p_label using errcode = '22023'; end if;
      for c in select * from jsonb_each(v) loop
        if btrim(c.key) = '' or jsonb_typeof(c.value) <> 'number' or (c.value #>> '{}')::numeric < 0
           or (c.value #>> '{}')::numeric > 1000000 or (c.value #>> '{}')::numeric <> trunc((c.value #>> '{}')::numeric) then
          raise exception '% : « % » doit être un nombre entier positif.', p_label, c.key using errcode = '22023';
        end if;
      end loop;
    when 'string_list' then
      if jsonb_typeof(v) <> 'array' or exists (select 1 from jsonb_array_elements(v) x
                                                where jsonb_typeof(x) <> 'string' or char_length(x #>> '{}') > 200) then
        raise exception '% : liste de textes (200 caractères au plus chacun).', p_label using errcode = '22023';
      end if;
    when 'json' then
      if jsonb_typeof(v) not in ('object', 'array') or octet_length(v::text) > 50000 then
        raise exception '% : contenu invalide.', p_label using errcode = '22023';
      end if;
  end case;
  return v;
end;
$$;
revoke all on function private.validate_setting(text, text, jsonb) from public, anon;

insert into private.setting_specs (key, kind, is_public, label) values
  ('shop.discount_as_amount', 'boolean', true, 'Remise affichée en montant'),
  ('shop.sales_badge_min', 'integer', true, 'Ventes affichées à partir de'),
  ('shop.sales_badge_cards', 'boolean', true, 'Ventes affichées sur les cartes'),
  ('shop.sales_badge_product', 'boolean', true, 'Ventes affichées sur la fiche article'),
  ('share.message', 'text', true, 'Message du partage'),
  ('share.app_url', 'text', true, 'Lien de l''application'),
  ('orders.limit_qty_to_stock', 'boolean', true, 'Quantité limitée au stock disponible'),
  ('orders.max_qty_per_item', 'integer', true, 'Maximum par commande et par article'),
  ('product.low_stock_note', 'boolean', true, '« Plus que N en stock » sous le seuil d''alerte')
on conflict (key) do nothing;

-- Valeurs de départ : celles des maquettes validées. Le lien de l'application est celui du Play Store
-- (package com.fasosoft.burkibuy, D31) ; il fonctionnera après la publication (lot 9.5) et reste modifiable.
-- Maximum par article : 0 = sans maximum (la boutique en fixe un si elle le souhaite).
insert into public.app_settings (key, value, is_public) values
  ('shop.discount_as_amount', 'true', true),
  ('shop.sales_badge_min', '10', true),
  ('shop.sales_badge_cards', 'true', true),
  ('shop.sales_badge_product', 'true', true),
  ('share.message', to_jsonb('Regarde « {nom} » sur BurkiBuy : {prix}. {lien}'::text), true),
  ('share.app_url', to_jsonb('https://play.google.com/store/apps/details?id=com.fasosoft.burkibuy'::text), true),
  ('orders.limit_qty_to_stock', 'true', true),
  ('orders.max_qty_per_item', '0', true),
  ('product.low_stock_note', 'true', true)
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Stock disponible d'un article publié (boutique, visiteurs compris)
-- -----------------------------------------------------------------------------
create or replace function public.product_available(p_product_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select case when private.product_is_public(p_product_id)
              then coalesce((select greatest(on_hand - reserved, 0) from public.product_stock where product_id = p_product_id), 0)
         end;
$$;
revoke all on function public.product_available(uuid) from public;
grant execute on function public.product_available(uuid) to anon, authenticated;

-- -----------------------------------------------------------------------------
-- 3. Devis : quantité plafonnée (stock disponible, maximum par article)
-- -----------------------------------------------------------------------------
-- Le devis existant devient le cœur ; panier, mise à jour du panier et commande passent par l'enveloppe.
alter function public.compute_quote(uuid, jsonb, uuid, uuid, uuid, jsonb, boolean) rename to compute_quote_core;
alter function public.compute_quote_core(uuid, jsonb, uuid, uuid, uuid, jsonb, boolean) set schema private;
revoke all on function private.compute_quote_core(uuid, jsonb, uuid, uuid, uuid, jsonb, boolean) from public, anon, authenticated;

create or replace function public.compute_quote(
  p_product_id uuid,
  p_lines jsonb,
  p_creation_id uuid default null,
  p_creation_version_id uuid default null,
  p_template_version_id uuid default null,
  p_techniques jsonb default '{}',
  p_save boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_total integer := 0;
  v_available integer;
  v_max integer;
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  -- Quantité totale demandée ; une ligne mal formée est laissée au cœur, qui la refuse avec son message.
  begin
    select coalesce(sum((l ->> 'quantity')::integer), 0) into v_total
    from jsonb_array_elements(case when jsonb_typeof(p_lines) = 'array' then p_lines else '[]' end) l;
  exception when others then
    v_total := 0;
  end;
  if v_total > 0 then
    if coalesce((select value = 'true'::jsonb from public.app_settings where key = 'orders.limit_qty_to_stock'), false) then
      select greatest(on_hand - reserved, 0) into v_available from public.product_stock where product_id = p_product_id;
      v_available := coalesce(v_available, 0);
      if v_total > v_available then
        if v_available = 0 then
          raise exception 'Article épuisé pour le moment.' using errcode = '22023';
        end if;
        raise exception 'Plus que % en stock pour cet article.', v_available using errcode = '22023';
      end if;
    end if;
    select (value #>> '{}')::integer into v_max from public.app_settings where key = 'orders.max_qty_per_item';
    if coalesce(v_max, 0) > 0 and v_total > v_max then
      raise exception '% au plus par commande pour cet article.', v_max using errcode = '22023';
    end if;
  end if;
  return private.compute_quote_core(p_product_id, p_lines, p_creation_id, p_creation_version_id,
                                    p_template_version_id, p_techniques, p_save);
end;
$$;
revoke all on function public.compute_quote(uuid, jsonb, uuid, uuid, uuid, jsonb, boolean) from public, anon;
grant execute on function public.compute_quote(uuid, jsonb, uuid, uuid, uuid, jsonb, boolean) to authenticated;
