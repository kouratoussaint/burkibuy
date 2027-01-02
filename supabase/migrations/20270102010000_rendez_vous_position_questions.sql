-- Lot 10 (maquettes MK, GP et QA validées le 02/01/2027 à 03:35) : rendez-vous du jour, position et repère vocal d'une
-- adresse, questions sur un article.

------------------------------------------------------------------------------------------------------------------------
-- 1. Position et repère vocal
------------------------------------------------------------------------------------------------------------------------
insert into private.setting_specs (key, kind, is_public, label) values
  ('addresses.position', 'boolean', true, 'Position sur la carte'),
  ('addresses.voice', 'boolean', true, 'Repère vocal'),
  ('marketplace.questions', 'boolean', true, 'Questions sur les articles'),
  ('daily.rdv', 'json', false, 'Rendez-vous du jour')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values
  ('addresses.position', 'true', true), ('addresses.voice', 'true', true), ('marketplace.questions', 'true', true)
on conflict (key) do nothing;

alter table public.addresses
  add column if not exists lat double precision check (lat between -90 and 90),
  add column if not exists lng double precision check (lng between -180 and 180),
  add column if not exists voice_path text check (char_length(voice_path) <= 200),
  add column if not exists voice_seconds smallint check (voice_seconds between 1 and 60);
alter table public.addresses add constraint addresses_position_complete check ((lat is null) = (lng is null));
alter table public.addresses add constraint addresses_voice_complete check ((voice_path is null) = (voice_seconds is null));

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('address-voices', 'address-voices', false, 1048576, array['audio/mp4', 'audio/m4a', 'audio/x-m4a', 'audio/aac', 'audio/webm', 'audio/ogg', 'audio/mpeg'])
on conflict (id) do nothing;

-- Le repère déposé doit être dans le dossier de la personne.
create or replace function private.check_address_voice() returns trigger language plpgsql set search_path to '' as $$
begin
  if new.voice_path is not null and split_part(new.voice_path, '/', 1) <> new.user_id::text then
    raise exception 'Repère vocal invalide.' using errcode = '22023';
  end if;
  return new;
end $$;
revoke all on function private.check_address_voice() from public;
create trigger addresses_voice_owner before insert or update of voice_path, user_id on public.addresses
  for each row execute function private.check_address_voice();

-- Qui écoute : la personne, l'équipe qui suit les commandes, le vendeur ou le livreur d'une commande en cours.
create or replace function private.address_voice_readable(p_path text) returns boolean
  language sql stable security definer set search_path to '' as $$
  select split_part(p_path, '/', 1) = (select auth.uid())::text
    or private.has_permission('orders.read')
    or exists (select 1 from public.orders o
               where o.address ->> 'voice' = p_path and private.order_is_open(o.status)
                 and (o.courier_id = (select auth.uid()) or o.shop_id in (select private.my_shop_ids())));
$$;
revoke all on function private.address_voice_readable(text) from public;
grant execute on function private.address_voice_readable(text) to authenticated;
create index if not exists orders_voice_idx on public.orders ((address ->> 'voice')) where address ? 'voice';

create policy "address-voices: dépôt dans son dossier" on storage.objects for insert to authenticated
  with check (bucket_id = 'address-voices' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "address-voices: écoute" on storage.objects for select to authenticated
  using (bucket_id = 'address-voices' and private.address_voice_readable(name));

-- Fichier sans usage (ni adresse, ni commande en cours) : effacé par la tâche serveur.
create or replace function private.forget_address_voice(p_path text) returns void
  language plpgsql security definer set search_path to '' as $$
begin
  if p_path is null or exists (select 1 from public.addresses a where a.voice_path = p_path)
     or exists (select 1 from public.orders o where o.address ->> 'voice' = p_path) then
    return;
  end if;
  insert into private.pending_file_erasure (bucket, path) values ('address-voices', p_path) on conflict do nothing;
end $$;
revoke all on function private.forget_address_voice(text) from public;

create or replace function private.address_voice_changed() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if tg_op = 'DELETE' or old.voice_path is distinct from new.voice_path then
    perform private.forget_address_voice(old.voice_path);
  end if;
  return null;
end $$;
revoke all on function private.address_voice_changed() from public;
create trigger addresses_voice_erased after update or delete on public.addresses
  for each row execute function private.address_voice_changed();

-- La commande reçoit la position et le repère, puis les oublie une fois terminée.
do $$
declare d text := pg_get_functiondef((select oid from pg_proc where proname = 'place_order_parts' and prosrc ~ 'landmark'));
begin
  if position($q$'phone', v_address.phone));$q$ in d) = 0 then raise exception 'place_order_parts : adresse introuvable'; end if;
  execute replace(d, $q$'phone', v_address.phone));$q$,
    $q$'phone', v_address.phone, 'lat', v_address.lat, 'lng', v_address.lng, 'voice', v_address.voice_path, 'voice_seconds', v_address.voice_seconds));$q$);
end $$;

create or replace function private.order_forget_position() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if new.address ?| array['lat', 'voice'] and not private.order_is_open(new.status) then
    new.address := new.address - array['lat', 'lng', 'voice', 'voice_seconds'];
  end if;
  return new;
end $$;
create or replace function private.order_position_forgotten() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if old.address ?| array['lat', 'voice'] and not new.address ?| array['lat', 'voice'] then
    -- Même dérogation que l'effacement d'un compte : le journal n'est modifiable que pour retirer ces données.
    perform set_config('burkibuy.account_erasure', 'on', true);
    update private.audit_logs
       set before = case when before ? 'address' and jsonb_typeof(before -> 'address') = 'object' then jsonb_set(before, '{address}', (before -> 'address') - array['lat', 'lng', 'voice', 'voice_seconds']) else before end,
           after = case when after ? 'address' and jsonb_typeof(after -> 'address') = 'object' then jsonb_set(after, '{address}', (after -> 'address') - array['lat', 'lng', 'voice', 'voice_seconds']) else after end
     where entity = 'public.orders' and entity_id = new.id::text;
    perform set_config('burkibuy.account_erasure', 'off', true);
    perform private.forget_address_voice(old.address ->> 'voice');
  end if;
  return null;
end $$;
revoke all on function private.order_forget_position() from public;
revoke all on function private.order_position_forgotten() from public;
create trigger orders_forget_position before update of status on public.orders for each row execute function private.order_forget_position();
-- Après l'écriture du journal (ordre alphabétique des déclencheurs).
create trigger orders_position_forgotten after update of status on public.orders for each row execute function private.order_position_forgotten();

------------------------------------------------------------------------------------------------------------------------
-- 2. Questions sur un article
------------------------------------------------------------------------------------------------------------------------
create table public.product_questions (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  question text not null check (char_length(btrim(question)) between 3 and 300),
  created_at timestamptz not null default now(),
  answer text check (answer is null or char_length(btrim(answer)) between 1 and 500),
  answered_at timestamptz,
  answered_by uuid references auth.users (id) on delete set null,
  answer_from text check (answer_from in ('burkibuy', 'shop')),
  status text not null default 'visible' check (status in ('visible', 'hidden')),
  hidden_reason text check (char_length(hidden_reason) <= 300),
  reported_at timestamptz,
  check ((answer is null) = (answered_at is null))
);
create index product_questions_product_idx on public.product_questions (product_id, answered_at desc) where status = 'visible';
create index product_questions_user_idx on public.product_questions (user_id, created_at desc);
create index product_questions_open_idx on public.product_questions (created_at) where answer is null and status = 'visible';
alter table public.product_questions enable row level security;
revoke all on public.product_questions from anon, authenticated;
create trigger audit_product_questions after update or delete on public.product_questions for each row execute function private.audit_row();

-- Ni numéro, ni lien, ni adresse e-mail : la vente reste dans BurkiBuy, avec ses garanties.
create or replace function private.mask_contacts(p text) returns text language sql immutable set search_path to '' as $$
  select regexp_replace(regexp_replace(regexp_replace(p,
    '(https?://|www\.)\S+|\m\S+\.(com|net|org|bf|me|ly|app|io|shop)(/\S*)?', '•••', 'gi'),
    '\S+@\S+', '•••', 'g'),
    '(\+|00)?\d([\s./-]*\d){7,}', '•••', 'g');
$$;
revoke all on function private.mask_contacts(text) from public;

create or replace function private.question_json(q public.product_questions) returns jsonb
  language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('id', q.id, 'question', q.question, 'created_at', q.created_at, 'author', private.review_author(q.user_id),
    'answer', q.answer, 'answered_at', q.answered_at,
    'answer_by', case when q.answer is null then null when q.answer_from = 'shop' then (select s.name from public.products p join public.shops s on s.id = p.shop_id where p.id = q.product_id) else 'BurkiBuy' end);
$$;
revoke all on function private.question_json(public.product_questions) from public;

create or replace function public.product_questions_list(p_product_id uuid, p_limit integer default 20, p_offset integer default 0) returns jsonb
  language sql stable security definer set search_path to '' as $$
  select jsonb_build_object(
    'enabled', private.setting_on('marketplace.questions'),
    'count', (select count(*) from public.product_questions q where q.product_id = p_product_id and q.status = 'visible' and q.answer is not null),
    'mine', (select coalesce(jsonb_agg(private.question_json(q) order by q.created_at desc), '[]') from public.product_questions q
             where q.product_id = p_product_id and q.user_id = auth.uid() and q.status = 'visible' and q.answer is null),
    'items', (select coalesce(jsonb_agg(private.question_json(z) order by z.answered_at desc), '[]') from (
                select q.* from public.product_questions q where q.product_id = p_product_id and q.status = 'visible' and q.answer is not null
                order by q.answered_at desc limit least(greatest(coalesce(p_limit, 20), 1), 50) offset greatest(coalesce(p_offset, 0), 0)) z))
  where private.product_is_public(p_product_id);
$$;

create or replace function public.ask_question(p_product_id uuid, p_question text) returns jsonb
  language plpgsql security definer set search_path to '' as $$
declare
  v_uid uuid := auth.uid();
  v_text text := btrim(regexp_replace(private.mask_contacts(coalesce(p_question, '')), '\s+', ' ', 'g'));
  r record;
  q public.product_questions;
begin
  if v_uid is null or private.is_guest() then raise exception 'Connectez-vous pour poser une question.' using errcode = '42501'; end if;
  if not private.setting_on('marketplace.questions') then raise exception 'Les questions sont coupées pour le moment.' using errcode = '42501'; end if;
  if exists (select 1 from public.profiles where id = v_uid and status = 'suspended') then raise exception 'Votre compte est suspendu. Contactez BurkiBuy.' using errcode = '42501'; end if;
  if char_length(v_text) not between 3 and 300 then raise exception 'Écrivez votre question, en 300 caractères au plus.' using errcode = '22023'; end if;
  if not private.product_is_public(p_product_id) then raise exception 'Article introuvable.' using errcode = 'P0002'; end if;
  select p.name, s.id as shop, s.owner_id, s.is_platform into r from public.products p join public.shops s on s.id = p.shop_id where p.id = p_product_id;
  if r.owner_id = v_uid then raise exception 'C''est votre article : vous ne pouvez pas lui poser de question.' using errcode = '22023'; end if;
  perform pg_advisory_xact_lock(hashtext('question:' || v_uid));
  if (select count(*) from public.product_questions where user_id = v_uid and created_at > now() - interval '1 day') >= 10 then
    raise exception 'Vous avez posé beaucoup de questions aujourd''hui. Réessayez demain.' using errcode = '22023';
  end if;
  insert into public.product_questions (product_id, user_id, question) values (p_product_id, v_uid, v_text) returning * into q;
  if r.is_platform or r.owner_id is null then
    perform private.alert_team('review_low', 'team.question.new', jsonb_build_object('article', left(r.name, 80), 'question', left(v_text, 120)),
      jsonb_build_object('route', '/admin/avis?vue=questions', 'product_id', p_product_id));
  else
    perform private.notify(r.owner_id, 'shop.question_new', jsonb_build_object('article', left(r.name, 80), 'question', left(v_text, 120)),
      jsonb_build_object('route', '/ma-boutique/questions', 'question_id', q.id));
  end if;
  return private.question_json(q);
end $$;

create or replace function public.delete_my_question(p_id uuid) returns void language plpgsql security definer set search_path to '' as $$
begin
  delete from public.product_questions where id = p_id and user_id = auth.uid();
  if not found then raise exception 'Question introuvable.' using errcode = 'P0002'; end if;
end $$;

create or replace function private.question_rows(p_shop uuid, p_filter text, p_limit integer, p_offset integer) returns jsonb
  language sql stable security definer set search_path to '' as $$
  with r as (select q.*, p.name as product, p.shop_id as shop from public.product_questions q join public.products p on p.id = q.product_id
             where p_shop is null or (p.shop_id = p_shop and q.status = 'visible')),
  t as (select r.*, case p_filter when 'todo' then r.answer is null and r.status = 'visible' and (p_shop is not null or (select s.is_platform from public.shops s where s.id = r.shop))
                                  when 'answered' then r.answer is not null and r.status = 'visible' when 'reported' then r.reported_at is not null and r.status = 'visible'
                                  when 'hidden' then r.status = 'hidden' else true end as keep from r)
  select jsonb_build_object('enabled', private.setting_on('marketplace.questions'),
    'counts', (select jsonb_build_object(
        'todo', count(*) filter (where answer is null and status = 'visible' and (p_shop is not null or (select s.is_platform from public.shops s where s.id = r.shop))),
        'answered', count(*) filter (where answer is not null and status = 'visible'), 'reported', count(*) filter (where reported_at is not null and status = 'visible'),
        'hidden', count(*) filter (where status = 'hidden'), 'all', count(*)) from r),
    'items', (select coalesce(jsonb_agg(private.question_json(row(z.id, z.product_id, z.user_id, z.question, z.created_at, z.answer, z.answered_at, z.answered_by, z.answer_from, z.status, z.hidden_reason, z.reported_at)::public.product_questions)
                 || jsonb_build_object('product_id', z.product_id, 'product', z.product, 'thumb', private.product_thumb(z.product_id), 'status', z.status, 'hidden_reason', z.hidden_reason, 'reported_at', z.reported_at,
                      'shop', (select s.name from public.shops s where s.id = z.shop)) order by z.created_at desc), '[]')
              from (select * from t where keep order by created_at desc limit least(greatest(coalesce(p_limit, 50), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) z));
$$;
revoke all on function private.question_rows(uuid, text, integer, integer) from public;

create or replace function public.my_shop_questions(p_filter text default 'todo', p_limit integer default 50, p_offset integer default 0) returns jsonb
  language plpgsql stable security definer set search_path to '' as $$
begin
  return private.question_rows(private.need_my_shop(), p_filter, p_limit, p_offset);
end $$;

create or replace function public.admin_list_questions(p_filter text default 'todo', p_limit integer default 50, p_offset integer default 0) returns jsonb
  language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.has_permission('catalog.manage') then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  return private.question_rows(null, p_filter, p_limit, p_offset);
end $$;

-- Réponse du vendeur de l'article ou de l'équipe ; texte vide : la réponse est retirée.
create or replace function public.answer_question(p_id uuid, p_answer text) returns jsonb language plpgsql security definer set search_path to '' as $$
declare
  v_text text := nullif(btrim(private.mask_contacts(coalesce(p_answer, ''))), '');
  q public.product_questions;
  r record;
  v_first boolean;
  v_shop boolean;
begin
  if auth.uid() is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  select x.* into q from public.product_questions x where x.id = p_id for update;
  if not found then raise exception 'Question introuvable.' using errcode = 'P0002'; end if;
  select p.name, p.shop_id into r from public.products p where p.id = q.product_id;
  v_shop := q.status = 'visible' and r.shop_id in (select private.my_shop_ids());
  if not v_shop and not private.has_permission('catalog.manage') then raise exception 'Question introuvable.' using errcode = 'P0002'; end if;
  if char_length(v_text) > 500 then raise exception 'Réponse : 500 caractères au plus.' using errcode = '22023'; end if;
  v_first := q.answered_by is null and v_text is not null;
  update public.product_questions set answer = v_text, answered_at = case when v_text is not null then now() end,
    answered_by = coalesce(case when v_text is null then answered_by end, auth.uid()), answer_from = case when v_text is null then null when v_shop then 'shop' else 'burkibuy' end
  where id = p_id returning * into q;
  if v_first then
    perform private.notify(q.user_id, 'question.answered', jsonb_build_object('article', left(r.name, 80), 'reponse', left(v_text, 120)),
      jsonb_build_object('route', '/boutique/produit/' || q.product_id || '/questions', 'product_id', q.product_id));
  end if;
  return private.question_json(q);
end $$;

create or replace function public.report_question(p_id uuid) returns void language plpgsql security definer set search_path to '' as $$
declare q public.product_questions; v_name text;
begin
  if auth.uid() is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  update public.product_questions x set reported_at = coalesce(x.reported_at, now()) from public.products p
   where x.id = p_id and p.id = x.product_id and x.status = 'visible' and p.shop_id in (select private.my_shop_ids()) returning x.* into q;
  if not found then raise exception 'Question introuvable.' using errcode = 'P0002'; end if;
  select name into v_name from public.products where id = q.product_id;
  perform private.alert_team('report', 'team.question.reported', jsonb_build_object('article', left(v_name, 80), 'question', left(q.question, 120)),
    jsonb_build_object('route', '/admin/avis?vue=questions', 'product_id', q.product_id));
end $$;

create or replace function public.admin_set_question_visibility(p_id uuid, p_visible boolean, p_reason text default null) returns void
  language plpgsql security definer set search_path to '' as $$
begin
  if not private.has_permission('catalog.manage') then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  if not p_visible and nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'Indiquez pourquoi vous masquez cette question.' using errcode = '22023'; end if;
  update public.product_questions set status = case when p_visible then 'visible' else 'hidden' end,
    hidden_reason = case when p_visible then null else left(btrim(p_reason), 300) end, reported_at = null where id = p_id;
  if not found then raise exception 'Question introuvable.' using errcode = 'P0002'; end if;
end $$;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('shop.question_new', 'account', 'client', 'Question sur {{article}}', '« {{question}} » Répondez vite : le client attend pour commander.', '« {{question}} »', 'Vendeur : un client pose une question sur un article'),
  ('question.answered', 'account', 'client', 'Réponse à votre question', '« {{article}} » : {{reponse}}', '« {{article}} » : {{reponse}}', 'Client : réponse à sa question sur un article'),
  ('team.question.new', 'system', 'team', 'Question sur un article BurkiBuy', '{{article}} : « {{question}} »', '{{article}} : « {{question}} »', 'Équipe : question sur un article de BurkiBuy'),
  ('team.question.reported', 'system', 'team', 'Question signalée', '{{article}} : « {{question}} »', '{{article}} : « {{question}} »', 'Équipe : un vendeur signale une question'),
  ('promo.daily', 'promotions', 'client', '{{titre}}', '{{message}}', '{{message}}', 'Client : rendez-vous du jour')
on conflict (code) do nothing;
do $$ begin
  -- Questions réglées avec les avis dans « Mes notifications » du vendeur.
  execute replace(pg_get_functiondef('private.shop_notice_choice(uuid, text)'::regprocedure), $q$when 'shop.review_new' then 'review'$q$, $q$when 'shop.review_new' then 'review' when 'shop.question_new' then 'review'$q$);
end $$;

------------------------------------------------------------------------------------------------------------------------
-- 3. Rendez-vous du jour
------------------------------------------------------------------------------------------------------------------------
create or replace function private.check_daily_setting() returns trigger language plpgsql set search_path to '' as $$
declare v jsonb := new.value;
begin
  if jsonb_typeof(v) <> 'object' or coalesce(v ->> 'time', '') !~ '^([01]\d|2[0-3]):[0-5]\d$' then raise exception 'Rendez-vous du jour : choisissez une heure.' using errcode = '22023'; end if;
  if (v ->> 'time') < '07:00' or (v ->> 'time') > '21:00' then raise exception 'Rendez-vous du jour : entre 07:00 et 21:00, pour ne réveiller personne.' using errcode = '22023'; end if;
  if jsonb_typeof(v -> 'week') is distinct from 'array' or jsonb_array_length(v -> 'week') <> 7
     or exists (select 1 from jsonb_array_elements_text(v -> 'week') t where t not in ('deal', 'new', 'favorites', 'shop', 'none')) then
    raise exception 'Rendez-vous du jour : choisissez un sujet pour chaque jour.' using errcode = '22023';
  end if;
  new.value := jsonb_build_object('on', coalesce((v ->> 'on')::boolean, false), 'time', v ->> 'time', 'week', v -> 'week',
    'strict', coalesce((v ->> 'strict')::boolean, true), 'slow', coalesce((v ->> 'slow')::boolean, true));
  return new;
exception when invalid_text_representation then raise exception 'Rendez-vous du jour invalide.' using errcode = '22023';
end $$;
revoke all on function private.check_daily_setting() from public;
create trigger app_settings_daily before insert or update on public.app_settings for each row when (new.key = 'daily.rdv') execute function private.check_daily_setting();
-- Semaine : lundi à dimanche.
insert into public.app_settings (key, value, is_public) values ('daily.rdv',
  '{"on": true, "time": "18:30", "week": ["deal", "new", "favorites", "deal", "shop", "deal", "none"], "strict": true, "slow": true}', false)
on conflict (key) do nothing;

create table private.daily_sends (
  id uuid primary key default gen_random_uuid(),
  day date not null unique,
  topic text not null,
  product_id uuid references public.products (id) on delete set null,
  shop_id uuid references public.shops (id) on delete set null,
  recipients integer not null default 0,
  sent_at timestamptz not null default now()
);
create table private.daily_deliveries (
  send_id uuid not null references private.daily_sends (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  sent_at timestamptz not null default now(),
  opened_at timestamptz,
  primary key (send_id, user_id)
);
create index daily_deliveries_user_idx on private.daily_deliveries (user_id, sent_at desc);

create or replace function private.faso_day(p timestamptz default now()) returns date language sql stable set search_path to '' as $$
  select (p at time zone 'Africa/Ouagadougou')::date $$;
revoke all on function private.faso_day(timestamptz) from public;

-- Offre du jour : la plus forte baisse parmi les vraies promos, sans reprendre celle des 14 derniers jours s'il y en a d'autres.
create or replace function private.daily_deal(p_day date) returns setof private.site_item language sql stable security definer set search_path to '' as $$
  select i.* from private.site_items() i
  where i.on_promo and i.in_stock
  order by exists (select 1 from private.daily_sends d where d.product_id = i.id and d.topic = 'deal' and d.day < p_day and d.day > p_day - 14),
           (i.regular - i.price) desc, i.sold desc, i.id limit 1;
$$;
revoke all on function private.daily_deal(date) from public;

create or replace function public.daily_offer() returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce((select jsonb_build_object('product_id', i.id, 'card', private.site_card(i), 'ends_at', i.ends_at,
      'others', (select count(*) from private.site_items() x where x.on_promo and x.in_stock and x.id <> i.id))
    from private.daily_deal(private.faso_day()) i), '{"product_id": null, "others": 0}');
$$;

create or replace function private.price_text(p integer) returns text language sql immutable set search_path to '' as $$
  select replace(private.fcfa_text(p), ' FCFA', ' F') $$;
revoke all on function private.price_text(integer) from public;

-- Ce que dit le rendez-vous, pour une personne (favoris) ou pour tous ; null : rien à dire.
create or replace function private.daily_message(p_topic text, p_day date, p_user uuid default null) returns jsonb
  language plpgsql stable security definer set search_path to '' as $$
declare i private.site_item; n integer; s record; v_end text;
begin
  if p_topic = 'deal' then
    select * into i from private.daily_deal(p_day);
    if i.id is null then return null; end if;
    select count(*) into n from private.site_items() x where x.on_promo and x.in_stock and x.id <> i.id;
    v_end := case when private.faso_day(i.ends_at) = p_day then ', jusqu''à ce soir' else '' end;
    return jsonb_build_object('titre', 'L''offre du jour : ' || private.price_text(i.regular - i.price) || ' de moins',
      'message', left(i.name, 70) || ' à ' || private.price_text(i.price) || v_end || '.' || case when n > 1 then ' Et ' || n || ' autres promos.' when n = 1 then ' Et une autre promo.' else '' end,
      'route', '/offre-du-jour', 'product_id', i.id, 'image', private.product_thumb(i.id));
  elsif p_topic = 'new' then
    select count(*) into n from private.site_items() x where x.in_stock and x.published_at > now() - interval '7 days';
    if n = 0 then return null; end if;
    select * into i from private.site_items() x where x.in_stock and x.published_at > now() - interval '7 days' order by x.published_at desc limit 1;
    return jsonb_build_object('titre', 'Nouveau cette semaine', 'message', case when n = 1 then left(i.name, 80) || ' vient d''arriver, à ' || private.price_text(i.price) || '.'
      else n || ' articles viennent d''arriver, dont ' || left(i.name, 70) || '.' end, 'route', '/decouvrir/nouveautes', 'product_id', i.id, 'image', private.product_thumb(i.id));
  elsif p_topic = 'favorites' then
    select x.* into i from private.site_items(null, array(select f.product_id from public.favorites f where f.user_id = p_user)) x
    where x.on_promo and x.in_stock order by (x.regular - x.price) desc limit 1;
    if i.id is null then return null; end if;
    return jsonb_build_object('titre', 'Votre favori est en promo', 'message', left(i.name, 80) || ' est à ' || private.price_text(i.price) || ' au lieu de ' || private.price_text(i.regular) || '.',
      'route', '/boutique/produit/' || i.id, 'product_id', i.id, 'image', private.product_thumb(i.id));
  elsif p_topic = 'shop' then
    select z.* into s from (
      select h.id, h.name, h.logo_path, count(*)::integer as n, (select round(avg(r.rating), 1) from public.product_reviews r join public.products p on p.id = r.product_id where p.shop_id = h.id and r.status = 'visible') as note,
             (select max(d.day) from private.daily_sends d where d.shop_id = h.id and d.day < p_day) as last
      from public.shops h join private.site_items() x on x.shop_id = h.id where h.status = 'open' and not h.is_platform and x.in_stock group by h.id) z
    where z.n >= 3 order by z.last nulls first, z.note desc nulls last, z.n desc, z.id limit 1;
    if s.id is null then return null; end if;
    return jsonb_build_object('titre', 'Une boutique à découvrir', 'message', s.name || case when s.note is not null then ', notée ' || replace(s.note::text, '.', ',') || ' sur 5' else '' end || ', vous propose ' || s.n || ' articles.',
      'route', '/boutique/' || s.id, 'shop_id', s.id);
  end if;
  return null;
end $$;
revoke all on function private.daily_message(text, date, uuid) from public;

-- Sujet du jour ; s'il est vide et que la console l'accepte, un autre sujet le remplace.
create or replace function private.daily_topic(p_day date) returns text language plpgsql stable security definer set search_path to '' as $$
declare c jsonb; t text; x text;
begin
  select value into c from public.app_settings where key = 'daily.rdv';
  t := c -> 'week' ->> (extract(isodow from p_day)::integer - 1);
  if t is null or t in ('none', 'favorites') or private.daily_message(t, p_day) is not null then return t; end if;
  if not coalesce((c ->> 'strict')::boolean, true) then
    foreach x in array array['deal', 'new', 'shop'] loop
      if private.daily_message(x, p_day) is not null then return x; end if;
    end loop;
  end if;
  return 'none';
end $$;
revoke all on function private.daily_topic(date) from public;

-- Personne qui n'a rien ouvert dans ses 7 derniers envois : un seul par semaine.
create or replace function private.daily_slowed(p_user uuid) returns boolean language sql stable security definer set search_path to '' as $$
  select count(*) = 7 and bool_and(opened_at is null) from (select opened_at from private.daily_deliveries where user_id = p_user order by sent_at desc limit 7) z;
$$;
revoke all on function private.daily_slowed(uuid) from public;

create or replace function private.send_daily() returns integer language plpgsql security definer set search_path to '' as $$
declare
  c jsonb; v_day date := private.faso_day(); v_now time := (now() at time zone 'Africa/Ouagadougou')::time; v_topic text; m jsonb; s private.daily_sends; u uuid; n integer := 0;
begin
  select value into c from public.app_settings where key = 'daily.rdv';
  if c is null or not (c ->> 'on')::boolean or v_now < (c ->> 'time')::time or v_now > (c ->> 'time')::time + interval '2 hours'
     or exists (select 1 from private.daily_sends where day = v_day) then return 0; end if;
  -- Un seul message marketing par jour : une annonce aux clients, envoyée ou programmée aujourd'hui, prend la place.
  if exists (select 1 from public.announcements a where a.audience <> 'sellers' and private.faso_day(coalesce(a.sent_at, a.scheduled_at)) = v_day) then return 0; end if;
  v_topic := private.daily_topic(v_day);
  if v_topic = 'none' then return 0; end if;
  if v_topic <> 'favorites' then m := private.daily_message(v_topic, v_day); end if;
  insert into private.daily_sends (day, topic, product_id, shop_id) values (v_day, v_topic, (m ->> 'product_id')::uuid, (m ->> 'shop_id')::uuid) on conflict (day) do nothing returning * into s;
  if s.id is null then return 0; end if;
  for u in select r.user_id from private.announcement_recipients('all', null) r
           where exists (select 1 from public.device_tokens t where t.user_id = r.user_id)
             and coalesce((select p.promotions and p.push from public.notification_preferences p where p.user_id = r.user_id), true)
             and (not coalesce((c ->> 'slow')::boolean, true) or not private.daily_slowed(r.user_id)
                  or not exists (select 1 from private.daily_deliveries d where d.user_id = r.user_id and d.sent_at > now() - interval '6 days 12 hours')) loop
    if v_topic = 'favorites' then m := private.daily_message(v_topic, v_day, u); end if;
    continue when m is null;
    insert into private.daily_deliveries (send_id, user_id) values (s.id, u);
    perform private.notify(u, 'promo.daily', m, jsonb_strip_nulls(jsonb_build_object('route', (m ->> 'route') || '?rdv=' || s.id, 'image', m ->> 'image')));
    n := n + 1;
  end loop;
  update private.daily_sends set recipients = n where id = s.id;
  -- Durée annoncée dans la politique de confidentialité : 12 mois.
  delete from private.daily_sends where day < v_day - 365;
  return n;
end $$;
revoke all on function private.send_daily() from public;

create or replace function public.daily_opened(p_id uuid) returns void language sql security definer set search_path to '' as $$
  update private.daily_deliveries set opened_at = coalesce(opened_at, now()) where send_id = p_id and user_id = auth.uid();
$$;

-- Essai : le sujet du jour (ou le premier qui a quelque chose à dire), à soi-même.
create or replace function public.admin_daily_test() returns text language plpgsql security definer set search_path to '' as $$
declare m jsonb; t text;
begin
  if not private.has_permission('settings.manage') then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  foreach t in array array[private.daily_topic(private.faso_day()), 'deal', 'new', 'shop'] loop
    m := private.daily_message(t, private.faso_day(), auth.uid());
    exit when m is not null;
  end loop;
  if m is null then raise exception 'Rien à envoyer : aucune promo, aucune nouveauté et aucune boutique à montrer.' using errcode = '22023'; end if;
  perform private.notify(auth.uid(), 'promo.daily', m, jsonb_strip_nulls(jsonb_build_object('route', m ->> 'route', 'image', m ->> 'image')));
  return m ->> 'titre';
end $$;

create or replace function public.admin_daily_results(p_days integer default 7) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_from timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 7), 1), 90));
begin
  if not (private.has_permission('settings.manage') or private.has_permission('notifications.manage')) then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  return (
    with d as materialized (select s.topic, x.user_id, x.opened_at from private.daily_deliveries x join private.daily_sends s on s.id = x.send_id where x.sent_at >= v_from),
    o as materialized (
      -- Commande passée dans les 24 heures après l'ouverture, comptée une seule fois (dernière ouverture).
      select distinct on (r.id) r.id, r.items_total_fcfa, d.topic from d join public.orders r on r.owner_id = d.user_id and r.status <> 'cancelled'
       and r.created_at between d.opened_at and d.opened_at + interval '24 hours' order by r.id, d.opened_at desc)
    select jsonb_build_object('sent', (select count(*) from d), 'people', (select count(distinct user_id) from d), 'opened', (select count(*) from d where opened_at is not null),
      'orders', (select count(*) from o), 'sales_fcfa', (select coalesce(sum(items_total_fcfa), 0) from o),
      'topics', (select coalesce(jsonb_agg(jsonb_build_object('topic', z.topic, 'sent', z.sent, 'opened', z.opened, 'orders', (select count(*) from o where o.topic = z.topic)) order by z.opened::numeric / z.sent desc), '[]')
                 from (select topic, count(*) as sent, count(opened_at) as opened from d group by topic) z),
      'muted', (select count(*) from public.notification_preferences p where not p.promotions and p.updated_at >= v_from and not exists (select 1 from public.user_roles r where r.user_id = p.user_id)),
      'slowed', (select count(*) from (select distinct user_id from private.daily_deliveries) u where private.daily_slowed(u.user_id))));
end $$;

do $$ begin
  execute replace(pg_get_functiondef('private.watch_marketplace()'::regprocedure), 'perform private.send_due_announcements();', E'perform private.send_due_announcements();\n  perform private.send_daily();');
  execute replace(pg_get_functiondef('private.audit_setting_label(text)'::regprocedure), $q$when 'app.guide' then$q$,
    $q$when 'addresses.position' then 'Position sur la carte' when 'addresses.voice' then 'Repère vocal' when 'marketplace.questions' then 'Questions sur les articles' when 'daily.rdv' then 'Rendez-vous du jour' when 'app.guide' then$q$);
  execute replace(pg_get_functiondef('private.audit_entity_label(text)'::regprocedure), $q$when 'public.product_reviews' then 'Avis'$q$, $q$when 'public.product_reviews' then 'Avis' when 'public.product_questions' then 'Questions'$q$);
  execute replace(pg_get_functiondef('public.site_menu()'::regprocedure), $q$'product.reassurance', $q$, $q$'product.reassurance', 'addresses.position', 'addresses.voice', 'marketplace.questions', $q$);
end $$;

------------------------------------------------------------------------------------------------------------------------
-- 4. Droits d'appel
------------------------------------------------------------------------------------------------------------------------
revoke all on function public.product_questions_list(uuid, integer, integer), public.ask_question(uuid, text), public.delete_my_question(uuid), public.my_shop_questions(text, integer, integer),
  public.admin_list_questions(text, integer, integer), public.answer_question(uuid, text), public.report_question(uuid), public.admin_set_question_visibility(uuid, boolean, text),
  public.daily_offer(), public.daily_opened(uuid), public.admin_daily_test(), public.admin_daily_results(integer) from public, anon;
grant execute on function public.product_questions_list(uuid, integer, integer), public.daily_offer() to anon, authenticated;
grant execute on function public.ask_question(uuid, text), public.delete_my_question(uuid), public.my_shop_questions(text, integer, integer), public.admin_list_questions(text, integer, integer),
  public.answer_question(uuid, text), public.report_question(uuid), public.admin_set_question_visibility(uuid, boolean, text), public.daily_opened(uuid), public.admin_daily_test(), public.admin_daily_results(integer) to authenticated;
