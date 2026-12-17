-- Lot P2-A (D99 ; maquettes P2A validées le 17/12/2026 à 15:35 : « je valide les maquettes »).
-- C14 : notes de l'équipe sur un client (visibles de l'équipe seulement, jamais du client), rappelées dans la fiche
--       commande pour la personne qui prépare.
-- C11 : réponse publique de la boutique sous un avis (une par avis), client prévenu (notification ; e-mail « Réponse à
--       votre avis » coupé par défaut, activable dans Paramètres › E-mails aux clients).

-- -----------------------------------------------------------------------------
-- 1. Notes de l'équipe sur un client
-- -----------------------------------------------------------------------------
create table public.customer_notes (
  id          uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.profiles (id) on delete cascade,
  author_id   uuid references auth.users (id) on delete set null,
  body        text not null check (char_length(btrim(body)) between 1 and 500),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index customer_notes_customer_idx on public.customer_notes (customer_id, created_at desc);
comment on table public.customer_notes is 'Notes de l''équipe sur un client (C14) : jamais visibles du client.';
alter table public.customer_notes enable row level security;
create policy "notes client : lecture équipe" on public.customer_notes for select to authenticated
  using (private.has_permission('customers.read') or private.has_permission('orders.read'));
create trigger customer_notes_audit after insert or update or delete on public.customer_notes
  for each row execute function private.audit_row();
create trigger customer_notes_updated_at before update on public.customer_notes
  for each row execute function private.set_updated_at();

create or replace function private.customer_notes_json(p_customer uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', n.id, 'body', n.body, 'created_at', n.created_at, 'updated_at', n.updated_at,
           'author_id', n.author_id,
           'author', coalesce(nullif(private.person_name(n.author_id), ''), 'Membre supprimé'),
           'role', (select r.name from public.user_roles ur join public.roles r on r.id = ur.role_id
                    where ur.user_id = n.author_id order by r.name limit 1),
           'can_edit', n.author_id = auth.uid() or private.has_permission('roles.manage'))
         order by n.created_at desc), '[]')
  from public.customer_notes n where n.customer_id = p_customer;
$$;
revoke all on function private.customer_notes_json(uuid) from public, anon, authenticated;

create or replace function public.admin_customer_notes(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (private.has_permission('customers.read') or private.has_permission('orders.read')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object('items', private.customer_notes_json(p_user_id),
                            'can_add', private.has_permission('customers.read'));
end;
$$;
revoke all on function public.admin_customer_notes(uuid) from public, anon;
grant execute on function public.admin_customer_notes(uuid) to authenticated;

-- Ajout (p_id null) ou modification (auteur ou administrateur).
create or replace function public.admin_customer_note_save(p_user_id uuid, p_body text, p_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_body text := btrim(coalesce(p_body, ''));
  n public.customer_notes;
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if char_length(v_body) not between 1 and 500 then
    raise exception 'Note : 1 à 500 caractères.' using errcode = '22023';
  end if;
  if p_id is null then
    if not exists (select 1 from public.profiles where id = p_user_id) then
      raise exception 'Client introuvable.' using errcode = 'P0002';
    end if;
    insert into public.customer_notes (customer_id, author_id, body) values (p_user_id, auth.uid(), v_body) returning * into n;
  else
    select * into n from public.customer_notes where id = p_id and customer_id = p_user_id;
    if not found then
      raise exception 'Note introuvable.' using errcode = 'P0002';
    end if;
    if n.author_id is distinct from auth.uid() and not private.has_permission('roles.manage') then
      raise exception 'Seuls l''auteur de la note ou un administrateur peuvent la modifier.' using errcode = '42501';
    end if;
    update public.customer_notes set body = v_body where id = p_id returning * into n;
  end if;
  return private.customer_notes_json(p_user_id);
end;
$$;
revoke all on function public.admin_customer_note_save(uuid, text, uuid) from public, anon;
grant execute on function public.admin_customer_note_save(uuid, text, uuid) to authenticated;

create or replace function public.admin_customer_note_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.customer_notes;
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into n from public.customer_notes where id = p_id;
  if not found then
    raise exception 'Note introuvable.' using errcode = 'P0002';
  end if;
  if n.author_id is distinct from auth.uid() and not private.has_permission('roles.manage') then
    raise exception 'Seuls l''auteur de la note ou un administrateur peuvent la supprimer.' using errcode = '42501';
  end if;
  delete from public.customer_notes where id = p_id;
end;
$$;
revoke all on function public.admin_customer_note_delete(uuid) from public, anon;
grant execute on function public.admin_customer_note_delete(uuid) to authenticated;

-- Fiche client : nombre de notes (pastille « 2 notes »).
alter function public.admin_get_customer(uuid) rename to admin_get_customer_p2a;
alter function public.admin_get_customer_p2a(uuid) set schema private;
revoke all on function private.admin_get_customer_p2a(uuid) from public, anon, authenticated;
create or replace function public.admin_get_customer(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return private.admin_get_customer_p2a(p_user_id)
    || jsonb_build_object('notes_count', (select count(*) from public.customer_notes where customer_id = p_user_id));
end;
$$;
revoke all on function public.admin_get_customer(uuid) from public, anon;
grant execute on function public.admin_get_customer(uuid) to authenticated;

-- Fiche commande : la dernière note sur le client et leur nombre (maquettes P2A-W-Client, P2A-M-Commande).
create or replace function public.admin_get_order(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return private.admin_get_order_fi(p_order_id) || coalesce(private.order_loyalty(p_order_id), '{}')
    || (select jsonb_build_object('loyalty_balance', case when o.owner_id is not null then private.loyalty_balance(o.owner_id) end,
                                  'loyalty_config', private.loyalty_cfg(),
                                  -- Prix d'une unité de chaque couleur · taille (bloc points de la modification).
                                  'loyalty_units', coalesce((select jsonb_object_agg(v.variant_id, u.unit)
                                                             from (select distinct l.variant_id from public.order_item_lines l
                                                                   join public.order_items i on i.id = l.order_item_id
                                                                   where i.order_id = o.id) v
                                                             cross join lateral private.order_unit_price(o.id, v.variant_id) u), '{}'),
                                  'customer_notes', jsonb_build_object(
                                    'count', (select count(*) from public.customer_notes n where n.customer_id = o.owner_id),
                                    'last', (select jsonb_build_object('body', n.body, 'created_at', n.created_at,
                                                                       'author', coalesce(nullif(private.person_name(n.author_id), ''), 'Membre supprimé'))
                                             from public.customer_notes n where n.customer_id = o.owner_id
                                             order by n.created_at desc limit 1)))
        from public.orders o where o.id = p_order_id);
end;
$$;

-- -----------------------------------------------------------------------------
-- 2. Réponse de la boutique sous un avis
-- -----------------------------------------------------------------------------
alter table public.product_reviews
  add column reply text check (reply is null or char_length(btrim(reply)) between 1 and 500),
  add column replied_at timestamptz,
  add column replied_by uuid references auth.users (id) on delete set null;
create trigger product_reviews_reply_audit after update of reply on public.product_reviews
  for each row when (old.reply is distinct from new.reply) execute function private.audit_row();

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description)
values ('review.replied', 'account', 'client', 'La boutique a répondu à votre avis', '« {{article}} » : {{reponse}}',
        'La boutique a répondu à votre avis.', 'Client : réponse de la boutique à son avis (C11)')
on conflict (code) do nothing;

-- p_reply vide : réponse supprimée. Le client est prévenu à la première réponse seulement.
create or replace function public.admin_review_reply(p_review_id uuid, p_reply text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reply text := nullif(btrim(coalesce(p_reply, '')), '');
  r public.product_reviews;
  v_first boolean;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_reply is not null and char_length(v_reply) > 500 then
    raise exception 'Réponse : 500 caractères au plus.' using errcode = '22023';
  end if;
  select * into r from public.product_reviews where id = p_review_id for update;
  if not found then
    raise exception 'Avis introuvable.' using errcode = 'P0002';
  end if;
  v_first := r.reply is null and v_reply is not null;
  update public.product_reviews
     set reply = v_reply,
         replied_at = case when v_reply is null then null else now() end,
         replied_by = case when v_reply is null then null else auth.uid() end
   where id = p_review_id
  returning * into r;
  if v_first and r.status = 'visible' then
    perform private.notify(r.user_id, 'review.replied',
      jsonb_build_object('article', (select name from public.products where id = r.product_id), 'reponse', left(v_reply, 120),
                         'note', r.rating::text, 'commentaire', coalesce(r.comment, ''), 'reponse_complete', v_reply),
      jsonb_build_object('route', '/boutique/produit/' || r.product_id, 'product_id', r.product_id));
  end if;
  return jsonb_build_object('id', r.id, 'reply', r.reply, 'replied_at', r.replied_at);
end;
$$;
revoke all on function public.admin_review_reply(uuid, text) from public, anon;
grant execute on function public.admin_review_reply(uuid, text) to authenticated;

-- Liste publique : réponse sous l'avis (un avis masqué n'apparaît pas, sa réponse non plus).
create or replace function public.product_reviews_list(p_product_id uuid, p_limit integer default 20, p_offset integer default 0)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'average', (select round(avg(rating), 1) from public.product_reviews
                where product_id = p_product_id and status = 'visible'),
    'count', (select count(*) from public.product_reviews where product_id = p_product_id and status = 'visible'),
    'distribution', (select coalesce(jsonb_object_agg(rating, n), '{}') from (
                       select rating, count(*) as n from public.product_reviews
                       where product_id = p_product_id and status = 'visible' group by rating) d),
    'items', (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
      select r.id, r.rating, r.comment, r.created_at, private.review_author(r.user_id) as author,
             (select string_agg(concat_ws(' · ', nullif(l.size, ''), nullif(l.color_name, '')), ', ')
              from public.order_item_lines l where l.order_item_id = r.order_item_id) as variant,
             r.reply, r.replied_at
      from public.product_reviews r
      where r.product_id = p_product_id and r.status = 'visible'
      order by r.created_at desc
      limit least(greatest(coalesce(p_limit, 20), 1), 50) offset greatest(coalesce(p_offset, 0), 0)) x)
  )
  where private.product_is_public(p_product_id);
$$;

-- Console : réponse et filtres « Sans réponse » / « Avec réponse » (p_status : visible, hidden, unanswered, answered).
create or replace function public.admin_list_reviews(p_status text default null, p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_contact boolean := private.has_permission('customers.read');
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select r.id, r.rating, r.comment, r.status, r.hidden_reason, r.created_at, r.product_id,
           r.reply, r.replied_at,
           p.name as product_name, private.review_author(r.user_id) as author, o.number as order_number,
           private.product_thumb(r.product_id) as thumb,
           jsonb_build_object(
             'id', r.user_id,
             'name', private.person_name(r.user_id),
             'since', pr.created_at,
             'city', (select a.city from public.addresses a where a.user_id = r.user_id order by a.is_default desc limit 1),
             'whatsapp', case when v_contact then pr.whatsapp_e164 end,
             'can_open', v_contact,
             'stats', private.customer_stats(r.user_id),
             'reviews_count', (select count(*) from public.product_reviews x where x.user_id = r.user_id)) as customer,
           jsonb_build_object(
             'id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment,
             'created_at', o.created_at, 'total_fcfa', o.total_fcfa, 'city', o.address ->> 'city',
             'paid_fcfa', private.order_paid(o.id),
             'pay_method', (select pa.method::text from public.payments pa where pa.order_id = o.id and pa.voided_at is null
                            order by pa.received_at desc limit 1),
             'articles', (select coalesce(sum(q.quantity), 0) from public.order_items q where q.order_id = o.id),
             'thumbs', (select coalesce(jsonb_agg(t.path), '[]') from (
                          select private.product_thumb(q.product_id) as path from public.order_items q
                          where q.order_id = o.id order by q.position limit 3) t where t.path is not null),
             'can_open', private.has_permission('orders.read')) as "order"
    from public.product_reviews r
    join public.products p on p.id = r.product_id
    join public.order_items i on i.id = r.order_item_id
    join public.orders o on o.id = i.order_id
    left join public.profiles pr on pr.id = r.user_id
    where p_status is null
       or (p_status in ('visible', 'hidden') and r.status = p_status)
       or (p_status = 'unanswered' and r.reply is null and r.status = 'visible')
       or (p_status = 'answered' and r.reply is not null)
    order by r.created_at desc
    limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x);
end;
$$;

-- -----------------------------------------------------------------------------
-- 3. E-mail « Réponse à votre avis » (coupé par défaut) et journal
-- -----------------------------------------------------------------------------
update public.app_settings set value = jsonb_build_object('review.replied', false) || coalesce(value, '{}')
 where key = 'client_email.events';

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
    ('review.replied', 'Réponse à votre avis', 'orders'),
    ('loyalty.earned', 'Points gagnés', 'promotions'),
    ('loyalty.expiring', 'Points qui vont expirer', 'promotions'),
    ('alert.back_in_stock', 'De retour en stock', 'promotions'),
    ('alert.price_drop', 'Baisse de prix', 'promotions'),
    ('promo.announcement', 'Annonces de la boutique', 'promotions');
$$;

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
    when 'review.replied' then 'review.replied'
    when 'loyalty.earned' then 'loyalty.earned'
    when 'loyalty.expiring' then 'loyalty.expiring'
    when 'alert.back_in_stock' then 'alert.back_in_stock'
    when 'alert.price_drop' then 'alert.price_drop'
    when 'promo.announcement' then 'promo.announcement'
  end;
$$;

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
    ('avis.note', 'avis', 'Note donnée'), ('avis.commentaire', 'avis', 'Commentaire du client'),
    ('reponse.sujet', 'reponse', 'Demande'), ('reponse.decision', 'reponse', 'Décision'),
    ('reponse.motif', 'reponse', 'Motif ou message de la boutique'),
    ('boutique.nom', 'boutique', 'Nom'), ('boutique.telephone', 'boutique', 'Téléphone'),
    ('boutique.whatsapp', 'boutique', 'WhatsApp'), ('boutique.adresse', 'boutique', 'Adresse'),
    ('boutique.ville', 'boutique', 'Ville'), ('boutique.lien_application', 'boutique', 'Lien de l''application');
$$;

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
    when 'review.replied' then '{client,article,avis,reponse,boutique}'
    when 'loyalty.earned' then '{client,commande,fidelite,boutique}'
    when 'loyalty.expiring' then '{client,fidelite,boutique}'
    when 'alert.back_in_stock' then '{client,article,boutique}'
    when 'alert.price_drop' then '{client,article,boutique}'
    when 'promo.announcement' then '{client,annonce,article,boutique}'
    else '{client,commande,reponse,boutique}' end::text[];
$$;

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
    ('review.replied', 'La boutique a répondu à votre avis',
     E'Bonjour {{client.prenom}},\nMerci pour votre avis sur « {{article.nom}} ». La boutique vous a répondu :\n\n« {{reponse.motif}} »'),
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

-- Contexte : réponse complète et avis (notification review.replied). L'expéditeur, l'aperçu et l'essai appellent
-- private.client_email_ctx et private.client_email_sample : ces noms deviennent des enveloppes des versions de base.
alter function private.client_email_ctx(private.client_email_outbox) rename to client_email_ctx_base;
alter function private.client_email_sample(text) rename to client_email_sample_base;
create or replace function private.client_email_ctx(r private.client_email_outbox)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when r.event = 'review.replied' then
    private.client_email_ctx_base(r)
    || jsonb_build_object('avis', jsonb_build_object('note', r.vars ->> 'note', 'commentaire', r.vars ->> 'commentaire'),
                          'reponse', jsonb_build_object('motif', coalesce(r.vars ->> 'reponse_complete', r.vars ->> 'reponse')))
  else private.client_email_ctx_base(r) end;
$$;
revoke all on function private.client_email_ctx(private.client_email_outbox) from public, anon, authenticated;

-- Exemple de l'aperçu : avis.
create or replace function private.client_email_sample(p_event text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select private.client_email_sample_base(p_event)
    || jsonb_build_object('avis', jsonb_build_object('note', '3', 'commentaire', 'Beau tissu, mais livré avec deux jours de retard.'))
    || case when p_event = 'review.replied'
            then jsonb_build_object('reponse', jsonb_build_object('motif', 'Merci ! Désolés pour le délai : la livraison a été retardée par la pluie.'))
            else '{}'::jsonb end;
$$;
revoke all on function private.client_email_sample(text) from public, anon, authenticated;

create or replace function private.audit_entity_label(p_entity text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_entity
    when 'public.orders' then 'Commandes'
    when 'public.payments' then 'Paiements'
    when 'public.payment_proofs' then 'Captures de paiement'
    when 'public.cash_handovers' then 'Remises de caisse'
    when 'public.products' then 'Articles'
    when 'public.product_variants' then 'Couleurs et tailles'
    when 'public.product_media' then 'Photos'
    when 'public.product_stock' then 'Stock'
    when 'public.stock_levels' then 'Stock'
    when 'public.categories' then 'Catégories'
    when 'public.promotions' then 'Promotions'
    when 'public.promo_codes' then 'Codes promo'
    when 'public.announcements' then 'Annonces'
    when 'public.home_banners' then 'Bannières'
    when 'public.size_guides' then 'Guides des tailles'
    when 'public.product_reviews' then 'Avis'
    when 'public.return_requests' then 'Retours'
    when 'public.change_requests' then 'Demandes de modification'
    when 'public.app_settings' then 'Paramètres'
    when 'public.notification_templates' then 'Modèles de notification'
    when 'public.profiles' then 'Comptes'
    when 'public.user_roles' then 'Rôles des membres'
    when 'public.roles' then 'Rôles'
    when 'public.role_permissions' then 'Permissions des rôles'
    when 'public.loyalty_ledger' then 'Points de fidélité'
    when 'public.admin_email_templates' then 'Modèles d''e-mails'
    when 'public.client_email_templates' then 'Modèles d''e-mails clients'
    when 'public.customer_notes' then 'Notes sur les clients'
    else replace(p_entity, 'public.', '')
  end;
$$;
