-- ME2 (17/12/2026, maquettes ME-W-Modeles et ME-M-Email validées : « parfait je valide ») : modèles d'e-mails à
-- l'administrateur modifiables dans la console. Objet et texte (mise en forme D78) avec des balises {{famille.champ}}
-- remplacées à l'envoi par les informations du client, de la commande, du paiement, de la boutique et de l'action.
-- Texte d'origine gardé (retour possible) ; pied de page commun ; bouton « Ouvrir dans la console » par modèle ;
-- logo officiel en tête (fichier email/logo.png de la console, copie de docs/brand/logo-email.png).

-- -----------------------------------------------------------------------------
-- 1. Balises disponibles et familles par action
-- -----------------------------------------------------------------------------
create or replace function private.admin_email_tags()
returns table (tag text, family text, label text)
language sql
immutable
set search_path = ''
as $$
  values
    ('client.nom_complet', 'client', 'Nom complet'), ('client.nom', 'client', 'Nom'), ('client.prenom', 'client', 'Prénom'),
    ('client.whatsapp', 'client', 'WhatsApp'), ('client.email', 'client', 'E-mail'), ('client.ville', 'client', 'Ville'),
    ('client.nb_commandes', 'client', 'Nombre de commandes'), ('client.depense_totale', 'client', 'Dépense totale'),
    ('client.type', 'client', 'Type (compte, invité, fiche)'),
    ('commande.numero', 'commande', 'Numéro'), ('commande.date', 'commande', 'Date'), ('commande.etape', 'commande', 'Étape'),
    ('commande.etape_precedente', 'commande', 'Étape précédente'), ('commande.canal', 'commande', 'Canal'),
    ('commande.mode', 'commande', 'Livraison ou retrait'), ('commande.adresse', 'commande', 'Adresse'),
    ('commande.articles', 'commande', 'Tableau des articles'), ('commande.nb_articles', 'commande', 'Nombre d''articles'),
    ('commande.sous_total', 'commande', 'Sous-total articles'), ('commande.livraison', 'commande', 'Frais de livraison'),
    ('commande.remise', 'commande', 'Remise'), ('commande.code_promo', 'commande', 'Code promo'),
    ('commande.total', 'commande', 'Total'), ('commande.paye', 'commande', 'Déjà payé'),
    ('commande.reste_a_payer', 'commande', 'Reste à payer'), ('commande.note', 'commande', 'Note du client'),
    ('commande.lien', 'commande', 'Lien vers la console'),
    ('paiement.montant', 'paiement', 'Montant'), ('paiement.moyen', 'paiement', 'Moyen'),
    ('paiement.reference', 'paiement', 'Référence'), ('paiement.recu', 'paiement', 'Numéro de reçu'),
    ('paiement.motif_annulation', 'paiement', 'Motif d''annulation'),
    ('boutique.nom', 'boutique', 'Nom'), ('boutique.telephone', 'boutique', 'Téléphone'),
    ('boutique.whatsapp', 'boutique', 'WhatsApp'), ('boutique.adresse', 'boutique', 'Adresse'),
    ('boutique.ville', 'boutique', 'Ville'), ('boutique.rccm', 'boutique', 'RCCM'), ('boutique.ifu', 'boutique', 'IFU'),
    ('boutique.lien_application', 'boutique', 'Lien de l''application'),
    ('action.auteur', 'action', 'Membre de l''équipe'), ('action.date', 'action', 'Date'), ('action.motif', 'action', 'Motif'),
    ('avis.note', 'avis', 'Note'), ('avis.commentaire', 'avis', 'Commentaire'), ('avis.article', 'avis', 'Article'),
    ('retour.motif', 'retour', 'Motif'), ('retour.souhait', 'retour', 'Souhait'), ('retour.precisions', 'retour', 'Précisions'),
    ('stock.article', 'stock', 'Article'), ('stock.disponible', 'stock', 'Disponible'), ('stock.seuil', 'stock', 'Seuil d''alerte'),
    ('stock.en_stock', 'stock', 'En stock'), ('stock.reserve', 'stock', 'Réservé'),
    ('caisse.membre', 'caisse', 'Membre'), ('caisse.montant', 'caisse', 'Montant remis'),
    ('caisse.reste_detenu', 'caisse', 'Reste détenu'), ('caisse.note', 'caisse', 'Note'),
    ('promo.code', 'promo', 'Code'), ('promo.remise', 'promo', 'Remise');
$$;
revoke all on function private.admin_email_tags() from public, anon;

create or replace function private.admin_email_families(p_event text)
returns text[]
language sql
immutable
set search_path = ''
as $$
  select case p_event
    when 'order.new' then '{client,commande,boutique,action}'
    when 'order.staff' then '{client,commande,boutique,action}'
    when 'order.modified' then '{client,commande,boutique,action}'
    when 'order.status' then '{client,commande,boutique,action}'
    when 'order.cancelled' then '{client,commande,boutique,action}'
    when 'payment.received' then '{client,commande,paiement,boutique,action}'
    when 'payment.voided' then '{client,commande,paiement,boutique,action}'
    when 'payment.proof' then '{client,commande,paiement,boutique}'
    when 'cash.handover' then '{caisse,boutique,action}'
    when 'customer.new' then '{client,boutique}'
    when 'review.new' then '{client,avis,boutique}'
    when 'return.request' then '{client,commande,retour,boutique}'
    when 'promo.used' then '{client,commande,promo,boutique}'
    when 'stock.low' then '{stock,boutique}'
    else '{boutique,action}' end::text[];
$$;
revoke all on function private.admin_email_families(text) from public, anon;

-- Modèles d'origine (le texte d'avant ME2, avec des balises).
create or replace function private.admin_email_default(p_event text, out subject text, out body text)
language sql
immutable
set search_path = ''
as $$
  select '{{boutique.nom}} · ' || s, b from (values
    ('order.new', 'Nouvelle commande {{commande.numero}} · {{commande.total}}',
     E'Une nouvelle commande vient d''être passée dans l''application.\n\n**Client :** {{client.nom_complet}} · {{client.whatsapp}}\n\n{{commande.articles}}\n\n**Remise :** {{commande.mode}} — {{commande.adresse}}\n**Total :** {{commande.total}}\n**Étape :** {{commande.etape}}'),
    ('order.staff', 'Commande saisie {{commande.numero}} · {{commande.total}}',
     E'Commande saisie par **{{action.auteur}}** ({{commande.canal}}).\n\n**Client :** {{client.nom_complet}} · {{client.whatsapp}}\n\n{{commande.articles}}\n\n**Remise :** {{commande.mode}} — {{commande.adresse}}\n**Total :** {{commande.total}} · déjà payé {{commande.paye}}\n**Étape :** {{commande.etape}}'),
    ('order.modified', 'Commande modifiée {{commande.numero}}',
     E'La commande **{{commande.numero}}** a été modifiée par {{action.auteur}}.\n{{action.motif}}\n\n{{commande.articles}}\n\n**Nouveau total :** {{commande.total}} · reste à payer {{commande.reste_a_payer}}'),
    ('order.status', '{{commande.numero}} : {{commande.etape}}',
     E'La commande **{{commande.numero}}** passe de « {{commande.etape_precedente}} » à « {{commande.etape}} » (par {{action.auteur}}).\n\n**Client :** {{client.nom_complet}} · {{client.whatsapp}}\n**Total :** {{commande.total}} · reste à payer {{commande.reste_a_payer}}'),
    ('order.cancelled', 'Commande annulée {{commande.numero}}',
     E'La commande **{{commande.numero}}** a été annulée par {{action.auteur}}.\n**Motif :** {{action.motif}}\n\n**Client :** {{client.nom_complet}} · {{client.whatsapp}}\n\n{{commande.articles}}\n\n**Total :** {{commande.total}} · déjà payé {{commande.paye}}'),
    ('payment.received', 'Paiement {{paiement.montant}} · {{commande.numero}}',
     E'Paiement de **{{paiement.montant}}** en {{paiement.moyen}} enregistré par {{action.auteur}} (reçu {{paiement.recu}}, référence {{paiement.reference}}).\n\n**Commande :** {{commande.numero}} · {{client.nom_complet}}\n**Total :** {{commande.total}} · payé {{commande.paye}} · reste {{commande.reste_a_payer}}'),
    ('payment.voided', 'Paiement annulé · {{commande.numero}}',
     E'Le paiement de **{{paiement.montant}}** ({{paiement.moyen}}, reçu {{paiement.recu}}) a été annulé par {{action.auteur}}.\n**Motif :** {{paiement.motif_annulation}}\n\n**Commande :** {{commande.numero}} · reste à payer {{commande.reste_a_payer}}'),
    ('payment.proof', 'Capture de paiement à vérifier · {{commande.numero}}',
     E'{{client.nom_complet}} a envoyé une capture de paiement de **{{paiement.montant}}** ({{paiement.moyen}}). Elle attend une vérification.\n\n**Commande :** {{commande.numero}} · total {{commande.total}}'),
    ('cash.handover', 'Remise d''espèces · {{caisse.montant}}',
     E'**{{caisse.membre}}** a remis **{{caisse.montant}}** à {{action.auteur}}.\nNote : {{caisse.note}}\nEspèces encore détenues : {{caisse.reste_detenu}}'),
    ('customer.new', 'Nouveau client · {{client.nom_complet}}',
     E'Un client vient de créer son compte.\n\n- **Nom :** {{client.nom_complet}}\n- **WhatsApp :** {{client.whatsapp}}\n- **E-mail :** {{client.email}}'),
    ('review.new', 'Nouvel avis {{avis.note}}/5 · {{avis.article}}',
     E'{{client.nom_complet}} a donné **{{avis.note}}/5** à « {{avis.article}} ».\n\n« {{avis.commentaire}} »'),
    ('return.request', 'Demande de retour · {{commande.numero}}',
     E'{{client.nom_complet}} demande un retour.\n\n- **Motif :** {{retour.motif}}\n- **Souhait :** {{retour.souhait}}\n- **Précisions :** {{retour.precisions}}\n\n{{commande.articles}}'),
    ('promo.used', 'Code {{promo.code}} utilisé · {{commande.numero}}',
     E'Remise de **{{promo.remise}}** avec le code **{{promo.code}}** sur la commande {{commande.numero}} de {{client.nom_complet}}.\n**Total :** {{commande.total}}'),
    ('stock.low', 'Stock bas : {{stock.article}}',
     E'« **{{stock.article}}** » : {{stock.disponible}} disponible(s) (en stock {{stock.en_stock}}, réservé {{stock.reserve}}, seuil {{stock.seuil}}).'),
    ('test', 'E-mail de test',
     E'Ceci est un e-mail de test demandé par **{{action.auteur}}** le {{action.date}}.\nLes e-mails à l''administrateur fonctionnent.')
  ) v(e, s, b) where e = p_event;
$$;
revoke all on function private.admin_email_default(text) from public, anon;

-- -----------------------------------------------------------------------------
-- 2. Modèles enregistrés et pied de page
-- -----------------------------------------------------------------------------
create table public.admin_email_templates (
  event        text primary key,
  subject      text not null check (char_length(subject) between 1 and 150),
  body         text not null check (char_length(body) between 1 and 5000),
  show_button  boolean not null default true,
  updated_by   uuid references auth.users (id) on delete set null,
  updated_at   timestamptz not null default now()
);
comment on table public.admin_email_templates is 'Modèles d''e-mails modifiés dans la console (ME2) ; absent = modèle d''origine.';
alter table public.admin_email_templates enable row level security;
create policy "modèles d'e-mails : lecture paramètres" on public.admin_email_templates for select to authenticated
  using (private.has_permission('settings.manage'));
create trigger admin_email_templates_audit after insert or update or delete on public.admin_email_templates
  for each row execute function private.audit_row();

insert into public.app_settings (key, value, is_public) values
  ('admin_email.footer', to_jsonb(E'{{boutique.nom}} · {{boutique.telephone}} · {{boutique.adresse}}\nE-mail automatique.'::text), false)
on conflict (key) do nothing;

alter table private.admin_email_outbox
  add column articles jsonb,
  add column footer text,
  add column show_button boolean not null default true;

-- -----------------------------------------------------------------------------
-- 3. Informations (contexte) et rendu des balises
-- -----------------------------------------------------------------------------
create or replace function private.ctx_shop()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'nom', coalesce(nullif(i ->> 'name', ''), 'MON MOOD.'), 'telephone', i ->> 'phone',
    'whatsapp', (select nullif(value #>> '{}', '') from public.app_settings where key = 'support.whatsapp_e164'),
    'adresse', i ->> 'address', 'ville', i ->> 'city', 'rccm', i ->> 'rccm', 'ifu', i ->> 'ifu',
    'lien_application', (select nullif(value #>> '{}', '') from public.app_settings where key = 'share.app_url'))
  from (select coalesce((select value from public.app_settings where key = 'shop.identity'), '{}') as i) s;
$$;
revoke all on function private.ctx_shop() from public, anon, authenticated;

create or replace function private.ctx_client(p_user uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'nom', p.last_name, 'prenom', p.first_name, 'nom_complet', nullif(private.person_name(p.id), ''),
    'whatsapp', p.whatsapp_e164,
    'email', case when coalesce(u.is_anonymous, false) then null else u.email end,
    'ville', (select a.city from public.addresses a where a.user_id = p.id order by a.is_default desc, a.created_at desc limit 1),
    'nb_commandes', (select count(*) from public.orders o where o.owner_id = p.id and o.status <> 'cancelled')::text,
    'depense_totale', private.fcfa_text((select coalesce(sum(pa.amount_fcfa), 0) from public.payments pa
                                         join public.orders o on o.id = pa.order_id where o.owner_id = p.id and pa.voided_at is null)::integer),
    'type', case when not coalesce(u.is_anonymous, false) then 'Compte'
                 when u.raw_app_meta_data ->> 'provider' = 'boutique' then 'Fiche boutique' else 'Invité' end)
  from public.profiles p left join auth.users u on u.id = p.id
  where p.id = p_user;
$$;
revoke all on function private.ctx_client(uuid) from public, anon, authenticated;

-- Contexte d'une commande : familles client, commande, boutique + articles (tableau) + lien.
create or replace function private.ctx_order(p_order_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'client', coalesce(private.ctx_client(o.owner_id), '{}') || jsonb_strip_nulls(jsonb_build_object('whatsapp', o.contact_phone)),
    'commande', jsonb_build_object(
      'numero', o.number,
      'date', to_char(o.created_at at time zone 'Africa/Ouagadougou', 'DD/MM/YYYY HH24:MI'),
      'etape', private.order_status_label(o.status),
      'canal', case o.channel when 'app' then 'application' when 'whatsapp' then 'WhatsApp' when 'phone' then 'téléphone' else 'en boutique' end,
      'mode', case when o.fulfillment = 'delivery' then 'Livraison' else 'Retrait à la boutique' end,
      'adresse', case when o.fulfillment = 'delivery'
                      then concat_ws(', ', o.address ->> 'city', o.address ->> 'district', o.address ->> 'landmark') end,
      'nb_articles', (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id)::text,
      'sous_total', private.fcfa_text(o.items_total_fcfa),
      'livraison', private.fcfa_text(o.delivery_fee_fcfa),
      'remise', case when o.discount_fcfa > 0 then private.fcfa_text(o.discount_fcfa) end,
      'code_promo', o.promo_code,
      'total', private.fcfa_text(o.total_fcfa),
      'paye', private.fcfa_text((select coalesce(sum(amount_fcfa), 0) from public.payments where order_id = o.id and voided_at is null)::integer),
      'reste_a_payer', private.fcfa_text(greatest(0, o.total_fcfa - (select coalesce(sum(amount_fcfa), 0) from public.payments
                                                                    where order_id = o.id and voided_at is null))::integer),
      'note', o.note,
      'lien', (select rtrim(value #>> '{}', '/') || '/commandes/' || o.id from public.app_settings where key = 'admin_email.console_url'),
      'articles', '[[articles]]'),
    'boutique', private.ctx_shop(),
    'articles', (select coalesce(jsonb_agg(jsonb_build_object(
                   'article', i.product_name,
                   'variante', (select string_agg(concat_ws(' · ', l.color_name, l.size), ', ') from public.order_item_lines l where l.order_item_id = i.id),
                   'quantite', i.quantity, 'prix', private.fcfa_text(i.total_fcfa)) order by i.position), '[]')
                 from public.order_items i where i.order_id = o.id))
  from public.orders o where o.id = p_order_id;
$$;
revoke all on function private.ctx_order(uuid) from public, anon, authenticated;

create or replace function private.ctx_action(p_motif text default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('auteur', coalesce(nullif(private.person_name(auth.uid()), ''), 'le système'),
                            'date', to_char(now() at time zone 'Africa/Ouagadougou', 'DD/MM/YYYY HH24:MI'),
                            'motif', p_motif);
$$;
revoke all on function private.ctx_action(text) from public, anon, authenticated;

-- Remplace chaque {{famille.champ}} par sa valeur ; valeur absente : « — ». Avec p_mark, chaque valeur est encadrée par
-- U+E000 … U+E001 : l'expéditeur l'affiche telle quelle (un nom ou un avis contenant ** ou [lien](…) ne met rien en forme).
create or replace function private.render_tags(p_tpl text, p_ctx jsonb, p_mark boolean default false)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  m text[];
  v text;
  out text := p_tpl;
begin
  for m in select distinct regexp_matches(p_tpl, '\{\{\s*([a-z_]+)\.([a-z_]+)\s*\}\}', 'g') loop
    v := coalesce(nullif(btrim(replace(replace(p_ctx -> m[1] ->> m[2], U&'\E000', ''), U&'\E001', '')), ''), '—');
    if p_mark and v <> '[[articles]]' then
      v := U&'\E000' || v || U&'\E001';
    end if;
    out := regexp_replace(out, '\{\{\s*' || m[1] || '\.' || m[2] || '\s*\}\}', replace(v, '\', '\\'), 'g');
  end loop;
  return out;
end;
$$;
revoke all on function private.render_tags(text, jsonb, boolean) from public, anon;

-- Balises inconnues ou hors des familles de l'action (null si tout va bien).
create or replace function private.bad_tag(p_event text, p_text text)
returns text
language sql
stable
set search_path = ''
as $$
  select m[1] from regexp_matches(coalesce(p_text, ''), '\{\{\s*([^}]*?)\s*\}\}', 'g') m
  where m[1] not in (select t.tag from private.admin_email_tags() t where t.family = any(private.admin_email_families(p_event)))
  limit 1;
$$;
revoke all on function private.bad_tag(text, text) from public, anon;

-- Mise en file d'un e-mail rendu avec son modèle (enregistré ou d'origine).
create or replace function private.admin_email_send(p_event text, p_ctx jsonb, p_force boolean default false)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_events jsonb := coalesce((select value from public.app_settings where key = 'admin_email.events'), '{}');
  v_recipients jsonb := coalesce((select value from public.app_settings where key = 'admin_email.recipients'), '[]');
  t record;
  v_footer text := (select value #>> '{}' from public.app_settings where key = 'admin_email.footer');
  v_ctx jsonb := coalesce(p_ctx, '{}') || jsonb_build_object('boutique', private.ctx_shop());
begin
  if jsonb_typeof(v_recipients) <> 'array' or jsonb_array_length(v_recipients) = 0 then
    return;
  end if;
  if not p_force and p_event <> 'test' and coalesce((v_events ->> p_event)::boolean, true) = false then
    return;
  end if;
  select coalesce(c.subject, d.subject) as subject, coalesce(c.body, d.body) as body, coalesce(c.show_button, true) as show_button
  into t
  from private.admin_email_default(p_event) d
  left join public.admin_email_templates c on c.event = p_event;
  insert into private.admin_email_outbox (event, subject, body, link, articles, footer, show_button)
  values (p_event, left(private.render_tags(t.subject, v_ctx), 200), left(private.render_tags(t.body, v_ctx, true), 8000),
          v_ctx -> 'commande' ->> 'lien', v_ctx -> 'articles', private.render_tags(coalesce(v_footer, ''), v_ctx), t.show_button);
end;
$$;
revoke all on function private.admin_email_send(text, jsonb, boolean) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 4. Actions surveillées : même moment qu'avant, texte venant des modèles
-- -----------------------------------------------------------------------------
create or replace function private.mail_on_order()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  v_ctx jsonb;
begin
  select * into o from public.orders where id = new.id;
  if not found then
    return null;
  end if;
  v_ctx := private.ctx_order(o.id);
  if tg_op = 'INSERT' then
    v_ctx := v_ctx || jsonb_build_object('action', private.ctx_action()
      || jsonb_build_object('auteur', coalesce(nullif(private.person_name(o.created_by), ''), 'l''équipe')));
    perform private.admin_email_send(case when o.channel = 'app' then 'order.new' else 'order.staff' end, v_ctx);
  elsif new.status is distinct from old.status then
    if o.created_at = now() then
      return null;
    end if;
    v_ctx := jsonb_set(v_ctx, '{commande,etape_precedente}', to_jsonb(private.order_status_label(old.status)));
    if new.status = 'cancelled' then
      v_ctx := v_ctx || jsonb_build_object('action', private.ctx_action(
        (select e.comment from public.order_events e where e.order_id = o.id and e.to_status = 'cancelled' order by e.id desc limit 1)));
      perform private.admin_email_send('order.cancelled', v_ctx);
    else
      v_ctx := v_ctx || jsonb_build_object('action', private.ctx_action());
      perform private.admin_email_send('order.status', v_ctx);
    end if;
  end if;
  return null;
end;
$$;

create or replace function private.mail_on_order_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.from_status is not distinct from new.to_status and new.comment like 'Commande modifiée%' then
    perform private.admin_email_send('order.modified', private.ctx_order(new.order_id)
      || jsonb_build_object('action', private.ctx_action(new.comment)
         || jsonb_build_object('auteur', coalesce(nullif(private.person_name(new.actor_id), ''), 'l''équipe'))));
  end if;
  return null;
end;
$$;

create or replace function private.ctx_payment(p public.payments)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('montant', private.fcfa_text(p.amount_fcfa),
    'moyen', case p.method::text when 'cash' then 'espèces' when 'orange_money' then 'Orange Money' when 'moov_money' then 'Moov Money'
                                 when 'mobile_money' then 'mobile money' else 'autre moyen' end,
    'reference', p.reference, 'recu', p.receipt_number, 'motif_annulation', p.void_reason);
$$;
revoke all on function private.ctx_payment(public.payments) from public, anon, authenticated;

create or replace function private.mail_on_payment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    perform private.admin_email_send('payment.received', private.ctx_order(new.order_id)
      || jsonb_build_object('paiement', private.ctx_payment(new),
                            'action', private.ctx_action() || jsonb_build_object('auteur', coalesce(nullif(private.person_name(new.received_by), ''), 'l''équipe'))));
  elsif old.voided_at is null and new.voided_at is not null then
    perform private.admin_email_send('payment.voided', private.ctx_order(new.order_id)
      || jsonb_build_object('paiement', private.ctx_payment(new), 'action', private.ctx_action(new.void_reason)));
  end if;
  return null;
end;
$$;

create or replace function private.mail_on_simple()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_product text;
begin
  case tg_table_name
    when 'payment_proofs' then
      perform private.admin_email_send('payment.proof', private.ctx_order(new.order_id)
        || jsonb_build_object('paiement', jsonb_build_object('montant', private.fcfa_text(new.amount_fcfa),
             'moyen', case new.method::text when 'orange_money' then 'Orange Money' when 'moov_money' then 'Moov Money' else 'mobile money' end)));
    when 'return_requests' then
      perform private.admin_email_send('return.request', private.ctx_order(new.order_id)
        || jsonb_build_object('retour', jsonb_build_object('motif', new.reason, 'souhait', new.wish, 'precisions', new.description)));
    when 'product_reviews' then
      select name into v_product from public.products where id = new.product_id;
      perform private.admin_email_send('review.new', jsonb_build_object('client', private.ctx_client(new.user_id),
        'avis', jsonb_build_object('note', new.rating::text, 'commentaire', new.comment, 'article', v_product)));
    when 'promo_code_uses' then
      perform private.admin_email_send('promo.used', private.ctx_order(new.order_id)
        || jsonb_build_object('promo', jsonb_build_object('code', (select code from public.promo_codes where id = new.code_id),
                                                          'remise', private.fcfa_text(new.discount_fcfa))));
    when 'cash_handovers' then
      perform private.admin_email_send('cash.handover', jsonb_build_object(
        'caisse', jsonb_build_object('membre', private.person_name(new.from_user), 'montant', private.fcfa_text(new.amount_fcfa),
                                     'reste_detenu', private.fcfa_text(private.cash_held(new.from_user)), 'note', new.note),
        'action', private.ctx_action() || jsonb_build_object('auteur', coalesce(nullif(private.person_name(new.received_by), ''), 'la boutique')),
        'commande', jsonb_build_object('lien', (select rtrim(value #>> '{}', '/') || '/paiements?onglet=caisse'
                                                from public.app_settings where key = 'admin_email.console_url'))));
  end case;
  return null;
end;
$$;

create or replace function private.mail_on_stock()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_before integer := old.on_hand - old.reserved;
  v_after integer := new.on_hand - new.reserved;
begin
  if v_after <= new.reorder_threshold and v_before > old.reorder_threshold then
    perform private.admin_email_send('stock.low', jsonb_build_object(
      'stock', jsonb_build_object('article', (select name from public.products where id = new.product_id),
                                  'disponible', greatest(v_after, 0)::text, 'seuil', new.reorder_threshold::text,
                                  'en_stock', new.on_hand::text, 'reserve', new.reserved::text),
      'commande', jsonb_build_object('lien', (select rtrim(value #>> '{}', '/') || '/stock'
                                              from public.app_settings where key = 'admin_email.console_url'))));
  end if;
  return null;
end;
$$;

create or replace function private.mail_new_customer(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.admin_email_send('customer.new', jsonb_build_object('client', private.ctx_client(p_user),
    'commande', jsonb_build_object('lien', (select rtrim(value #>> '{}', '/') || '/clients'
                                            from public.app_settings where key = 'admin_email.console_url'))));
end;
$$;

create or replace function public.admin_email_test()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if jsonb_array_length(coalesce((select value from public.app_settings where key = 'admin_email.recipients'), '[]')) = 0 then
    raise exception 'Ajoutez au moins une adresse et enregistrez.' using errcode = '22023';
  end if;
  perform private.admin_email_send('test', jsonb_build_object('action', private.ctx_action()), true);
end;
$$;

-- L'ancienne mise en file (texte écrit dans le serveur) n'est plus utilisée.
drop function private.admin_email(text, text, text, text);
drop function private.order_summary(uuid);

-- Expéditeur : articles, pied de page et bouton avec chaque e-mail.
create or replace function public.admin_email_claim(p_limit integer default 50)
returns jsonb
language sql
security definer
set search_path = ''
as $$
  with picked as (
    update private.admin_email_outbox o set attempts = o.attempts + 1
    where o.id in (select id from private.admin_email_outbox where status = 'pending' and attempts < 5
                   order by created_at limit greatest(1, least(p_limit, 200)) for update skip locked)
    returning o.id, o.event, o.subject, o.body, o.link, o.articles, o.footer, o.show_button
  )
  select jsonb_build_object(
    'sender', (select value #>> '{}' from public.app_settings where key = 'admin_email.sender'),
    'recipients', coalesce((select value from public.app_settings where key = 'admin_email.recipients'), '[]'),
    'logo', (select rtrim(value #>> '{}', '/') || '/email/logo.png' from public.app_settings where key = 'admin_email.console_url'),
    'shop', private.ctx_shop() ->> 'nom',
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'event', event, 'subject', subject, 'body', body,
                                                          'link', case when show_button then link end,
                                                          'articles', articles, 'footer', footer)) from picked), '[]'));
$$;

-- -----------------------------------------------------------------------------
-- 5. Console : liste, aperçu, enregistrement, retour à l'origine, test d'un modèle
-- -----------------------------------------------------------------------------
-- Contexte d'exemple : la dernière vraie commande (et le dernier paiement, avis… de la boutique) ; sinon fictif.
create or replace function private.ctx_sample(p_event text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_order uuid := (select id from public.orders order by created_at desc limit 1);
  v_ctx jsonb;
  p public.payments;
begin
  if v_order is not null then
    v_ctx := private.ctx_order(v_order);
  else
    v_ctx := jsonb_build_object(
      'client', jsonb_build_object('nom', 'Ouédraogo', 'prenom', 'Awa', 'nom_complet', 'Ouédraogo Awa', 'whatsapp', '+22670000001',
                                   'ville', 'Ouagadougou', 'nb_commandes', '4', 'depense_totale', private.fcfa_text(86500), 'type', 'Compte'),
      'commande', jsonb_build_object('numero', 'MM-000131', 'date', '17/12/2026 09:41', 'etape', 'Reçue', 'canal', 'application',
                                     'mode', 'Livraison', 'adresse', 'Ouagadougou, Gounghin, près de la pharmacie', 'nb_articles', '3',
                                     'sous_total', private.fcfa_text(14000), 'livraison', private.fcfa_text(1000),
                                     'total', private.fcfa_text(15000), 'paye', private.fcfa_text(0), 'reste_a_payer', private.fcfa_text(15000),
                                     'articles', '[[articles]]'),
      'articles', jsonb_build_array(
        jsonb_build_object('article', 'T-shirt Burkina Fière', 'variante', 'Noir · M', 'quantite', 2, 'prix', private.fcfa_text(8000)),
        jsonb_build_object('article', 'T-shirt Ouaga Vibes', 'variante', 'Blanc · L', 'quantite', 1, 'prix', private.fcfa_text(6000))));
  end if;
  v_ctx := jsonb_set(v_ctx, '{commande,etape_precedente}', '"Reçue"');
  select * into p from public.payments order by received_at desc limit 1;
  v_ctx := v_ctx || jsonb_build_object(
    'boutique', private.ctx_shop(),
    'action', private.ctx_action('Le client a changé de taille'),
    'paiement', case when p.id is not null then private.ctx_payment(p)
                     else jsonb_build_object('montant', private.fcfa_text(15000), 'moyen', 'Orange Money', 'reference', 'OM241217.0941',
                                             'recu', 'R-000042') end,
    'avis', jsonb_build_object('note', '5', 'commentaire', 'Très beau tissu, taille conforme.', 'article', 'T-shirt Burkina Fière'),
    'retour', jsonb_build_object('motif', 'Taille trop petite', 'souhait', 'Échange', 'precisions', 'Je voudrais la taille L.'),
    'stock', jsonb_build_object('article', 'T-shirt Burkina Fière', 'disponible', '3', 'seuil', '5', 'en_stock', '5', 'reserve', '2'),
    'caisse', jsonb_build_object('membre', 'Kaboré Issa', 'montant', private.fcfa_text(25000), 'reste_detenu', private.fcfa_text(0),
                                 'note', 'Fin de journée'),
    'promo', jsonb_build_object('code', 'TABASKI25', 'remise', private.fcfa_text(1500)));
  return v_ctx;
end;
$$;
revoke all on function private.ctx_sample(text) from public, anon, authenticated;

create or replace function public.admin_email_templates_list()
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
    'footer', (select value #>> '{}' from public.app_settings where key = 'admin_email.footer'),
    'templates', (select jsonb_agg(jsonb_build_object(
        'event', c.code, 'label', c.label, 'group', c.grp,
        'subject', coalesce(t.subject, d.subject), 'body', coalesce(t.body, d.body), 'show_button', coalesce(t.show_button, true),
        'modified', t.event is not null, 'default_subject', d.subject, 'default_body', d.body,
        'tags', (select jsonb_agg(jsonb_build_object('tag', g.tag, 'family', g.family, 'label', g.label))
                 from private.admin_email_tags() g where g.family = any(private.admin_email_families(c.code))))
      order by c.n)
      from private.admin_email_catalog() with ordinality c(code, label, grp, n)
      cross join lateral private.admin_email_default(c.code) d
      left join public.admin_email_templates t on t.event = c.code));
end;
$$;
revoke all on function public.admin_email_templates_list() from public, anon;
grant execute on function public.admin_email_templates_list() to authenticated;

-- Aperçu d'un modèle (même non enregistré) avec le contexte d'exemple ; valeurs de chaque balise pour le menu.
create or replace function public.admin_email_preview(p_event text, p_subject text, p_body text, p_footer text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ctx jsonb;
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  v_ctx := private.ctx_sample(p_event);
  return jsonb_build_object(
    'subject', private.render_tags(coalesce(p_subject, ''), v_ctx),
    'body', private.render_tags(coalesce(p_body, ''), v_ctx, true),
    'footer', private.render_tags(coalesce(p_footer, (select value #>> '{}' from public.app_settings where key = 'admin_email.footer'), ''), v_ctx),
    'articles', v_ctx -> 'articles',
    'values', (select jsonb_object_agg(g.tag, coalesce(nullif(v_ctx -> split_part(g.tag, '.', 1) ->> split_part(g.tag, '.', 2), ''), '—'))
               from private.admin_email_tags() g where g.family = any(private.admin_email_families(p_event))));
end;
$$;
revoke all on function public.admin_email_preview(text, text, text, text) from public, anon;
grant execute on function public.admin_email_preview(text, text, text, text) to authenticated;

create or replace function public.admin_email_template_save(p_event text, p_subject text, p_body text, p_show_button boolean default true)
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
  if not exists (select 1 from private.admin_email_catalog() where code = p_event) then
    raise exception 'Action inconnue.' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_subject, ''))) not between 1 and 150 then
    raise exception 'Objet : 1 à 150 caractères.' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_body, ''))) not between 1 and 5000 then
    raise exception 'Texte : 1 à 5 000 caractères.' using errcode = '22023';
  end if;
  v_bad := coalesce(private.bad_tag(p_event, p_subject), private.bad_tag(p_event, p_body));
  if v_bad is not null then
    raise exception '{{%}} n''existe pas pour « % ».', v_bad, (select label from private.admin_email_catalog() where code = p_event)
      using errcode = '22023';
  end if;
  insert into public.admin_email_templates (event, subject, body, show_button, updated_by, updated_at)
  values (p_event, btrim(p_subject), btrim(p_body), coalesce(p_show_button, true), auth.uid(), now())
  on conflict (event) do update set subject = excluded.subject, body = excluded.body, show_button = excluded.show_button,
                                    updated_by = excluded.updated_by, updated_at = now();
end;
$$;
revoke all on function public.admin_email_template_save(text, text, text, boolean) from public, anon;
grant execute on function public.admin_email_template_save(text, text, text, boolean) to authenticated;

create or replace function public.admin_email_template_reset(p_event text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  delete from public.admin_email_templates where event = p_event;
end;
$$;
revoke all on function public.admin_email_template_reset(text) from public, anon;
grant execute on function public.admin_email_template_reset(text) to authenticated;

create or replace function public.admin_email_footer_save(p_footer text)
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
  where m[1] not in (select t.tag from private.admin_email_tags() t where t.family = 'boutique') limit 1;
  if v_bad is not null then
    raise exception '{{%}} n''existe pas dans le pied de page (informations de la boutique seulement).', v_bad using errcode = '22023';
  end if;
  update public.app_settings set value = to_jsonb(coalesce(btrim(p_footer), '')) where key = 'admin_email.footer';
end;
$$;
revoke all on function public.admin_email_footer_save(text) from public, anon;
grant execute on function public.admin_email_footer_save(text) to authenticated;

-- Test d'un modèle : rendu avec le contexte d'exemple, envoyé même si l'action est décochée.
create or replace function public.admin_email_template_test(p_event text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if jsonb_array_length(coalesce((select value from public.app_settings where key = 'admin_email.recipients'), '[]')) = 0 then
    raise exception 'Ajoutez au moins une adresse et enregistrez.' using errcode = '22023';
  end if;
  perform private.admin_email_send(p_event, private.ctx_sample(p_event), true);
end;
$$;
revoke all on function public.admin_email_template_test(text) from public, anon;
grant execute on function public.admin_email_template_test(text) to authenticated;
