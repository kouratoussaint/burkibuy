-- E-mails aux clients (17/12/2026, D96 ; maquettes EC validées : « Email de compte : ok · Bouton : OK »).
-- Chaque notification client (private.notify) peut partir aussi par e-mail, avec un modèle modifiable dans la console
-- (mêmes règles que ME2 : objet, texte mis en forme, balises, texte d'origine, pied de page, essai).
-- - Interrupteur général coupé au déploiement ; chaque e-mail activable ; « Annonces » coupées par défaut (quota).
-- - Côté client : e-mails de commande activés par défaut, Promotions coupées (le client les active) ; lien signé
--   « Ne plus recevoir ces e-mails » dans les e-mails Promotions (page publique de la console, sans connexion).
-- - Adresse : celle du compte (confirmée) ; sinon l'adresse facultative donnée par l'invité ou saisie par l'équipe (C1).
-- - Rendu au moment de l'envoi (données à jour) ; reçu PDF joint à « Paiement reçu » (réglable).
-- - Offre Brevo gratuite : 300 e-mails par jour partagés avec l'équipe et les e-mails de compte ; ordre d'envoi :
--   commandes, équipe, promotions (reportées au lendemain si le quota est atteint). Limite réglable.

-- -----------------------------------------------------------------------------
-- 1. Réglages, adresse facultative, préférences
-- -----------------------------------------------------------------------------
insert into public.app_settings (key, value, is_public) values
  ('client_email.enabled', 'false', false),
  ('client_email.events', '{"promo.announcement": false}', false),
  ('client_email.reply_to', 'null', false),
  ('client_email.attach_receipt', 'true', false),
  ('client_email.footer', to_jsonb('{{boutique.nom}} · WhatsApp {{boutique.whatsapp}} · {{boutique.ville}}'::text), false),
  ('client_email.account_smtp', 'false', false),
  ('email.daily_limit', '300', false)
on conflict (key) do nothing;

alter table public.profiles
  add column contact_email text check (contact_email is null or (char_length(contact_email) <= 254
                                        and contact_email ~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$'));
comment on column public.profiles.contact_email is
  'Adresse facultative d''un client sans compte (invité ou fiche boutique, D96) ; un compte utilise son adresse de connexion.';

alter table public.notification_preferences
  add column email_orders boolean not null default true,
  add column email_promotions boolean not null default false;

-- Jeton du lien « Ne plus recevoir ces e-mails » (un par client, aléatoire, 64 caractères).
create table private.email_tokens (
  user_id uuid primary key references auth.users (id) on delete cascade,
  token   text not null unique default replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '')
);
revoke all on private.email_tokens from public, anon, authenticated;

-- Adresse d'envoi d'un client : compte confirmé, sinon adresse facultative.
create or replace function private.client_email_address(p_user uuid, out email text, out source text)
language sql
stable
security definer
set search_path = ''
as $$
  select case when not coalesce(u.is_anonymous, false) and u.email is not null and u.email_confirmed_at is not null
              then u.email::text else p.contact_email end,
         case when not coalesce(u.is_anonymous, false) and u.email is not null and u.email_confirmed_at is not null
              then 'compte' when p.contact_email is not null then 'fiche' end
  from public.profiles p left join auth.users u on u.id = p.id
  where p.id = p_user;
$$;
revoke all on function private.client_email_address(uuid) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 2. Catalogue des e-mails, balises, modèles d'origine
-- -----------------------------------------------------------------------------
create or replace function private.client_email_catalog()
returns table (code text, label text, grp text)
language sql
immutable
set search_path = ''
as $$
  values
    ('order.received', 'Commande reçue', 'orders'),
    ('order.approved', 'Commande confirmée', 'orders'),
    ('order.updated', 'Commande modifiée par la boutique', 'orders'),
    ('order.on_the_way', 'Prête au retrait · En livraison', 'orders'),
    ('order.done', 'Livrée · Retirée', 'orders'),
    ('order.delivery_failed', 'Livraison à reprogrammer', 'orders'),
    ('order.cancelled', 'Commande annulée', 'orders'),
    ('payment.received', 'Paiement reçu', 'orders'),
    ('payment.proof_rejected', 'Capture de paiement refusée', 'orders'),
    ('order.answer', 'Réponse de la boutique (retour, modification)', 'orders'),
    ('loyalty.earned', 'Points gagnés', 'promotions'),
    ('loyalty.expiring', 'Points qui vont expirer', 'promotions'),
    ('alert.back_in_stock', 'De retour en stock', 'promotions'),
    ('alert.price_drop', 'Baisse de prix', 'promotions'),
    ('promo.announcement', 'Annonces de la boutique', 'promotions');
$$;
revoke all on function private.client_email_catalog() from public, anon;

-- Notification → e-mail (null : notification seulement).
create or replace function private.client_email_event(p_code text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_code
    when 'order.received' then 'order.received'
    when 'order.approved' then 'order.approved'
    when 'order.updated' then 'order.updated'
    when 'order.ready_for_pickup' then 'order.on_the_way'
    when 'order.out_for_delivery' then 'order.on_the_way'
    when 'order.delivered' then 'order.done'
    when 'order.collected' then 'order.done'
    when 'order.delivery_failed' then 'order.delivery_failed'
    when 'order.cancelled' then 'order.cancelled'
    when 'order.payment_received' then 'payment.received'
    when 'payment.proof_rejected' then 'payment.proof_rejected'
    when 'return.decided' then 'order.answer'
    when 'order.change_accepted' then 'order.answer'
    when 'order.change_rejected' then 'order.answer'
    when 'loyalty.earned' then 'loyalty.earned'
    when 'loyalty.expiring' then 'loyalty.expiring'
    when 'alert.back_in_stock' then 'alert.back_in_stock'
    when 'alert.price_drop' then 'alert.price_drop'
    when 'promo.announcement' then 'promo.announcement'
  end;
$$;
revoke all on function private.client_email_event(text) from public, anon;

create or replace function private.client_email_tags()
returns table (tag text, family text, label text)
language sql
immutable
set search_path = ''
as $$
  values
    ('client.prenom', 'client', 'Prénom'), ('client.nom', 'client', 'Nom'), ('client.nom_complet', 'client', 'Nom complet'),
    ('client.whatsapp', 'client', 'WhatsApp'),
    ('commande.numero', 'commande', 'Numéro'), ('commande.date', 'commande', 'Date'), ('commande.etape', 'commande', 'Étape'),
    ('commande.mode', 'commande', 'Livraison ou retrait'), ('commande.adresse', 'commande', 'Adresse'),
    ('commande.articles', 'commande', 'Tableau des articles'), ('commande.nb_articles', 'commande', 'Nombre d''articles'),
    ('commande.sous_total', 'commande', 'Sous-total articles'), ('commande.livraison', 'commande', 'Frais de livraison'),
    ('commande.remise', 'commande', 'Remise'), ('commande.code_promo', 'commande', 'Code promo'),
    ('commande.points_utilises', 'commande', 'Points utilisés'), ('commande.total', 'commande', 'Total'),
    ('commande.paye', 'commande', 'Déjà payé'), ('commande.reste_a_payer', 'commande', 'Reste à payer'),
    ('paiement.montant', 'paiement', 'Montant'), ('paiement.moyen', 'paiement', 'Moyen'),
    ('paiement.recu', 'paiement', 'Numéro de reçu'), ('paiement.reference', 'paiement', 'Référence'),
    ('fidelite.points', 'fidelite', 'Points (gagnés ou qui expirent)'), ('fidelite.solde', 'fidelite', 'Solde'),
    ('fidelite.valeur', 'fidelite', 'Valeur du solde'), ('fidelite.date', 'fidelite', 'Date d''expiration'),
    ('fidelite.points_a_gagner', 'fidelite', 'Points à gagner'),
    ('article.nom', 'article', 'Article'), ('article.prix', 'article', 'Prix'), ('article.ancien_prix', 'article', 'Ancien prix'),
    ('annonce.titre', 'annonce', 'Titre'), ('annonce.message', 'annonce', 'Message'),
    ('reponse.sujet', 'reponse', 'Demande'), ('reponse.decision', 'reponse', 'Décision'),
    ('reponse.motif', 'reponse', 'Motif ou message de la boutique'),
    ('boutique.nom', 'boutique', 'Nom'), ('boutique.telephone', 'boutique', 'Téléphone'),
    ('boutique.whatsapp', 'boutique', 'WhatsApp'), ('boutique.adresse', 'boutique', 'Adresse'),
    ('boutique.ville', 'boutique', 'Ville'), ('boutique.lien_application', 'boutique', 'Lien de l''application');
$$;
revoke all on function private.client_email_tags() from public, anon;

create or replace function private.client_email_families(p_event text)
returns text[]
language sql
immutable
set search_path = ''
as $$
  select case p_event
    when 'order.received' then '{client,commande,fidelite,boutique}'
    when 'order.done' then '{client,commande,fidelite,reponse,boutique}'
    when 'payment.received' then '{client,commande,paiement,boutique}'
    when 'loyalty.earned' then '{client,commande,fidelite,boutique}'
    when 'loyalty.expiring' then '{client,fidelite,boutique}'
    when 'alert.back_in_stock' then '{client,article,boutique}'
    when 'alert.price_drop' then '{client,article,boutique}'
    when 'promo.announcement' then '{client,annonce,article,boutique}'
    else '{client,commande,reponse,boutique}' end::text[];
$$;
revoke all on function private.client_email_families(text) from public, anon;

create or replace function private.client_email_default(p_event text, out subject text, out body text)
language sql
immutable
set search_path = ''
as $$
  select s, b from (values
    ('order.received', 'Votre commande {{commande.numero}} est bien reçue',
     E'Bonjour {{client.prenom}},\nMerci pour votre commande ! La boutique va la confirmer très vite.\n\n{{commande.articles}}\n\n**{{commande.mode}} :** {{commande.adresse}}\n**Total :** {{commande.total}}\n\nCette commande vous rapportera **{{fidelite.points_a_gagner}} points** une fois livrée et payée.'),
    ('order.approved', 'Votre commande {{commande.numero}} est confirmée',
     E'Bonjour {{client.prenom}},\nBonne nouvelle : la boutique a confirmé votre commande **{{commande.numero}}**.\n\n{{commande.articles}}\n\n**{{commande.mode}} :** {{commande.adresse}}\n**Total :** {{commande.total}} · reste à payer {{commande.reste_a_payer}}'),
    ('order.updated', 'Votre commande {{commande.numero}} a été modifiée',
     E'Bonjour {{client.prenom}},\nLa boutique a modifié votre commande **{{commande.numero}}**.\n\n{{commande.articles}}\n\n**Nouveau total :** {{commande.total}} · reste à payer {{commande.reste_a_payer}}'),
    ('order.on_the_way', 'Votre commande {{commande.numero}} : {{commande.etape}}',
     E'Bonjour {{client.prenom}},\nVotre commande **{{commande.numero}}** est à l''étape « {{commande.etape}} ».\n\n**{{commande.mode}} :** {{commande.adresse}}\n**Reste à payer :** {{commande.reste_a_payer}}'),
    ('order.done', 'Votre commande {{commande.numero}} : {{commande.etape}}',
     E'Bonjour {{client.prenom}},\nMerci pour votre confiance ! Votre commande **{{commande.numero}}** est terminée ({{commande.etape}}).\n\nVotre avis aide les autres clients : donnez-le dans l''application, depuis Mes commandes.'),
    ('order.delivery_failed', 'Livraison de votre commande {{commande.numero}} à reprogrammer',
     E'Bonjour {{client.prenom}},\nLa livraison de votre commande **{{commande.numero}}** n''a pas pu se faire. La boutique vous contacte sur WhatsApp pour convenir d''un nouveau moment.'),
    ('order.cancelled', 'Votre commande {{commande.numero}} est annulée',
     E'Bonjour {{client.prenom}},\nVotre commande **{{commande.numero}}** a été annulée.\n**Motif :** {{reponse.motif}}\n\nPour toute question, écrivez-nous sur WhatsApp au {{boutique.whatsapp}}.'),
    ('payment.received', 'Paiement reçu : {{paiement.montant}}',
     E'Bonjour {{client.prenom}},\nNous avons bien reçu **{{paiement.montant}}** par {{paiement.moyen}} pour la commande **{{commande.numero}}**.\n\n**Reçu :** {{paiement.recu}}\n**Reste à payer :** {{commande.reste_a_payer}}\n\nMerci !'),
    ('payment.proof_rejected', 'Capture de paiement refusée · {{commande.numero}}',
     E'Bonjour {{client.prenom}},\nLa capture envoyée pour la commande **{{commande.numero}}** n''a pas pu être validée.\n**Motif :** {{reponse.motif}}\n\nVous pouvez envoyer une nouvelle capture depuis l''application, ou payer à la réception.'),
    ('order.answer', 'Votre {{reponse.sujet}} : {{reponse.decision}}',
     E'Bonjour {{client.prenom}},\nVotre {{reponse.sujet}} sur la commande **{{commande.numero}}** est **{{reponse.decision}}**.\n\nMessage de la boutique : {{reponse.motif}}'),
    ('loyalty.earned', 'Vous avez gagné {{fidelite.points}} points',
     E'Bonjour {{client.prenom}},\nMerci pour votre commande **{{commande.numero}}** : **+{{fidelite.points}} points**.\nVotre solde : **{{fidelite.solde}} points** ({{fidelite.valeur}} de réduction).'),
    ('loyalty.expiring', 'Vos points vont expirer',
     E'Bonjour {{client.prenom}},\n**{{fidelite.points}} points** expirent le {{fidelite.date}}. Utilisez-les à votre prochaine commande, dans l''application.'),
    ('alert.back_in_stock', 'De retour en stock : {{article.nom}}',
     E'Bonjour {{client.prenom}},\n« {{article.nom}} » est de nouveau disponible. Les quantités peuvent être limitées.'),
    ('alert.price_drop', 'Baisse de prix : {{article.nom}}',
     E'Bonjour {{client.prenom}},\n« {{article.nom}} » passe à **{{article.prix}}** (au lieu de {{article.ancien_prix}}).'),
    ('promo.announcement', '{{annonce.titre}}', E'Bonjour {{client.prenom}},\n{{annonce.message}}')
  ) v(e, s, b) where e = p_event;
$$;
revoke all on function private.client_email_default(text) from public, anon;

create table public.client_email_templates (
  event        text primary key,
  subject      text not null check (char_length(subject) between 1 and 150),
  body         text not null check (char_length(body) between 1 and 5000),
  show_button  boolean not null default true,
  updated_by   uuid references auth.users (id) on delete set null,
  updated_at   timestamptz not null default now()
);
comment on table public.client_email_templates is 'Modèles d''e-mails aux clients modifiés dans la console (D96) ; absent = modèle d''origine.';
alter table public.client_email_templates enable row level security;
create policy "modèles d'e-mails clients : lecture paramètres" on public.client_email_templates for select to authenticated
  using (private.has_permission('settings.manage'));
create trigger client_email_templates_audit after insert or update or delete on public.client_email_templates
  for each row execute function private.audit_row();

-- -----------------------------------------------------------------------------
-- 3. File d'envoi (rendu à l'envoi) et mise en file depuis les notifications
-- -----------------------------------------------------------------------------
create table private.client_email_outbox (
  id          bigint generated always as identity primary key,
  user_id     uuid references auth.users (id) on delete cascade,
  code        text,
  event       text not null,
  category    text not null check (category in ('orders', 'promotions')),
  order_id    uuid references public.orders (id) on delete set null,
  vars        jsonb not null default '{}',
  note        text,
  ctx         jsonb,              -- e-mail d'essai : contexte d'exemple déjà construit
  test_to     jsonb,              -- e-mail d'essai : adresses de l'équipe
  recipient   text,
  subject     text,
  status      text not null default 'pending' check (status in ('pending', 'sent', 'failed', 'skipped')),
  reason      text,
  attempts    integer not null default 0,
  created_at  timestamptz not null default now(),
  sent_at     timestamptz
);
create index client_email_outbox_pending_idx on private.client_email_outbox (category, created_at) where status = 'pending';
create index client_email_outbox_user_idx on private.client_email_outbox (user_id, created_at desc);
revoke all on private.client_email_outbox from public, anon, authenticated;
create trigger client_email_outbox_wake after insert on private.client_email_outbox
  for each statement execute function private.wake_admin_mailer();

create or replace function private.client_email_enqueue(p_user uuid, p_code text, p_vars jsonb, p_data jsonb, p_note text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_event text := private.client_email_event(p_code);
  v_events jsonb := coalesce((select value from public.app_settings where key = 'client_email.events'), '{}');
  v_order uuid;
  v_vars jsonb := coalesce(p_vars, '{}');
begin
  if v_event is null or p_user is null
     or coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'client_email.enabled'), false) = false
     or coalesce((v_events ->> v_event)::boolean, true) = false then
    return;
  end if;
  v_order := case when coalesce(p_data ->> 'order_id', '') ~ '^[0-9a-f-]{36}$' then (p_data ->> 'order_id')::uuid
                  else (select o.id from public.orders o where o.number = v_vars ->> 'numero' and o.owner_id = p_user) end;
  -- Étape au moment de la notification (l'e-mail part un peu plus tard).
  if v_order is not null then
    v_vars := v_vars || jsonb_build_object('_etape', (select private.order_status_label(o.status) from public.orders o where o.id = v_order));
  end if;
  insert into private.client_email_outbox (user_id, code, event, category, order_id, vars, note)
  values (p_user, p_code, v_event, (select grp from private.client_email_catalog() where code = v_event), v_order, v_vars,
          nullif(btrim(coalesce(p_note, '')), ''));
end;
$$;
revoke all on function private.client_email_enqueue(uuid, text, jsonb, jsonb, text) from public, anon, authenticated;

-- Notification (version du 16/12/2026, lot v5) + copie par e-mail.
create or replace function private.notify(p_user uuid, p_code text, p_vars jsonb, p_data jsonb, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tpl public.notification_templates;
  v_id uuid;
  v_channels jsonb;
  v_prefs public.notification_preferences;
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_push text;
begin
  select * into v_tpl from public.notification_templates where code = p_code and active;
  if not found or p_user is null then
    return;
  end if;
  select * into v_prefs from public.notification_preferences where user_id = p_user;
  if found and ((v_tpl.category::text = 'promotions' and not v_prefs.promotions)
                or (v_tpl.category::text = 'account' and not v_prefs.account)) then
    return;
  end if;
  v_push := case when v_note is null then private.render_template(v_tpl.push_body_tpl, p_vars)
                 else left(coalesce(p_vars ->> 'numero', '') || ' : ' || v_note, 200) end;
  insert into public.notifications (user_id, template_code, category, title, body, push_body, data)
  values (p_user, p_code, v_tpl.category, private.render_template(v_tpl.title_tpl, p_vars),
          private.render_template(v_tpl.body_tpl, p_vars) || coalesce(E'\n« ' || v_note || ' »', ''), v_push,
          coalesce(p_data, '{}'))
  returning id into v_id;
  select value into v_channels from public.app_settings where key = 'notifications.channels';
  insert into public.notification_outbox (notification_id, channel)
  select v_id, c::public.notification_channel
  from jsonb_each(coalesce(v_channels, '{}')) as e(c, enabled)
  where enabled = 'true'::jsonb and c in ('push', 'whatsapp', 'sms', 'email')
    and (c <> 'push' or coalesce(v_prefs.push, true))
    and (c <> 'push' or v_tpl.category::text <> 'orders' or coalesce(v_prefs.orders, true))
    and (c <> 'whatsapp' or coalesce(v_prefs.whatsapp, false));
  perform private.client_email_enqueue(p_user, p_code, p_vars, p_data, v_note);
end;
$$;
revoke all on function private.notify(uuid, text, jsonb, jsonb, text) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 4. Contexte et rendu au moment de l'envoi
-- -----------------------------------------------------------------------------
create or replace function private.client_email_ctx(r private.client_email_outbox)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v jsonb := '{}';
  v_cfg jsonb := coalesce((select value from public.app_settings where key = 'loyalty.config'), '{}');
  v_pv integer := coalesce((v_cfg ->> 'point_value')::integer, 10);
  v_balance integer;
  p public.payments;
  o public.orders;
  v_money text;
begin
  if r.ctx is not null then
    return r.ctx;
  end if;
  if r.order_id is not null then
    select * into o from public.orders where id = r.order_id;
    v := private.ctx_order(r.order_id);
    v := jsonb_set(v, '{commande}', (v -> 'commande') - 'lien' - 'canal' - 'note'
                   || jsonb_build_object('points_utilises', case when coalesce(o.loyalty_points_used, 0) > 0
                                                                 then o.loyalty_points_used::text end)
                   || jsonb_strip_nulls(jsonb_build_object('etape', r.vars ->> '_etape'))
                   || case when o.fulfillment = 'pickup' then jsonb_build_object(
                        'mode', 'Retrait',
                        'adresse', coalesce(nullif(concat_ws(', ', private.ctx_shop() ->> 'adresse', private.ctx_shop() ->> 'ville'), ''),
                                            'à la boutique')) else '{}'::jsonb end);
  end if;
  v := v || jsonb_build_object('client', coalesce(private.ctx_client(r.user_id), '{}') - 'email' - 'type' - 'depense_totale'
                                         - 'nb_commandes' - 'ville'
                                         || jsonb_strip_nulls(jsonb_build_object('whatsapp', v -> 'client' ->> 'whatsapp')),
                               'boutique', private.ctx_shop());
  -- Prénom absent : le nom, sinon rien (« Bonjour, »).
  v := jsonb_set(v, '{client,prenom}', to_jsonb(coalesce(nullif(v -> 'client' ->> 'prenom', ''), v -> 'client' ->> 'nom', '')));
  if r.vars ? 'recu' then
    select * into p from public.payments where receipt_number = r.vars ->> 'recu';
    if found then
      v := v || jsonb_build_object('paiement', private.ctx_payment(p) - 'motif_annulation');
    end if;
  end if;
  v_balance := case when r.user_id is not null then private.loyalty_balance(r.user_id) end;
  v := v || jsonb_build_object('fidelite', jsonb_build_object(
    'points', r.vars ->> 'points',
    'solde', coalesce(r.vars ->> 'solde', v_balance::text),
    'valeur', case when v_cfg ->> 'mode' = 'value' then private.fcfa_text(coalesce((r.vars ->> 'solde')::integer, v_balance, 0) * v_pv) end,
    'date', r.vars ->> 'date',
    'points_a_gagner', case when r.order_id is not null then private.loyalty_estimate(r.order_id)::text end));
  v_money := r.vars ->> 'prix';
  v := v || jsonb_build_object(
    'article', jsonb_build_object(
      'nom', r.vars ->> 'article',
      'prix', case when v_money ~ '^[0-9]+$' then private.fcfa_text(v_money::integer) when v_money is not null then v_money || ' FCFA' end,
      'ancien_prix', case when r.vars ->> 'ancien_prix' ~ '^[0-9]+$' then private.fcfa_text((r.vars ->> 'ancien_prix')::integer)
                          when r.vars ->> 'ancien_prix' is not null then (r.vars ->> 'ancien_prix') || ' FCFA' end),
    'annonce', jsonb_build_object('titre', r.vars ->> 'titre', 'message', r.vars ->> 'message'),
    'reponse', jsonb_build_object(
      'sujet', case when r.code = 'return.decided' then 'demande de retour' else 'demande de modification' end,
      'decision', coalesce(r.vars ->> 'decision', case r.code when 'order.change_accepted' then 'acceptée'
                                                              when 'order.change_rejected' then 'refusée' end),
      'motif', coalesce(r.note, nullif(r.vars ->> 'motif', ''), nullif(r.vars ->> 'note', ''))));
  return v;
end;
$$;
revoke all on function private.client_email_ctx(private.client_email_outbox) from public, anon, authenticated;

-- Rendu d'un modèle (objet, texte, pied de page) avec un contexte. Programme de fidélité en pause : les lignes qui
-- parlent de points ({{fidelite.…}}) sont retirées. « Bonjour , » devient « Bonjour, ».
create or replace function private.client_email_render(p_event text, p_ctx jsonb, p_subject text default null,
                                                       p_body text default null, p_footer text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  t record;
  v_body text;
  v_loyalty boolean := coalesce((select (value ->> 'enabled')::boolean from public.app_settings where key = 'loyalty.config'), false);
begin
  select coalesce(p_subject, c.subject, d.subject) as subject, coalesce(p_body, c.body, d.body) as body,
         coalesce(c.show_button, true) as show_button
  into t
  from private.client_email_default(p_event) d
  left join public.client_email_templates c on c.event = p_event;
  v_body := t.body;
  if not v_loyalty then
    v_body := regexp_replace(v_body, '^[^\n]*\{\{\s*fidelite\.[^\n]*(\n|$)', '', 'gn');
  end if;
  v_body := regexp_replace(private.render_tags(v_body, p_ctx, true), 'Bonjour \uE000—?\uE001,', 'Bonjour,', 'g');
  v_body := replace(v_body, U&'Bonjour \E000\E001,', 'Bonjour,');
  return jsonb_build_object(
    'subject', left(private.render_tags(t.subject, p_ctx), 200),
    'body', left(v_body, 8000),
    -- Pied de page : une information absente disparaît avec son séparateur.
    'footer', btrim(regexp_replace(regexp_replace(
                private.render_tags(coalesce(p_footer, (select value #>> '{}' from public.app_settings where key = 'client_email.footer'), ''), p_ctx),
                '( · )?[^·\n]*—[^·\n]*', '', 'g'), '^\s*·\s*', '', 'g'), ' ·'),
    'show_button', t.show_button);
end;
$$;
revoke all on function private.client_email_render(text, jsonb, text, text, text) from public, anon, authenticated;

-- Reçu d'un paiement, comme le client le voit (get_receipt avec l'identité du propriétaire de la commande).
create or replace function private.client_email_receipt(p_receipt text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pay uuid;
  v_owner uuid;
  v_claims text := current_setting('request.jwt.claims', true);
  v jsonb;
begin
  select p.id, o.owner_id into v_pay, v_owner
  from public.payments p join public.orders o on o.id = p.order_id where p.receipt_number = p_receipt;
  if v_pay is null or v_owner is null then
    return null;
  end if;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v := public.get_receipt(v_pay);
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  return v;
exception when others then
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  return null;
end;
$$;
revoke all on function private.client_email_receipt(text) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 5. Expéditeur (fonction admin-mailer, rôle service) : quota, prise en charge, résultats
-- -----------------------------------------------------------------------------
-- E-mails de compte (confirmation, mot de passe, changement d'adresse) envoyés aujourd'hui par Brevo : comptés d'après
-- les dates d'envoi de Supabase Auth (seulement si l'envoi par Brevo est réglé).
create or replace function private.account_emails_today(p_since timestamptz)
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  n integer := 0;
begin
  if not coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'client_email.account_smtp'), false) then
    return 0;
  end if;
  execute 'select count(*) filter (where confirmation_sent_at >= $1) + count(*) filter (where recovery_sent_at >= $1)
                  + count(*) filter (where email_change_sent_at >= $1) from auth.users'
    into n using p_since;
  return coalesce(n, 0);
exception when undefined_column then
  return 0;
end;
$$;
revoke all on function private.account_emails_today(timestamptz) from public, anon, authenticated;

create or replace function private.mail_usage_today()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with d as (select date_trunc('day', now() at time zone 'Africa/Ouagadougou') at time zone 'Africa/Ouagadougou' as since)
  select jsonb_build_object(
    'limit', coalesce((select (value #>> '{}')::integer from public.app_settings where key = 'email.daily_limit'), 300),
    'team', (select count(*) from private.admin_email_outbox, d where status = 'sent' and sent_at >= d.since),
    'orders', (select count(*) from private.client_email_outbox, d where status = 'sent' and category = 'orders' and sent_at >= d.since),
    'promotions', (select count(*) from private.client_email_outbox, d where status = 'sent' and category = 'promotions' and sent_at >= d.since),
    'account', (select private.account_emails_today(d.since) from d));
$$;
revoke all on function private.mail_usage_today() from public, anon, authenticated;

create or replace function public.mail_quota()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select u || jsonb_build_object('left', greatest(0, (u ->> 'limit')::integer - (u ->> 'team')::integer - (u ->> 'orders')::integer
                                                    - (u ->> 'promotions')::integer - (u ->> 'account')::integer),
                                 'sender', (select nullif(value #>> '{}', '') from public.app_settings where key = 'admin_email.sender'))
  from private.mail_usage_today() u;
$$;
revoke all on function public.mail_quota() from public, anon, authenticated;
grant execute on function public.mail_quota() to service_role;

create or replace function public.client_email_claim(p_category text, p_limit integer default 50)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  r private.client_email_outbox;
  v_items jsonb := '[]';
  a record;
  v_prefs public.notification_preferences;
  v_ctx jsonb;
  v_mail jsonb;
  v_to jsonb;
  v_app text := (select nullif(value #>> '{}', '') from public.app_settings where key = 'share.app_url');
  v_console text := (select rtrim(value #>> '{}', '/') from public.app_settings where key = 'admin_email.console_url');
  v_attach boolean := coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'client_email.attach_receipt'), true);
  v_token text;
begin
  for r in select * from private.client_email_outbox
           where status = 'pending' and category = p_category and attempts < 5
           order by created_at, id limit greatest(1, least(p_limit, 200)) for update skip locked loop
    if r.test_to is not null then
      v_to := r.test_to;
    else
      select * into a from private.client_email_address(r.user_id);
      if a.email is null then
        update private.client_email_outbox set status = 'skipped', reason = 'Pas d''adresse e-mail' where id = r.id;
        continue;
      end if;
      select * into v_prefs from public.notification_preferences where user_id = r.user_id;
      if (r.category = 'orders' and not coalesce(v_prefs.email_orders, true))
         or (r.category = 'promotions' and not coalesce(v_prefs.email_promotions, false)) then
        update private.client_email_outbox
           set status = 'skipped', recipient = a.email,
               reason = case r.category when 'orders' then 'E-mails de commande coupés par le client'
                                        else 'Promotions coupées par le client' end
         where id = r.id;
        continue;
      end if;
      v_to := jsonb_build_array(a.email);
    end if;
    v_ctx := private.client_email_ctx(r);
    v_mail := private.client_email_render(r.event, v_ctx);
    if r.category = 'promotions' and r.user_id is not null and v_console is not null then
      insert into private.email_tokens (user_id) values (r.user_id) on conflict (user_id) do nothing;
      select token into v_token from private.email_tokens where user_id = r.user_id;
    else
      v_token := null;
    end if;
    update private.client_email_outbox set attempts = attempts + 1, recipient = v_to ->> 0, subject = v_mail ->> 'subject'
     where id = r.id;
    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'id', r.id, 'event', r.event, 'to', v_to,
      'subject', v_mail ->> 'subject', 'body', v_mail ->> 'body', 'footer', v_mail ->> 'footer',
      'articles', v_ctx -> 'articles',
      'link', case when (v_mail ->> 'show_button')::boolean then v_app end,
      'notice', case when r.test_to is not null then 'E-mail d''essai envoyé à l''équipe.'
                     when r.category = 'orders' then 'Vous recevez cet e-mail parce que vous avez passé une commande.'
                     else 'Vous recevez cet e-mail parce que vous avez accepté les e-mails Promotions.' end,
      'unsubscribe', case when v_token is not null then v_console || '/desabonnement?t=' || v_token end,
      'receipt', case when r.event = 'payment.received' and v_attach and r.vars ? 'recu'
                      then private.client_email_receipt(r.vars ->> 'recu') end));
  end loop;
  return jsonb_build_object(
    'sender', (select value #>> '{}' from public.app_settings where key = 'admin_email.sender'),
    'reply_to', (select nullif(value #>> '{}', '') from public.app_settings where key = 'client_email.reply_to'),
    'logo', case when v_console is not null then v_console || '/email/logo.png' end,
    'receipt_logo', case when v_console is not null then v_console || '/email/logo-recu.png' end,
    'shop', private.ctx_shop() ->> 'nom',
    'items', v_items);
end;
$$;
revoke all on function public.client_email_claim(text, integer) from public, anon, authenticated;
grant execute on function public.client_email_claim(text, integer) to service_role;

create or replace function public.client_email_done(p_results jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
begin
  for r in select * from jsonb_to_recordset(p_results) as x(id bigint, status text, error text) loop
    update private.client_email_outbox
       set status = case when r.status in ('sent', 'skipped') then r.status when attempts >= 5 then 'failed' else 'pending' end,
           reason = left(r.error, 500),
           sent_at = case when r.status = 'sent' then now() end
     where id = r.id;
  end loop;
end;
$$;
revoke all on function public.client_email_done(jsonb) from public, anon, authenticated;
grant execute on function public.client_email_done(jsonb) to service_role;

-- Tâche quotidienne : historique gardé 12 mois.
create or replace function public.mail_daily()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_client integer;
  v_team integer;
begin
  delete from private.client_email_outbox where created_at < now() - interval '12 months';
  get diagnostics v_client = row_count;
  delete from private.admin_email_outbox where created_at < now() - interval '12 months';
  get diagnostics v_team = row_count;
  return jsonb_build_object('purged', v_client + v_team,
                            'pending', (select count(*) from private.client_email_outbox where status = 'pending'));
end;
$$;
revoke all on function public.mail_daily() from public, anon, authenticated;
grant execute on function public.mail_daily() to service_role;

-- -----------------------------------------------------------------------------
-- 6. Console : réglages, modèles, aperçu, essai
-- -----------------------------------------------------------------------------
create or replace function public.client_email_settings()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_events jsonb := coalesce((select value from public.app_settings where key = 'client_email.events'), '{}');
  v_usage jsonb := private.mail_usage_today();
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'enabled', coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'client_email.enabled'), false),
    'sender', (select value #>> '{}' from public.app_settings where key = 'admin_email.sender'),
    'reply_to', (select nullif(value #>> '{}', '') from public.app_settings where key = 'client_email.reply_to'),
    'attach_receipt', coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'client_email.attach_receipt'), true),
    'daily_limit', (v_usage ->> 'limit')::integer,
    'usage', v_usage,
    'account_smtp', coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'client_email.account_smtp'), false),
    'configured', (select value #>> '{}' from public.app_settings where key = 'admin_email.sender_url') is not null,
    'events', (select jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label, 'group', c.grp,
                                                   'enabled', coalesce((v_events ->> c.code)::boolean, true)) order by n)
               from private.client_email_catalog() with ordinality c(code, label, grp, n)),
    'pending', (select count(*) from private.client_email_outbox where status = 'pending'),
    'failed_7d', (select count(*) from private.client_email_outbox where status = 'failed' and created_at > now() - interval '7 days'),
    'last_error', (select reason from private.client_email_outbox where status in ('failed', 'pending') and reason is not null
                   order by id desc limit 1));
end;
$$;
revoke all on function public.client_email_settings() from public, anon;
grant execute on function public.client_email_settings() to authenticated;

create or replace function public.client_email_save(p_config jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reply text := nullif(lower(btrim(coalesce(p_config ->> 'reply_to', ''))), '');
  v_events jsonb := coalesce(p_config -> 'events', '{}');
  v_limit integer := coalesce((p_config ->> 'daily_limit')::integer, 300);
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_reply is not null and v_reply !~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$' then
    raise exception 'Adresse « Répondre à » invalide.' using errcode = '22023';
  end if;
  if v_limit not between 1 and 100000 then
    raise exception 'E-mails par jour : entre 1 et 100 000.' using errcode = '22023';
  end if;
  if jsonb_typeof(v_events) <> 'object'
     or exists (select 1 from jsonb_each(v_events) e where e.key not in (select code from private.client_email_catalog())
                                                       or jsonb_typeof(e.value) <> 'boolean') then
    raise exception 'E-mails inconnus.' using errcode = '22023';
  end if;
  if jsonb_typeof(coalesce(p_config -> 'enabled', 'false')) <> 'boolean'
     or jsonb_typeof(coalesce(p_config -> 'attach_receipt', 'true')) <> 'boolean' then
    raise exception 'Réglages invalides.' using errcode = '22023';
  end if;
  update public.app_settings set value = coalesce(p_config -> 'enabled', 'false') where key = 'client_email.enabled';
  update public.app_settings set value = coalesce(to_jsonb(v_reply), 'null'::jsonb) where key = 'client_email.reply_to';
  update public.app_settings set value = coalesce(p_config -> 'attach_receipt', 'true') where key = 'client_email.attach_receipt';
  update public.app_settings set value = to_jsonb(v_limit) where key = 'email.daily_limit';
  update public.app_settings set value = v_events where key = 'client_email.events';
end;
$$;
revoke all on function public.client_email_save(jsonb) from public, anon;
grant execute on function public.client_email_save(jsonb) to authenticated;

-- Un e-mail activé ou coupé depuis son modèle (interrupteur « E-mail envoyé aux clients »).
create or replace function public.client_email_set_event(p_event text, p_enabled boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if not exists (select 1 from private.client_email_catalog() where code = p_event) or p_enabled is null then
    raise exception 'E-mail inconnu.' using errcode = '22023';
  end if;
  update public.app_settings set value = coalesce(value, '{}') || jsonb_build_object(p_event, p_enabled)
   where key = 'client_email.events';
end;
$$;
revoke all on function public.client_email_set_event(text, boolean) from public, anon;
grant execute on function public.client_email_set_event(text, boolean) to authenticated;

-- Contexte d'exemple : la dernière vraie commande (client, paiement) ; sinon fictif.
create or replace function private.client_email_sample(p_event text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v jsonb := private.ctx_sample(p_event);
  v_cfg jsonb := coalesce((select value from public.app_settings where key = 'loyalty.config'), '{}');
begin
  v := jsonb_set(v, '{commande}', (v -> 'commande') - 'lien' - 'canal' - 'note');
  v := jsonb_set(v, '{client}', jsonb_build_object(
         'prenom', coalesce(nullif(v -> 'client' ->> 'prenom', ''), v -> 'client' ->> 'nom', 'Awa'),
         'nom', coalesce(v -> 'client' ->> 'nom', 'Ouédraogo'), 'nom_complet', coalesce(v -> 'client' ->> 'nom_complet', 'Ouédraogo Awa'),
         'whatsapp', v -> 'client' ->> 'whatsapp'));
  v := jsonb_set(v, '{paiement}', (v -> 'paiement') - 'motif_annulation');
  return v || jsonb_build_object(
    'fidelite', jsonb_build_object('points', '32', 'solde', '320',
                                   'valeur', case when v_cfg ->> 'mode' = 'value'
                                                  then private.fcfa_text(320 * coalesce((v_cfg ->> 'point_value')::integer, 10)) end,
                                   'date', to_char((now() + interval '30 days') at time zone 'Africa/Ouagadougou', 'DD/MM/YYYY'),
                                   'points_a_gagner', '19'),
    'article', jsonb_build_object('nom', 'T-shirt Ouaga Vibes', 'prix', private.fcfa_text(5500), 'ancien_prix', private.fcfa_text(6000)),
    'annonce', jsonb_build_object('titre', 'Nouvelle collection Tabaski', 'message', 'Découvrez nos nouveaux modèles dans l''application.'),
    'reponse', jsonb_build_object('sujet', 'demande de retour', 'decision', 'acceptée', 'motif', 'Déposez l''article à la boutique.'));
end;
$$;
revoke all on function private.client_email_sample(text) from public, anon, authenticated;

create or replace function private.client_bad_tag(p_event text, p_text text)
returns text
language sql
stable
set search_path = ''
as $$
  select m[1] from regexp_matches(coalesce(p_text, ''), '\{\{\s*([^}]*?)\s*\}\}', 'g') m
  where m[1] not in (select t.tag from private.client_email_tags() t where t.family = any(private.client_email_families(p_event)))
  limit 1;
$$;
revoke all on function private.client_bad_tag(text, text) from public, anon;

create or replace function public.client_email_templates_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_events jsonb := coalesce((select value from public.app_settings where key = 'client_email.events'), '{}');
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'footer', (select value #>> '{}' from public.app_settings where key = 'client_email.footer'),
    'templates', (select jsonb_agg(jsonb_build_object(
        'event', c.code, 'label', c.label, 'group', case c.grp when 'orders' then 'Commandes' else 'Promotions' end,
        'enabled', coalesce((v_events ->> c.code)::boolean, true),
        'subject', coalesce(t.subject, d.subject), 'body', coalesce(t.body, d.body), 'show_button', coalesce(t.show_button, true),
        'modified', t.event is not null, 'default_subject', d.subject, 'default_body', d.body,
        'tags', (select jsonb_agg(jsonb_build_object('tag', g.tag, 'family', g.family, 'label', g.label))
                 from private.client_email_tags() g where g.family = any(private.client_email_families(c.code))))
      order by c.n)
      from private.client_email_catalog() with ordinality c(code, label, grp, n)
      cross join lateral private.client_email_default(c.code) d
      left join public.client_email_templates t on t.event = c.code));
end;
$$;
revoke all on function public.client_email_templates_list() from public, anon;
grant execute on function public.client_email_templates_list() to authenticated;

create or replace function public.client_email_preview(p_event text, p_subject text, p_body text, p_footer text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ctx jsonb;
  v_mail jsonb;
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  v_ctx := private.client_email_sample(p_event);
  v_mail := private.client_email_render(p_event, v_ctx, coalesce(p_subject, ''), coalesce(p_body, ''), p_footer);
  return v_mail || jsonb_build_object(
    'articles', v_ctx -> 'articles',
    'link', (select nullif(value #>> '{}', '') from public.app_settings where key = 'share.app_url'),
    'notice', case when (select grp from private.client_email_catalog() where code = p_event) = 'promotions'
                   then 'Vous recevez cet e-mail parce que vous avez accepté les e-mails Promotions.'
                   else 'Vous recevez cet e-mail parce que vous avez passé une commande.' end,
    'unsubscribe', (select grp from private.client_email_catalog() where code = p_event) = 'promotions',
    'values', (select jsonb_object_agg(g.tag, coalesce(nullif(v_ctx -> split_part(g.tag, '.', 1) ->> split_part(g.tag, '.', 2), ''), '—'))
               from private.client_email_tags() g where g.family = any(private.client_email_families(p_event))));
end;
$$;
revoke all on function public.client_email_preview(text, text, text, text) from public, anon;
grant execute on function public.client_email_preview(text, text, text, text) to authenticated;

create or replace function public.client_email_template_save(p_event text, p_subject text, p_body text, p_show_button boolean default true)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_bad text;
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if not exists (select 1 from private.client_email_catalog() where code = p_event) then
    raise exception 'E-mail inconnu.' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_subject, ''))) not between 1 and 150 then
    raise exception 'Objet : 1 à 150 caractères.' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_body, ''))) not between 1 and 5000 then
    raise exception 'Texte : 1 à 5 000 caractères.' using errcode = '22023';
  end if;
  v_bad := coalesce(private.client_bad_tag(p_event, p_subject), private.client_bad_tag(p_event, p_body));
  if v_bad is not null then
    raise exception '{{%}} n''existe pas pour « % ».', v_bad, (select label from private.client_email_catalog() where code = p_event)
      using errcode = '22023';
  end if;
  insert into public.client_email_templates (event, subject, body, show_button, updated_by, updated_at)
  values (p_event, btrim(p_subject), btrim(p_body), coalesce(p_show_button, true), auth.uid(), now())
  on conflict (event) do update set subject = excluded.subject, body = excluded.body, show_button = excluded.show_button,
                                    updated_by = excluded.updated_by, updated_at = now();
end;
$$;
revoke all on function public.client_email_template_save(text, text, text, boolean) from public, anon;
grant execute on function public.client_email_template_save(text, text, text, boolean) to authenticated;

create or replace function public.client_email_template_reset(p_event text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  delete from public.client_email_templates where event = p_event;
end;
$$;
revoke all on function public.client_email_template_reset(text) from public, anon;
grant execute on function public.client_email_template_reset(text) to authenticated;

create or replace function public.client_email_footer_save(p_footer text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_bad text;
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if char_length(coalesce(p_footer, '')) > 500 then
    raise exception 'Pied de page : 500 caractères au plus.' using errcode = '22023';
  end if;
  select m[1] into v_bad from regexp_matches(coalesce(p_footer, ''), '\{\{\s*([^}]*?)\s*\}\}', 'g') m
  where m[1] not in (select t.tag from private.client_email_tags() t where t.family = 'boutique') limit 1;
  if v_bad is not null then
    raise exception '{{%}} n''existe pas dans le pied de page (informations de la boutique seulement).', v_bad using errcode = '22023';
  end if;
  update public.app_settings set value = to_jsonb(coalesce(btrim(p_footer), '')) where key = 'client_email.footer';
end;
$$;
revoke all on function public.client_email_footer_save(text) from public, anon;
grant execute on function public.client_email_footer_save(text) to authenticated;

-- Essai : envoyé aux adresses de l'équipe (jamais à un client), même si l'envoi aux clients est coupé.
create or replace function public.client_email_template_test(p_event text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_to jsonb := coalesce((select value from public.app_settings where key = 'admin_email.recipients'), '[]');
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if not exists (select 1 from private.client_email_catalog() where code = p_event) then
    raise exception 'E-mail inconnu.' using errcode = '22023';
  end if;
  if jsonb_typeof(v_to) <> 'array' or jsonb_array_length(v_to) = 0 then
    raise exception 'Ajoutez une adresse de l''équipe dans « E-mails à l''administrateur ».' using errcode = '22023';
  end if;
  insert into private.client_email_outbox (event, category, ctx, test_to, vars)
  values (p_event, 'orders', private.client_email_sample(p_event), v_to, '{}');
end;
$$;
revoke all on function public.client_email_template_test(text) from public, anon;
grant execute on function public.client_email_template_test(text) to authenticated;

-- -----------------------------------------------------------------------------
-- 7. Console : e-mails d'un client, adresse facultative ; commande saisie (C1)
-- -----------------------------------------------------------------------------
create or replace function public.admin_customer_emails(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  a record;
  v_prefs public.notification_preferences;
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into a from private.client_email_address(p_user_id);
  select * into v_prefs from public.notification_preferences where user_id = p_user_id;
  return jsonb_build_object(
    'email', a.email, 'source', a.source,
    'orders', coalesce(v_prefs.email_orders, true), 'promotions', coalesce(v_prefs.email_promotions, false),
    'can_edit', private.has_permission('customers.manage') and coalesce(a.source, 'fiche') = 'fiche',
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
                'id', x.id, 'created_at', x.created_at, 'sent_at', x.sent_at, 'event', x.event,
                'label', (select label from private.client_email_catalog() where code = x.event),
                'subject', x.subject, 'status', x.status, 'reason', x.reason, 'order_id', x.order_id) order by x.id desc), '[]')
              from (select * from private.client_email_outbox o
                    where o.user_id = p_user_id and o.test_to is null and o.reason is distinct from 'Pas d''adresse e-mail'
                    order by o.id desc limit 30) x));
end;
$$;
revoke all on function public.admin_customer_emails(uuid) from public, anon;
grant execute on function public.admin_customer_emails(uuid) to authenticated;

create or replace function public.admin_set_customer_email(p_user_id uuid, p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text := nullif(lower(btrim(coalesce(p_email, ''))), '');
begin
  if not private.has_permission('customers.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if (select source from private.client_email_address(p_user_id)) = 'compte' then
    raise exception 'Ce client a un compte : son adresse est celle de connexion, il la change lui-même.' using errcode = '22023';
  end if;
  if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$' then
    raise exception 'Adresse e-mail invalide.' using errcode = '22023';
  end if;
  update public.profiles set contact_email = v_email where id = p_user_id;
  if not found then
    raise exception 'Client introuvable.' using errcode = 'P0002';
  end if;
end;
$$;
revoke all on function public.admin_set_customer_email(uuid, text) from public, anon;
grant execute on function public.admin_set_customer_email(uuid, text) to authenticated;

-- Client retrouvé par son numéro : son adresse e-mail (compte ou facultative).
create or replace function public.admin_find_customer(p_phone text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v jsonb;
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  v := private.admin_find_customer_fi2(p_phone);
  if v is null then
    return null;
  end if;
  perform private.loyalty_expire((v ->> 'id')::uuid);
  return v || jsonb_build_object('loyalty_balance', private.loyalty_balance((v ->> 'id')::uuid),
                                 'email', (select email from private.client_email_address((v ->> 'id')::uuid)));
end;
$$;

-- Commande saisie (C1) : « E-mail (facultatif) » enregistré sur la fiche d'un client sans compte.
alter function public.admin_create_order(jsonb, jsonb, public.fulfillment_mode, jsonb, integer, text, text, boolean, jsonb, jsonb)
  rename to admin_create_order_ec;
alter function public.admin_create_order_ec(jsonb, jsonb, public.fulfillment_mode, jsonb, integer, text, text, boolean, jsonb, jsonb)
  set schema private;
revoke all on function private.admin_create_order_ec(jsonb, jsonb, public.fulfillment_mode, jsonb, integer, text, text, boolean, jsonb, jsonb)
  from public, anon, authenticated;

create or replace function public.admin_create_order(p_customer jsonb, p_items jsonb, p_fulfillment public.fulfillment_mode,
                                                     p_address jsonb default null, p_delivery_fee integer default null,
                                                     p_note text default null, p_channel text default 'whatsapp',
                                                     p_confirm boolean default false, p_payment jsonb default null,
                                                     p_loyalty jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text := nullif(lower(btrim(coalesce(p_customer ->> 'email', ''))), '');
  v_result jsonb;
  v_owner uuid;
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_email is not null and (char_length(v_email) > 254 or v_email !~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$') then
    raise exception 'Adresse e-mail du client invalide.' using errcode = '22023';
  end if;
  v_result := private.admin_create_order_ec(p_customer - 'email', p_items, p_fulfillment, p_address, p_delivery_fee, p_note,
                                            p_channel, p_confirm, p_payment, p_loyalty);
  if v_email is not null then
    select owner_id into v_owner from public.orders where id = (v_result ->> 'id')::uuid;
    if coalesce((select source from private.client_email_address(v_owner)), 'fiche') = 'fiche' then
      update public.profiles set contact_email = v_email where id = v_owner;
    end if;
  end if;
  return v_result;
end;
$$;
revoke all on function public.admin_create_order(jsonb, jsonb, public.fulfillment_mode, jsonb, integer, text, text, boolean, jsonb, jsonb)
  from public, anon;
grant execute on function public.admin_create_order(jsonb, jsonb, public.fulfillment_mode, jsonb, integer, text, text, boolean, jsonb, jsonb)
  to authenticated;

-- -----------------------------------------------------------------------------
-- 8. Client : préférences par e-mail, adresse facultative, désabonnement
-- -----------------------------------------------------------------------------
create or replace function public.get_my_notification_preferences()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select jsonb_build_object('orders', p.orders, 'promotions', p.promotions, 'account', p.account,
                               'push', p.push, 'whatsapp', p.whatsapp,
                               'email_orders', p.email_orders, 'email_promotions', p.email_promotions)
     from public.notification_preferences p where p.user_id = auth.uid()),
    '{"orders": true, "promotions": true, "account": true, "push": true, "whatsapp": false,
      "email_orders": true, "email_promotions": false}'::jsonb)
  || (select jsonb_build_object('email', a.email, 'email_source', a.source) from private.client_email_address(auth.uid()) a);
$$;

create or replace function public.set_my_notification_preferences(p_prefs jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  k text;
begin
  if v_uid is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  if p_prefs is null or jsonb_typeof(p_prefs) <> 'object' then
    raise exception 'Préférences invalides.' using errcode = '22023';
  end if;
  for k in select jsonb_object_keys(p_prefs) loop
    if k not in ('orders', 'promotions', 'account', 'push', 'whatsapp', 'email_orders', 'email_promotions')
       or jsonb_typeof(p_prefs -> k) <> 'boolean' then
      raise exception 'Préférence inconnue : %.', k using errcode = '22023';
    end if;
  end loop;
  insert into public.notification_preferences (user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.notification_preferences set
    orders = coalesce((p_prefs ->> 'orders')::boolean, orders),
    promotions = coalesce((p_prefs ->> 'promotions')::boolean, promotions),
    account = coalesce((p_prefs ->> 'account')::boolean, account),
    push = coalesce((p_prefs ->> 'push')::boolean, push),
    whatsapp = coalesce((p_prefs ->> 'whatsapp')::boolean, whatsapp),
    email_orders = coalesce((p_prefs ->> 'email_orders')::boolean, email_orders),
    email_promotions = coalesce((p_prefs ->> 'email_promotions')::boolean, email_promotions),
    updated_at = now()
  where user_id = v_uid;
  return public.get_my_notification_preferences();
end;
$$;

-- Invité (sans compte) : adresse facultative donnée à la validation de la commande, et accord pour les promotions.
create or replace function public.set_my_contact_email(p_email text, p_promotions boolean default false)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_email text := nullif(lower(btrim(coalesce(p_email, ''))), '');
begin
  if v_uid is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  if (select source from private.client_email_address(v_uid)) = 'compte' then
    raise exception 'Votre compte utilise déjà son adresse de connexion.' using errcode = '22023';
  end if;
  if v_email is not null and (char_length(v_email) > 254 or v_email !~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$') then
    raise exception 'Adresse e-mail invalide.' using errcode = '22023';
  end if;
  update public.profiles set contact_email = v_email where id = v_uid;
  insert into public.notification_preferences (user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.notification_preferences set email_promotions = coalesce(p_promotions, false) and v_email is not null,
                                             updated_at = now()
   where user_id = v_uid;
end;
$$;
revoke all on function public.set_my_contact_email(text, boolean) from public, anon;
grant execute on function public.set_my_contact_email(text, boolean) to authenticated;

-- Lien « Ne plus recevoir ces e-mails » (page publique de la console, sans connexion) : jeton aléatoire du client.
-- p_subscribe = true : « Recevoir de nouveau les promotions ». Réponse : adresse masquée et état.
create or replace function public.email_unsubscribe(p_token text, p_subscribe boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid;
  v_email text;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then
    raise exception 'Lien invalide.' using errcode = '22023';
  end if;
  select user_id into v_user from private.email_tokens where token = p_token;
  if v_user is null then
    raise exception 'Lien invalide ou expiré.' using errcode = 'P0002';
  end if;
  insert into public.notification_preferences (user_id) values (v_user) on conflict (user_id) do nothing;
  update public.notification_preferences set email_promotions = coalesce(p_subscribe, false), updated_at = now()
   where user_id = v_user;
  v_email := (select email from private.client_email_address(v_user));
  return jsonb_build_object(
    'email', case when v_email is null then null
                  else left(v_email, 1) || '•••' || substr(v_email, position('@' in v_email)) end,
    'promotions', coalesce(p_subscribe, false));
end;
$$;
revoke all on function public.email_unsubscribe(text, boolean) from public;
grant execute on function public.email_unsubscribe(text, boolean) to anon, authenticated;
