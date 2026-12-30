-- Lot 3 (B101) : console plus belle. Accueil (détail de « À traiter »), fenêtre d'une boutique et d'un client,
-- annonces programmées avec page ouverte, journal des opérations en phrases lisibles.

-- 1. Journal : libellés des champs, des réglages et phrases -----------------------------------------------------
create or replace function private.audit_field_label(p_field text)
returns text language sql immutable set search_path = '' as $$
  select case p_field
    when 'name' then 'nom' when 'title' then 'titre' when 'title_tpl' then 'titre' when 'body_tpl' then 'message' when 'body' then 'texte'
    when 'push_body_tpl' then 'texte de l''écran verrouillé' when 'message' then 'message' when 'description' then 'description'
    when 'price_fcfa' then 'prix' when 'promo_price_fcfa' then 'prix promo' when 'promo_starts_at' then 'début de la promo'
    when 'promo_ends_at' then 'fin de la promo' when 'amount_fcfa' then 'montant' when 'total_fcfa' then 'total'
    when 'items_total_fcfa' then 'total des articles' when 'delivery_fee_fcfa' then 'frais de livraison' when 'discount_fcfa' then 'remise'
    when 'unit_cost_fcfa' then 'prix d''achat' when 'cost_fcfa' then 'coût' when 'min_order_fcfa' then 'commande minimum' when 'on_hand' then 'stock'
    when 'reserved' then 'réservés' when 'reorder_threshold' then 'seuil d''alerte' when 'quantity' then 'quantité' when 'status' then 'état'
    when 'active' then 'actif' when 'position' then 'ordre' when 'choices' then 'choix' when 'features' then 'caractéristiques'
    when 'sku' then 'référence' when 'reference' then 'référence' when 'label' then 'libellé' when 'size' then 'taille' when 'color_name' then 'couleur'
    when 'availability' then 'disponibilité' when 'hidden_by_shop' then 'masqué par la boutique' when 'withdrawn_reason' then 'motif du retrait'
    when 'withdrawn_at' then 'retiré de la vente le' when 'published_at' then 'mis en ligne le' when 'archived_at' then 'archivé le'
    when 'cod_enabled' then 'paiement à la livraison' when 'pickup_enabled' then 'retrait sur place' when 'return_days' then 'délai de retour (jours)'
    when 'city' then 'ville' when 'district' then 'quartier' when 'verified_at' then 'vérifiée le' when 'banner_path' then 'bannière'
    when 'logo_path' then 'logo' when 'image_path' then 'image' when 'avatar_path' then 'photo' when 'photo_path' then 'photo' when 'proof_path' then 'justificatif'
    when 'method' then 'moyen' when 'phone' then 'téléphone' when 'holder' then 'titulaire' when 'contact_phone' then 'téléphone'
    when 'whatsapp_e164' then 'WhatsApp' when 'contact_email' then 'e-mail' when 'first_name' then 'prénom' when 'last_name' then 'nom'
    when 'reason' then 'motif' when 'reject_reason' then 'motif du refus' when 'void_reason' then 'motif de l''annulation' when 'hidden_reason' then 'motif'
    when 'cancel_reason' then 'motif de l''annulation' when 'note' then 'note' when 'staff_note' then 'note de l''équipe' when 'comment' then 'commentaire'
    when 'reply' then 'réponse' when 'rating' then 'note' when 'starts_at' then 'début' when 'ends_at' then 'fin' when 'ended_at' then 'terminée le'
    when 'value' then 'valeur' when 'code' then 'code' when 'kind' then 'type' when 'max_uses' then 'nombre d''utilisations' when 'audience' then 'public'
    when 'recipients' then 'destinataires' when 'scheduled_at' then 'programmée pour' when 'sent_at' then 'envoyée le' when 'delivery_date' then 'date de livraison'
    when 'fulfillment' then 'remise' when 'address' then 'adresse' when 'points' then 'points' when 'subject' then 'objet' when 'show_button' then 'bouton affiché'
    when 'number' then 'numéro' when 'spent_on' then 'date de la dépense' when 'refund_fcfa' then 'remboursement' when 'subtitle' then 'sous-titre'
    when 'decided_at' then 'décidé le' when 'requested_at' then 'demandé le' when 'taken_at' then 'ouvert le' when 'received_at' then 'reçu le'
    when 'voided_at' then 'annulé le' when 'due_at' then 'à envoyer avant' when 'free_shipping' then 'livraison offerte' when 'columns' then 'colonnes'
    when 'rows' then 'lignes' when 'seller_type' then 'type de vendeur' when 'commission_rate' then 'commission (%)' when 'general_rate' then 'taux général (%)'
    when 'carrier' then 'qui livre' when 'pending' then 'en attente' when 'terms_version' then 'version des conditions'
    when 'terms_accepted_at' then 'conditions acceptées le' when 'profile_completed_at' then 'profil complété le' when 'debt' then 'somme due'
    when 'category_id' then 'catégorie' when 'brand_id' then 'marque' when 'courier_id' then 'livreur' when 'pay_first' then 'paiement à la commande'
  end;
$$;

create or replace function private.audit_setting_label(p_key text)
returns text language sql immutable set search_path = '' as $$
  select coalesce(case p_key
    when 'address.cities' then 'Villes desservies' when 'announcements.weekly_max' then 'Annonces par semaine' when 'app.home_sections' then 'Accueil de l''application'
    when 'catalog.color_palette' then 'Palette de couleurs' when 'catalog.sizes' then 'Tailles proposées' when 'customers.loyal_min_orders' then 'Client fidèle à partir de'
    when 'customers.relaunch_days' then 'Client à relancer après (jours)' when 'delivery.city_carriers' then 'Qui livre, ville par ville' when 'delivery.city_fees' then 'Frais de livraison par ville'
    when 'delivery.default_carrier' then 'Qui livre par défaut' when 'delivery.default_fee' then 'Frais de livraison par défaut' when 'delivery.default_lead_hours' then 'Délai de livraison des autres villes (h)'
    when 'delivery.fee_to_carrier' then 'Frais de livraison au livreur' when 'delivery.lead_hours' then 'Délais de livraison par ville' when 'email.daily_limit' then 'E-mails par jour'
    when 'help.faq' then 'Questions fréquentes' when 'home.guarantees' then 'Garanties de l''accueil' when 'legal.terms_version' then 'Version des conditions' when 'loyalty.config' then 'Fidélité'
    when 'marketplace.badge_enabled' then 'Vérification des boutiques' when 'marketplace.banners_enabled' then 'Bannières des boutiques' when 'marketplace.banners_verified_only' then 'Bannières réservées aux boutiques vérifiées'
    when 'marketplace.blocked_words' then 'Mots interdits' when 'marketplace.brand_auto' then 'Marques acceptées sans contrôle' when 'marketplace.brand_pending_max' then 'Marques en attente par boutique'
    when 'marketplace.brand_proposals' then 'Marques proposées par les vendeurs' when 'marketplace.max_photos' then 'Photos par article' when 'marketplace.max_products' then 'Articles par boutique'
    when 'marketplace.open_enabled' then 'Ouverture de boutiques' when 'marketplace.pickup_enabled' then 'Retrait chez le vendeur' when 'marketplace.reports_daily_max' then 'Signalements par jour'
    when 'marketplace.reports_enabled' then 'Signalements' when 'marketplace.return_days_max' then 'Délai de retour maximum (jours)' when 'marketplace.review_replies' then 'Réponses des vendeurs aux avis'
    when 'marketplace.staff_edits_products' then 'L''équipe modifie les articles des vendeurs' when 'marketplace.document_minutes' then 'Ouverture d''une pièce (minutes)' when 'notifications.channels' then 'Canaux de notification'
    when 'orders.change_request_statuses' then 'Demandes de modification' when 'orders.client_cancel_statuses' then 'Annulation par le client' when 'orders.delivery_enabled' then 'Livraison'
    when 'orders.limit_qty_to_stock' then 'Quantité limitée au stock' when 'orders.max_qty_per_item' then 'Quantité maximum par article' when 'orders.min_quantity' then 'Quantité minimum'
    when 'orders.number_digits' then 'Numéro de commande' when 'orders.number_prefix' then 'Numéro de commande' when 'orders.pickup_enabled' then 'Retrait en boutique' when 'orders.pickup_place' then 'Lieu de retrait'
    when 'orders.quick_messages' then 'Messages rapides' when 'orders.receipt_remind_again_hours' then 'Second rappel « J''ai bien reçu » (h)' when 'orders.receipt_remind_hours' then 'Rappel « J''ai bien reçu » (h)'
    when 'orders.receipt_reminder' then 'Rappel « J''ai bien reçu »' when 'orders.seller_alert_hours' then 'Alerte si une boutique ne confirme pas (h)' when 'orders.seller_auto_cancel' then 'Annulation si une boutique ne répond pas'
    when 'orders.seller_remind_hours' then 'Rappel à la boutique (h)' when 'payments.cod_default' then 'Paiement à la livraison des nouvelles boutiques' when 'payments.mobile_money' then 'Comptes mobile money'
    when 'payments.proofs_enabled' then 'Captures de paiement' when 'payouts.debt_block' then 'Blocage pour somme due' when 'payouts.debt_limit' then 'Limite de la somme due (F)' when 'payouts.debt_reopen' then 'Réouverture après règlement'
    when 'payouts.debt_warn_percent' then 'Alerte de la somme due (%)' when 'payouts.delay_hours' then 'Délai des retraits (h)' when 'payouts.identity_required' then 'Pièce exigée pour un retrait'
    when 'payouts.min_amount' then 'Retrait minimum (F)' when 'payouts.release_on_confirm' then 'Argent libéré dès la confirmation' when 'product.image_download' then 'Téléchargement des images'
    when 'product.low_stock_note' then '« Plus que N en stock »' when 'product.reassurance' then 'Textes rassurants' when 'promo.blink' then 'Promo qui clignote' when 'returns.client_pays' then 'Le client paie le retour'
    when 'returns.conditions' then 'Conditions de retour' when 'returns.contest_days' then 'Contestation d''un retour (jours)' when 'returns.enabled' then 'Retours' when 'returns.no_delay' then 'Argent sans délai'
    when 'returns.remind_hours' then 'Rappel d''un retour (h)' when 'returns.seller_hours' then 'Réponse du vendeur à un retour (h)' when 'returns.window_days' then 'Délai de retour (jours)'
    when 'share.app_url' then 'Lien de l''application' when 'share.message' then 'Message de partage' when 'shop.discount_as_amount' then 'Affichage des promotions' when 'shop.identity' then 'Identité de BurkiBuy'
    when 'shop.sales_badge_cards' then '« N vendus » sur les cartes' when 'shop.sales_badge_min' then '« N vendus » à partir de' when 'shop.sales_badge_product' then '« N vendus » sur la fiche'
    when 'site.budget_price' then 'Petit budget (F)' when 'site.empty_types' then 'Catégories vides' when 'site.flash_days' then 'Promo : jours avant la fin' when 'site.hero_banners' then 'Bannières de l''accueil'
    when 'site.page_size' then 'Articles par page' when 'site.rayon_blocks' then 'Blocs de catégories' when 'site.sections' then 'Accueil du site' when 'site.android_app' then 'Lien vers l''application'
    when 'support.whatsapp_e164' then 'WhatsApp de BurkiBuy' when 'team.invitation_days' then 'Validité d''une invitation (jours)' when 'team.invitation_email' then 'E-mail d''invitation' when 'team.invitation_message' then 'Message d''invitation'
  end, case split_part(p_key, '.', 1) when 'admin_email' then 'E-mails à l''administrateur' when 'client_email' then 'E-mails aux clients' when 'stats' then 'Alertes des statistiques'
    when 'orders' then 'Commandes' when 'payments' then 'Paiements' when 'payouts' then 'Retraits' when 'marketplace' then 'Place de marché' when 'site' then 'Site' when 'loyalty' then 'Fidélité'
    when 'delivery' then 'Livraison' when 'returns' then 'Retours' when 'push' then 'Notifications' else 'Réglage' end);
$$;

create or replace function private.audit_value(p_field text, p_value jsonb)
returns text language sql stable set search_path = '' as $$
  select case
    when p_value is null or p_value = 'null'::jsonb or p_value = '""'::jsonb then 'vide'
    when p_field = 'category_id' then coalesce((select name from public.categories where id::text = p_value #>> '{}'), 'une catégorie')
    when p_field = 'brand_id' then coalesce((select name from public.brands where id::text = p_value #>> '{}'), 'une marque')
    when p_field = 'courier_id' then coalesce(private.person_name((p_value #>> '{}')::uuid), 'un livreur')
    when p_field like '%\_path' then 'une image'
    when jsonb_typeof(p_value) = 'boolean' then case when p_value = 'true'::jsonb then 'oui' else 'non' end
    when jsonb_typeof(p_value) = 'number' and (p_field like '%\_fcfa' or p_field = 'debt') then replace(to_char((p_value #>> '{}')::numeric, 'FM999,999,999'), ',', ' ') || ' F'
    when jsonb_typeof(p_value) in ('object', 'array') then 'nouvelle liste'
    when p_field like '%\_at' and p_value #>> '{}' ~ '^\d{4}-\d\d-\d\d[T ]' then to_char((p_value #>> '{}')::timestamptz at time zone 'Africa/Ouagadougou', 'DD/MM/YYYY "à" HH24:MI')
    when p_field in ('spent_on', 'delivery_date') then to_char((p_value #>> '{}')::date, 'DD/MM/YYYY')
    when p_field in ('status', 'availability', 'method', 'fulfillment', 'carrier', 'audience', 'seller_type', 'kind') then case p_value #>> '{}'
      when 'published' then 'en ligne' when 'draft' then 'brouillon' when 'archived' then 'archivé' when 'open' then 'ouverte' when 'suspended' then 'suspendu'
      when 'closed' then 'terminé' when 'active' then 'actif' when 'visible' then 'visible' when 'hidden' then 'masqué' when 'pending' then 'en attente'
      when 'accepted' then 'accepté' when 'validated' then 'validé' when 'rejected' then 'refusé' when 'refused' then 'refusé' when 'requested' then 'demandé'
      when 'paid' then 'envoyé' when 'cancelled' then 'annulé' when 'available' then 'disponible' when 'unavailable' then 'indisponible' when 'orange_money' then 'Orange Money'
      when 'moov_money' then 'Moov Money' when 'mobile_money' then 'mobile money' when 'cash' then 'espèces' when 'other' then 'autre' when 'delivery' then 'livraison'
      when 'pickup' then 'retrait' when 'seller' then 'la boutique' when 'platform' then 'BurkiBuy' when 'all' then 'tous les clients' when 'loyal' then 'clients fidèles'
      when 'favorites' then 'clients qui ont mis l''article en favori' when 'individual' then 'particulier' when 'company' then 'entreprise' when 'percent' then 'pourcentage'
      when 'amount' then 'montant' when 'received' then 'reçue' when 'approved' then 'confirmée' when 'production_preparation' then 'en préparation' when 'ready' then 'prête'
      when 'ready_for_pickup' then 'prête au retrait' when 'out_for_delivery' then 'en livraison' when 'delivered' then 'livrée' when 'collected' then 'retirée'
      when 'delivery_failed' then 'livraison échouée' when 'returned' then 'retournée' else p_value #>> '{}' end
    else case when char_length(p_value #>> '{}') > 90 then left(p_value #>> '{}', 87) || '…' else p_value #>> '{}' end
  end;
$$;

-- Une opération en clair : sens (couleur et icône), titre, détail, puis les champs lisibles.
create or replace function private.audit_line(a private.audit_logs)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  r jsonb := coalesce(a.after, a.before, '{}');
  b jsonb := coalesce(a.before, '{}');
  e text := replace(a.entity, 'public.', '');
  v_noun text;
  v_f boolean := false;
  v_tone text;
  v_title text;
  v_name text;
  v_extra text;
  v_rows jsonb := '[]';
  v_short text;
  v_new text := r ->> 'status';
  v_status_changed boolean := a.action = 'update' and b ->> 'status' is distinct from r ->> 'status';
begin
  select x.n, x.f into v_noun, v_f from (values
    ('orders', 'Commande', true), ('payments', 'Paiement', false), ('payment_proofs', 'Capture de paiement', true), ('cash_handovers', 'Remise de caisse', true),
    ('products', 'Article', false), ('product_variants', 'Choix d''un article', false), ('product_media', 'Photo d''un article', true), ('product_stock', 'Stock', false),
    ('product_costs', 'Prix d''achat', false), ('product_size_costs', 'Prix d''achat', false), ('categories', 'Catégorie', true), ('brands', 'Marque', true),
    ('promotions', 'Promotion', true), ('promo_codes', 'Code promo', false), ('announcements', 'Annonce', true), ('home_banners', 'Bannière', true),
    ('size_guides', 'Guide des tailles', false), ('product_reviews', 'Avis', false), ('review_photos', 'Photo d''un avis', true), ('return_requests', 'Retour', false),
    ('change_requests', 'Demande de modification', true), ('app_settings', 'Réglage', false), ('notification_templates', 'Message automatique', false),
    ('admin_email_templates', 'E-mail à l''administrateur', false), ('client_email_templates', 'E-mail au client', false), ('profiles', 'Compte', false),
    ('user_roles', 'Rôle d''un membre', false), ('roles', 'Rôle', false), ('role_permissions', 'Droit d''un rôle', false), ('shops', 'Boutique', true),
    ('shop_documents', 'Pièce d''un vendeur', true), ('shop_payouts', 'Retrait', false), ('shop_settlements', 'Règlement', false), ('shop_payout_accounts', 'Compte de retrait', false),
    ('expenses', 'Dépense', true), ('expense_categories', 'Type de dépense', false), ('stock_receipts', 'Entrée de stock', true), ('suppliers', 'Fournisseur', false),
    ('customer_notes', 'Note sur un client', true), ('loyalty_ledger', 'Points de fidélité', false), ('legal_documents', 'Texte juridique', false), ('pricing_rules', 'Ancien tarif', false),
    ('pricing_rule_sets', 'Ancien tarif', false)) x (k, n, f) where x.k = e;
  v_noun := coalesce(v_noun, 'Élément');
  v_f := coalesce(v_f, false);
  v_tone := case when e in ('payments', 'payment_proofs', 'cash_handovers', 'shop_payouts', 'shop_settlements', 'shop_payout_accounts', 'expenses') then 'money'
                 when e in ('user_roles', 'roles', 'role_permissions', 'shop_documents') then 'access'
                 when a.action = 'insert' then 'create' when a.action = 'delete' then 'delete' else 'update' end;
  v_title := v_noun || case a.action when 'insert' then case when e in ('product_media', 'product_variants', 'review_photos', 'customer_notes', 'suppliers') then ' ajouté' else ' créé' end when 'delete' then ' supprimé' else ' modifié' end || case when v_f then 'e' else '' end;

  -- De quoi il s'agit.
  v_name := case
    when e in ('product_variants', 'product_media', 'product_stock', 'product_costs', 'product_size_costs', 'product_reviews', 'stock_receipts')
      then concat_ws(', ', (select p.name from public.products p where p.id::text = r ->> 'product_id'), nullif(r ->> 'label', ''))
    when e in ('payments', 'payment_proofs', 'return_requests', 'change_requests') then (select o.number from public.orders o where o.id::text = r ->> 'order_id')
    when e in ('shop_payouts', 'shop_settlements', 'shop_payout_accounts')
      then concat_ws(', ', r ->> 'number', (select s.name from public.shops s where s.id::text = r ->> 'shop_id'))
    when e = 'shops' then coalesce((select s.name from public.shops s where s.id::text = a.entity_id), r ->> 'name', case when a.action = 'commission' then 'Toutes les boutiques' end)
    when e = 'shop_documents' then (select s.name from public.shops s where s.id::text = r ->> 'shop_id')
    when e = 'user_roles' then private.person_name((r ->> 'user_id')::uuid)
    when e = 'role_permissions' then (select x.name from public.roles x where x.id::text = r ->> 'role_id')
    when e = 'profiles' then private.person_name(a.entity_id::uuid)
    when e = 'customer_notes' then private.person_name((r ->> 'customer_id')::uuid)
    when e = 'loyalty_ledger' then private.person_name((r ->> 'user_id')::uuid)
    when e = 'app_settings' then private.audit_setting_label(a.entity_id)
    when e = 'notification_templates' then r ->> 'title_tpl'
    when e in ('admin_email_templates', 'client_email_templates') then r ->> 'subject'
    when e = 'expenses' then coalesce(nullif(r ->> 'note', ''), (select c.name from public.expense_categories c where c.id::text = r ->> 'category_id'))
    else coalesce(r ->> 'number', r ->> 'name', r ->> 'title', r ->> 'code') end;
  v_name := nullif(v_name, '');

  -- Champs lisibles (les champs techniques ne sont pas montrés).
  if a.action = 'update' then
    select coalesce(jsonb_agg(jsonb_build_object('label', case when e = 'app_settings' then private.audit_setting_label(a.entity_id) else l end,
             'before', private.audit_value(k, x -> 0), 'after', private.audit_value(k, x -> 1)) order by (k = 'status') desc, k), '[]')
      into v_rows from jsonb_each(private.audit_changes(a.before, a.after)) c (k, x), lateral (select private.audit_field_label(k) as l) f where l is not null;
  else
    select coalesce(jsonb_agg(jsonb_build_object('label', l, 'after', private.audit_value(k, x)) order by k), '[]')
      into v_rows from jsonb_each(r) c (k, x), lateral (select private.audit_field_label(k) as l) f
      where l is not null and x not in ('null'::jsonb, '[]'::jsonb, '{}'::jsonb, '""'::jsonb) and e <> 'app_settings';
  end if;
  select string_agg(case when e = 'app_settings' and z ->> 'before' = z ->> 'after' then 'nouvelle valeur'
                         when e = 'app_settings' then (z ->> 'before') || ', puis ' || (z ->> 'after')
                         when z ->> 'before' = z ->> 'after' then (z ->> 'label') || ' (nouvelle version)'
                         when z ->> 'before' = 'vide' then (z ->> 'label') || ' ' || (z ->> 'after')
                         else (z ->> 'label') || ' ' || (z ->> 'before') || ', puis ' || (z ->> 'after') end, ' ; ' order by o)
    into v_short from jsonb_array_elements(v_rows) with ordinality t (z, o) where o <= 2;

  -- Cas particuliers.
  if e = 'orders' then
    v_title := case when a.action = 'order.modified' then 'Commande modifiée' when v_status_changed then case v_new when 'approved' then 'Commande confirmée' when 'cancelled' then 'Commande annulée'
      when 'delivered' then 'Commande livrée' when 'collected' then 'Commande retirée' when 'closed' then 'Commande terminée' when 'returned' then 'Commande retournée'
      when 'out_for_delivery' then 'Commande en livraison' when 'ready' then 'Commande prête' when 'ready_for_pickup' then 'Commande prête au retrait'
      when 'production_preparation' then 'Commande en préparation' else v_title end else v_title end;
    if v_status_changed and v_new = 'cancelled' then v_tone := 'delete'; end if;
    if v_status_changed or a.action = 'insert' then v_extra := private.audit_value('total_fcfa', r -> 'total_fcfa'); end if;
  elsif e = 'products' and a.action = 'update' and b ->> 'withdrawn_at' is null and r ->> 'withdrawn_at' is not null then
    v_title := 'Article retiré de la vente'; v_tone := 'delete'; v_extra := 'motif : ' || (r ->> 'withdrawn_reason');
  elsif e = 'products' and v_status_changed then
    v_title := case v_new when 'published' then 'Article mis en ligne' when 'archived' then 'Article archivé' else 'Article mis en brouillon' end;
    v_extra := '';
  elsif e = 'products' and a.action = 'insert' then
    v_extra := (select s.name from public.shops s where s.id::text = r ->> 'shop_id');
  elsif e = 'shops' then
    v_title := case
      when a.action = 'commission' then 'Commission réglée' when a.action = 'cod' then 'Paiement à la livraison réglé' when a.action = 'carrier' then 'Livraison d''une boutique réglée'
      when a.action = 'debt_blocked' then 'Boutique bloquée' when a.action = 'debt_reopened' then 'Boutique débloquée' when a.action = 'badge_request' then 'Vérification demandée'
      when a.action = 'badge_approved' then 'Vérification accordée' when a.action = 'badge_rejected' then 'Vérification refusée' when a.action = 'banner_removed' then 'Bannière retirée'
      when v_status_changed then case v_new when 'suspended' then 'Boutique suspendue' when 'closed' then 'Boutique fermée' else 'Boutique rouverte' end
      when a.action = 'insert' then 'Boutique ouverte' else v_title end;
    v_tone := case when a.action in ('debt_blocked', 'banner_removed', 'badge_rejected') or (v_status_changed and v_new in ('suspended', 'closed')) then 'delete'
                   when a.action in ('commission', 'cod') then 'money' when a.action in ('badge_request', 'badge_approved') then 'access' else v_tone end;
    if v_status_changed then
      v_extra := (select 'motif : ' || v.suspended_reason from public.shop_private v where v.shop_id::text = a.entity_id and v_new = 'suspended' and v.suspended_reason is not null);
      v_extra := coalesce(v_extra, '');
    elsif a.action = 'commission' then
      v_extra := case when r ? 'general_rate' then 'taux général, ' || replace((r ->> 'general_rate')::numeric::float8::text, '.', ',') || ' %'
                      when r ->> 'commission_rate' is null then 'taux général' else replace((r ->> 'commission_rate')::numeric::float8::text, '.', ',') || ' %' end;
    elsif a.action = 'cod' then v_extra := case when (r ->> 'cod_enabled')::boolean then 'accepté' else 'coupé' end;
    elsif a.action = 'carrier' then v_extra := case r ->> 'carrier' when 'platform' then 'BurkiBuy livre' when 'seller' then 'la boutique livre' else 'règle générale' end;
    elsif a.action in ('banner_removed', 'badge_rejected') then v_extra := 'motif : ' || (r ->> 'reason');
    elsif a.action = 'debt_blocked' then v_extra := private.audit_value('debt', r -> 'debt') || ' dus';
    end if;
  elsif e = 'shop_payouts' then
    v_title := case when a.action = 'insert' then 'Retrait demandé' when v_status_changed then case v_new when 'paid' then 'Retrait envoyé' when 'refused' then 'Retrait refusé' else 'Retrait annulé' end
                    when b ->> 'taken_by' is distinct from r ->> 'taken_by' or b ->> 'taken_at' is distinct from r ->> 'taken_at' then 'Demande de retrait ouverte' else v_title end;
    v_extra := private.audit_value('amount_fcfa', r -> 'amount_fcfa');
  elsif e = 'shop_settlements' then
    v_title := case when a.action = 'insert' then 'Règlement reçu d''une boutique' when v_new = 'accepted' then 'Règlement accepté' when v_new = 'rejected' then 'Règlement refusé' else v_title end;
    v_extra := private.audit_value('amount_fcfa', r -> 'amount_fcfa');
  elsif e = 'payments' then
    v_title := case when a.action = 'insert' then 'Paiement encaissé' when b ->> 'voided_at' is null and r ->> 'voided_at' is not null then 'Paiement annulé' else v_title end;
    v_extra := private.audit_value('amount_fcfa', r -> 'amount_fcfa') || ', ' || private.audit_value('method', r -> 'method');
  elsif e = 'payment_proofs' then
    v_title := case when a.action = 'insert' then 'Capture de paiement envoyée' when v_new = 'validated' then 'Capture validée' when v_new = 'rejected' then 'Capture refusée' else v_title end;
    v_extra := private.audit_value('amount_fcfa', r -> 'amount_fcfa') || ', ' || private.audit_value('method', r -> 'method');
  elsif e in ('cash_handovers', 'expenses') then
    v_extra := private.audit_value('amount_fcfa', r -> 'amount_fcfa');
    if e = 'cash_handovers' then v_name := private.person_name((r ->> 'from_user')::uuid); end if;
  elsif e = 'shop_payout_accounts' then v_extra := '';
  elsif e in ('user_roles', 'role_permissions') then
    v_title := case when e = 'user_roles' then case a.action when 'delete' then 'Rôle retiré' else 'Rôle donné' end else case a.action when 'delete' then 'Droit retiré' else 'Droit donné' end end;
    v_extra := case when e = 'user_roles' then (select x.name from public.roles x where x.id::text = r ->> 'role_id')
                    else (select lower(left(x.description, 1)) || substr(x.description, 2) from public.permissions x where x.code = r ->> 'permission_code') end;
  elsif e = 'profiles' and v_status_changed then
    v_title := case v_new when 'active' then 'Compte réactivé' else 'Compte suspendu' end; v_extra := '';
    v_tone := case v_new when 'active' then 'update' else 'delete' end;
  elsif e = 'product_reviews' and a.action = 'update' then
    if v_status_changed then v_title := case v_new when 'hidden' then 'Avis masqué' else 'Avis affiché de nouveau' end; v_extra := coalesce('motif : ' || (r ->> 'hidden_reason'), '');
      if v_new = 'hidden' then v_tone := 'delete'; end if;
    elsif b ->> 'reply' is distinct from r ->> 'reply' then v_title := 'Réponse à un avis'; v_extra := private.audit_value('reply', r -> 'reply'); end if;
  elsif e = 'app_settings' then
    v_title := 'Réglage modifié';
  elsif e = 'announcements' then
    v_title := case when a.action = 'insert' then case when r ->> 'sent_at' is null then 'Annonce programmée' else 'Annonce envoyée' end when b ->> 'sent_at' is null and r ->> 'sent_at' is not null then 'Annonce envoyée' else v_title end;
    v_extra := '';
  elsif e = 'loyalty_ledger' then
    v_title := 'Points de fidélité'; v_extra := case when (r ->> 'points')::integer > 0 then '+' else '' end || (r ->> 'points');
  end if;
  if v_extra is null and a.action = 'update' then v_extra := v_short; end if;
  return jsonb_build_object('tone', v_tone, 'title', v_title, 'detail', concat_ws(case when a.action = 'update' and v_extra = v_short then ' : ' else ', ' end, v_name, nullif(v_extra, '')), 'rows', v_rows);
exception when others then
  -- Une ligne ancienne ou inattendue ne bloque jamais le journal.
  return jsonb_build_object('tone', 'update', 'title', coalesce(v_title, 'Opération'), 'detail', coalesce(v_name, ''), 'rows', '[]'::jsonb);
end;
$$;

-- 2. Annonces : page ouverte, envoi programmé, lues -------------------------------------------------------------
alter table public.announcements add column if not exists target text not null default 'home';
alter table public.announcements add column if not exists scheduled_at timestamptz;
alter table public.announcements alter column sent_at drop not null;
alter table public.announcements drop constraint if exists announcements_target_check;
alter table public.announcements add constraint announcements_target_check check (target in ('home', 'promo', 'new', 'shops', 'product'));
alter table public.announcements drop constraint if exists announcements_when_check;
alter table public.announcements add constraint announcements_when_check check (sent_at is not null or scheduled_at is not null);
create index if not exists notifications_announcement_idx on public.notifications ((data ->> 'announcement_id')) where data ? 'announcement_id';

-- Vrai si une annonce de plus à cette date dépasse la limite d'une période de 7 jours, annonces programmées comprises.
create or replace function private.announcement_week_full(p_at timestamptz)
returns boolean language sql stable security definer set search_path = '' as $$
  with t as (select coalesce(sent_at, scheduled_at) as at from public.announcements)
  select exists (select 1 from (select p_at as e union select at from t where at > p_at and at < p_at + interval '7 days') x
                 where (select count(*) from t where t.at > x.e - interval '7 days' and t.at <= x.e) >= private.setting_int('announcements.weekly_max', 2));
$$;

create or replace function private.deliver_announcement(p_id uuid)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  a public.announcements;
  v_user uuid;
  v_count integer := 0;
begin
  update public.announcements set sent_at = now() where id = p_id and sent_at is null returning * into a;
  if not found then return 0; end if;
  for v_user in select user_id from private.announcement_recipients(a.audience, a.product_id) loop
    perform private.notify(v_user, 'promo.announcement', jsonb_build_object('titre', a.title, 'message', a.message),
      jsonb_strip_nulls(jsonb_build_object('announcement_id', a.id, 'product_id', a.product_id,
        'route', case a.target when 'product' then '/boutique/produit/' || a.product_id when 'promo' then '/decouvrir/promo'
                               when 'new' then '/decouvrir/nouveautes' when 'shops' then '/boutiques' else '/accueil' end)));
    v_count := v_count + 1;
  end loop;
  update public.announcements set recipients = v_count where id = p_id;
  return v_count;
end;
$$;

create or replace function private.send_due_announcements()
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_n integer := 0;
begin
  for v_id in select id from public.announcements where sent_at is null and scheduled_at <= now() order by scheduled_at for update skip locked loop
    perform private.deliver_announcement(v_id);
    v_n := v_n + 1;
  end loop;
  return v_n;
end;
$$;

drop function if exists public.send_announcement(text, text, text, uuid);
create or replace function public.send_announcement(p_title text, p_message text, p_audience text, p_product_id uuid default null,
                                                    p_target text default null, p_at timestamptz default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_max integer := private.setting_int('announcements.weekly_max', 2);
  v_target text := coalesce(p_target, case when p_product_id is null then 'home' else 'product' end);
  v_id uuid;
begin
  if not private.has_permission('notifications.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_title, ''))) not between 3 and 60 then
    raise exception 'Titre : 3 à 60 caractères.' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_message, ''))) not between 5 and 300 then
    raise exception 'Message : 5 à 300 caractères.' using errcode = '22023';
  end if;
  if p_audience is null or p_audience not in ('all', 'loyal', 'favorites') then
    raise exception 'Public inconnu.' using errcode = '22023';
  end if;
  if v_target not in ('home', 'promo', 'new', 'shops', 'product') then
    raise exception 'Page à ouvrir inconnue.' using errcode = '22023';
  end if;
  if p_audience = 'favorites' and p_product_id is null then
    raise exception 'Choisissez l''article mis en favori.' using errcode = '22023';
  end if;
  if v_target = 'product' and not exists (select 1 from public.products where id = p_product_id and status = 'published') then
    raise exception 'Choisissez un article en ligne.' using errcode = '22023';
  end if;
  if p_at is not null and (p_at < now() - interval '1 minute' or p_at > now() + interval '90 days') then
    raise exception 'Choisissez une date à venir, dans les 90 jours.' using errcode = '22023';
  end if;
  -- Une annonce à la fois (le compteur de la semaine ne peut pas être dépassé par deux envois simultanés).
  perform pg_advisory_xact_lock(hashtextextended('announcements', 0));
  if private.announcement_week_full(coalesce(p_at, now())) then
    raise exception 'Limite atteinte : % annonce(s) sur 7 jours (réglable dans Paramètres).', v_max using errcode = '22023';
  end if;
  insert into public.announcements (title, message, audience, product_id, sent_by, target, scheduled_at, sent_at)
  values (btrim(p_title), btrim(p_message), p_audience, p_product_id, auth.uid(), v_target, coalesce(p_at, now()), null)
  returning id into v_id;
  if p_at is not null then
    return jsonb_build_object('id', v_id, 'recipients', 0, 'scheduled_at', p_at);
  end if;
  return jsonb_build_object('id', v_id, 'recipients', private.deliver_announcement(v_id));
end;
$$;

create or replace function public.cancel_announcement(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.has_permission('notifications.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  delete from public.announcements where id = p_id and sent_at is null;
  if not found then
    raise exception 'Cette annonce est déjà envoyée ou annulée.' using errcode = 'P0002';
  end if;
end;
$$;

create or replace function public.announcement_preview(p_audience text, p_product_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.has_permission('notifications.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'recipients', (select count(*) from private.announcement_recipients(p_audience, p_product_id)),
    'weekly_max', private.setting_int('announcements.weekly_max', 2),
    'sent_this_week', (select count(*) from public.announcements where sent_at > now() - interval '7 days'));
end;
$$;

create or replace function public.list_announcements()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.has_permission('notifications.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id, 'title', a.title, 'message', a.message, 'audience', a.audience, 'product', p.name, 'target', a.target,
      'recipients', a.recipients, 'sent_by', private.person_name(a.sent_by), 'sent_at', coalesce(a.sent_at, a.scheduled_at), 'scheduled', a.sent_at is null,
      'received', (select count(*) from public.notifications n where n.data ->> 'announcement_id' = a.id::text and n.data ? 'announcement_id'),
      'read', (select count(*) from public.notifications n where n.data ->> 'announcement_id' = a.id::text and n.data ? 'announcement_id' and n.read_at is not null))
    order by (a.sent_at is null) desc, coalesce(a.sent_at, a.scheduled_at) desc), '[]')
    from (select * from public.announcements order by (sent_at is null) desc, coalesce(sent_at, scheduled_at) desc limit 50) a
    left join public.products p on p.id = a.product_id);
end;
$$;

create or replace function private.watch_marketplace()
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.send_receipt_reminders();
  perform private.send_statement_notices();
  perform private.send_due_announcements();
end;
$$;

-- 3. Fenêtre d'une boutique -------------------------------------------------------------------------------------
create or replace function private.shop_window(p_shop_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'counts', jsonb_build_object(
      'products', (select count(*) from public.products where shop_id = p_shop_id and status <> 'archived'),
      'orders', (select count(*) from public.orders where shop_id = p_shop_id),
      'reviews', (select count(*) from public.product_reviews r join public.products p on p.id = r.product_id where p.shop_id = p_shop_id)),
    'money', (select jsonb_build_object('available_fcfa', b.available, 'pending_fcfa', b.pending, 'debt_fcfa', b.debt) from private.shop_balance(p_shop_id) b)
      || jsonb_build_object(
        'requested_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.shop_payouts where shop_id = p_shop_id and status = 'requested'),
        'paid_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.shop_payouts where shop_id = p_shop_id and status = 'paid'),
        'moves', (select coalesce(jsonb_agg(jsonb_build_object('kind', x.kind, 'order_id', x.order_id, 'number', coalesce(o.number, p.number), 'amount_fcfa', x.amount_fcfa, 'at', x.created_at) order by x.id desc), '[]')
                  from (select * from public.shop_ledger where shop_id = p_shop_id order by id desc limit 40) x
                  left join public.orders o on o.id = x.order_id left join public.shop_payouts p on p.id = x.payout_id)),
    'payout', (select jsonb_build_object('id', id, 'number', number, 'amount_fcfa', amount_fcfa, 'due_at', due_at) from public.shop_payouts
               where shop_id = p_shop_id and status = 'requested' order by due_at limit 1),
    'to_confirm', (select jsonb_build_object('count', count(*), 'oldest', min(released_at)) from public.orders
                   where shop_id = p_shop_id and status = 'received' and released_at is not null),
    'top', (select coalesce(jsonb_agg(to_jsonb(t) order by t.sold desc, t.name), '[]') from (
              select p.id, p.name, private.product_thumb(p.id) as thumb, p.price_fcfa, sum(i.quantity)::integer as sold
              from public.order_items i join public.orders o on o.id = i.order_id join public.products p on p.id = i.product_id
              where o.shop_id = p_shop_id and o.status <> 'cancelled' group by p.id order by sum(i.quantity) desc, p.name limit 5) t),
    -- Temps moyen entre l'arrivée d'une commande chez le vendeur et sa confirmation, sur 30 jours.
    'confirm_minutes', (select round(avg(extract(epoch from (c.at - o.released_at)) / 60))::integer from public.orders o
                        join lateral (select min(created_at) as at from public.order_events where order_id = o.id and to_status = 'approved') c on c.at >= o.released_at
                        where o.shop_id = p_shop_id and o.created_at > now() - interval '30 days'),
    'banner_at', (select max(created_at) from private.audit_logs where entity = 'public.shops' and entity_id = p_shop_id::text and action = 'update'
                  and after ->> 'banner_path' is not null and before ->> 'banner_path' is distinct from after ->> 'banner_path'));
$$;

-- Rappel d'une boutique qui n'a pas confirmé ses commandes : une fois par heure au plus.
create or replace function public.admin_remind_shop(p_shop_id uuid)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  o public.orders;
  v_n integer := 0;
begin
  perform private.require_permission('shops.manage');
  for o in select * from public.orders where shop_id = p_shop_id and status = 'received' and released_at is not null
             and (reminded_at is null or reminded_at < now() - interval '1 hour') order by created_at for update loop
    perform private.remind_seller(o);
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then
    raise exception 'Cette boutique a déjà reçu un rappel il y a moins d''une heure.' using errcode = '22023';
  end if;
  return v_n;
end;
$$;

-- 4. Fiche client : note moyenne, premier article de chaque commande -----------
create or replace function public.admin_get_customer(p_user_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return private.admin_get_customer_p2a(p_user_id)
    || jsonb_build_object(
      'notes_count', (select count(*) from public.customer_notes where customer_id = p_user_id),
      'rating_avg', (select round(avg(rating)::numeric, 1) from public.product_reviews where user_id = p_user_id),
      'titles', (select coalesce(jsonb_object_agg(x.id, x.title), '{}') from (
                   select o.id, (select i.product_name || case when count(*) over () > 1 then ' et ' || (count(*) over () - 1) || ' autre' || case when count(*) over () > 2 then 's' else '' end else '' end
                                 from public.order_items i where i.order_id = o.id order by i.position limit 1) as title
                   from public.orders o where o.owner_id = p_user_id) x where x.title is not null));
end;
$$;

-- 5. Fonctions complétées ----------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.console_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_orders boolean := private.has_permission('orders.read');
  v_finance boolean := private.has_permission('stats.finance') or private.has_permission('payments.record');
  v_today date := (now() at time zone 'Africa/Ouagadougou')::date;
  v jsonb := '{}';
begin
  if auth.uid() is null or not exists (select 1 from public.user_roles where user_id = auth.uid()) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_orders then
    v := v || jsonb_build_object(
      'orders_today', (select count(*) from public.orders
                       where (created_at at time zone 'Africa/Ouagadougou')::date = v_today),
      'to_confirm', (select count(*) from public.orders where status = 'received' and private.is_platform_shop(shop_id)),
      'sellers_to_confirm', (select count(*) from public.orders where status = 'received' and not private.is_platform_shop(shop_id)),
      'late_sellers', (select count(*) from public.orders o where private.order_is_late(o)),
      'awaiting_payment', (select count(*) from public.orders o where o.released_at is null and o.status <> 'cancelled'),
      'to_prepare', (select count(*) from public.orders where status in ('approved', 'production_preparation') and private.is_platform_shop(shop_id)),
      'ready', (select count(*) from public.orders where status in ('ready', 'ready_for_pickup') and handed_by = 'platform'),
      'out_for_delivery', (select count(*) from public.orders where status = 'out_for_delivery' and handed_by = 'platform'),
      'unassigned', (select count(*) from public.orders where fulfillment = 'delivery' and handed_by = 'platform' and courier_id is null
                     and status in ('approved', 'production_preparation', 'ready')),
      'unassigned_since', (select min(created_at) from public.orders where fulfillment = 'delivery' and handed_by = 'platform' and courier_id is null
                     and status in ('approved', 'production_preparation', 'ready')),
      'recent', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
                   select o.id, o.number, o.status, o.total_fcfa, o.created_at, (select s.name from public.shops s where s.id = o.shop_id) as shop,
                          coalesce(private.person_name(o.owner_id), 'Compte supprimé') as customer
                   from public.orders o order by o.created_at desc limit 5) r));
  end if;
  if v_finance then
    v := v || jsonb_build_object(
      'cashed_today', (select coalesce(sum(amount_fcfa), 0) from public.payments
                       where voided_at is null and collected_by = 'platform' and (received_at at time zone 'Africa/Ouagadougou')::date = v_today),
      'cashed_sellers_today', (select coalesce(sum(amount_fcfa), 0) from public.payments
                       where voided_at is null and collected_by = 'seller' and (received_at at time zone 'Africa/Ouagadougou')::date = v_today),
      -- Les 7 derniers jours, comme le tableau de bord Web (accueil de l'équipe sur Android).
      'cashed_week', (select coalesce(sum(amount_fcfa), 0) from public.payments where voided_at is null and collected_by = 'platform'
                      and (received_at at time zone 'Africa/Ouagadougou')::date > v_today - 7),
      'sales_week', (select coalesce(sum(total_fcfa), 0) from public.orders where status <> 'cancelled'
                     and (created_at at time zone 'Africa/Ouagadougou')::date > v_today - 7),
      'for_sellers', private.for_sellers_fcfa(),
      'to_collect', (select coalesce(sum(greatest(private.order_due(o.id) - private.order_paid(o.id), 0)), 0) from public.orders o
                     where o.status in ('delivered', 'collected')),
      'to_collect_orders', (select count(*) from public.orders o
                            where o.status in ('delivered', 'collected') and private.order_due(o.id) > private.order_paid(o.id)),
      'sales_today', (select coalesce(sum(total_fcfa - delivery_fee_fcfa), 0) from public.orders
                      where status <> 'cancelled' and (created_at at time zone 'Africa/Ouagadougou')::date = v_today));
  end if;
  if private.has_permission('payments.record') then
    v := v || jsonb_build_object('proofs', (select count(*) from public.payment_proofs where status = 'pending'),
      'proofs_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.payment_proofs where status = 'pending'));
  end if;
  if private.has_permission('deliveries.manage') then
    v := v || jsonb_build_object('my_deliveries', (select count(*) from public.orders
      where courier_id = auth.uid() and status in ('approved', 'production_preparation', 'ready', 'out_for_delivery')));
  end if;
  if private.has_permission('stock.read') or private.has_permission('catalog.manage') then
    v := v || jsonb_build_object('low_stock', (select count(*) from private.platform_low_stock()));
  end if;
  if private.has_permission('shops.payouts') then
    v := v || jsonb_build_object('payouts_to_send', (select count(*) from public.shop_payouts where status = 'requested'),
      'payouts_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.shop_payouts where status = 'requested'),
      'payouts_due_at', (select min(due_at) from public.shop_payouts where status = 'requested'));
  end if;
  return v;
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_shop_sheet(p_shop_id uuid, p_period text DEFAULT '30d'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_from timestamptz;
  v_to timestamptz := 'infinity';
  s public.shops;
begin
  perform private.require_permission('shops.read');
  select * into s from public.shops where id = p_shop_id;
  if not found then
    raise exception 'Boutique introuvable.' using errcode = 'P0002';
  end if;
  case p_period
    when '30d' then v_from := now() - interval '30 days';
    when 'month' then v_from := date_trunc('month', now());
    when 'last_month' then v_from := date_trunc('month', now()) - interval '1 month'; v_to := date_trunc('month', now());
    when 'year' then v_from := date_trunc('year', now());
    else raise exception 'Période inconnue.' using errcode = '22023';
  end case;
  return jsonb_build_object(
    'period', p_period,
    'owner', (select jsonb_build_object(
                'name', nullif(concat_ws(' ', p.last_name, p.first_name), ''),
                'email', coalesce(p.contact_email, u.email),
                'phone', coalesce(v.whatsapp_e164, p.whatsapp_e164),
                'incomplete', nullif(btrim(concat_ws(' ', p.last_name, p.first_name)), '') is null)
              from public.shop_private v
              left join public.profiles p on p.id = s.owner_id
              left join auth.users u on u.id = s.owner_id
              where v.shop_id = s.id and s.owner_id is not null),
    'figures', (select jsonb_build_object(
                  'sales_fcfa', coalesce(sum(l.sales_fcfa), 0),
                  'orders', count(distinct l.order_id) filter (where l.kind = 'order'),
                  'commission_fcfa', coalesce(sum(l.commission_fcfa), 0))
                from public.shop_ledger l
                where l.shop_id = s.id and l.created_at >= v_from and l.created_at < v_to)
               || (select jsonb_build_object('orders_total', count(*), 'cancelled', count(*) filter (where o.status = 'cancelled'))
                   from public.orders o where o.shop_id = s.id and o.created_at >= v_from and o.created_at < v_to)
               || (select jsonb_build_object('returns', count(*)) from public.return_requests r
                   join public.orders o on o.id = r.order_id
                   where o.shop_id = s.id and r.created_at >= v_from and r.created_at < v_to)
               || (select jsonb_build_object('rating', round(avg(r.rating)::numeric, 1), 'reviews', count(*))
                   from public.product_reviews r join public.products p on p.id = r.product_id
                   where p.shop_id = s.id and r.status = 'visible'),
    -- Rupture : article en ligne dont le stock disponible est à 0 (décision du 29/12/2026).
    'stockouts', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.name), '[]')
                  from public.products p join public.product_stock st on st.product_id = p.id
                  where p.shop_id = s.id and p.status = 'published' and p.withdrawn_at is null
                    and st.on_hand - st.reserved <= 0),
    'statements', private.shop_statement_months(s.id),
    'history', private.shop_history(s.id, 100)
  ) || private.shop_window(s.id);
end;
$function$;

drop function if exists public.admin_list_reviews(text, integer, integer);
CREATE OR REPLACE FUNCTION public.admin_list_reviews(p_status text DEFAULT NULL::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0, p_shop_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_contact boolean := private.has_permission('customers.read');
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select r.id, r.rating, r.comment, r.status, r.hidden_reason, r.created_at, r.product_id, r.anonymous,
           r.reply, r.replied_at, private.reply_author(r) as reply_by,
           (select coalesce(jsonb_agg(jsonb_build_object('id', ph.id, 'path', ph.path, 'status', ph.status,
                                                         'hidden_reason', ph.hidden_reason) order by ph.position), '[]')
              from public.review_photos ph where ph.review_id = r.id) as photos,
           p.name as product_name, (select jsonb_build_object('id', s.id, 'name', s.name, 'logo_path', s.logo_path)
              from public.shops s where s.id = p.shop_id) as shop, private.review_author(r.user_id) as author, o.number as order_number,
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
             'created_at', o.created_at, 'total_fcfa', o.total_fcfa, 'due_fcfa', private.order_due(o.id), 'city', o.address ->> 'city',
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
    where (p_shop_id is null or p.shop_id = p_shop_id) and (p_status is null
       or (p_status in ('visible', 'hidden') and r.status = p_status)
       or (p_status = 'unanswered' and r.reply is null and r.status = 'visible')
       or (p_status = 'answered' and r.reply is not null)
       or (p_status = 'photos' and exists (select 1 from public.review_photos ph where ph.review_id = r.id)))
    order by r.created_at desc
    limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_review_stats()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select jsonb_build_object(
    'total', count(*),
    'average', round(avg(rating)::numeric, 1),
    'visible', count(*) filter (where status = 'visible'),
    'hidden', count(*) filter (where status = 'hidden'),
    'unanswered', count(*) filter (where reply is null and status = 'visible'),
    'week', count(*) filter (where created_at >= now() - interval '7 days'),
    'low', count(*) filter (where rating <= 2),
    'with_photos', count(*) filter (where exists (select 1 from public.review_photos ph where ph.review_id = r.id)),
    'hidden_photos', (select count(*) from public.review_photos where status = 'hidden'),
    'by_rating', jsonb_build_object('1', count(*) filter (where rating = 1), '2', count(*) filter (where rating = 2),
                                    '3', count(*) filter (where rating = 3), '4', count(*) filter (where rating = 4),
                                    '5', count(*) filter (where rating = 5)))
    from public.product_reviews r);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_products(p_search text DEFAULT NULL::text, p_status text DEFAULT 'all'::text, p_shop_ids uuid[] DEFAULT NULL::uuid[], p_category_ids uuid[] DEFAULT NULL::uuid[], p_sort text DEFAULT 'recent'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_search text := nullif(private.fold_text(p_search), '');
begin
  if not (private.has_permission('catalog.manage')
          -- Fenêtre d'une boutique : ses articles, pour qui consulte les boutiques.
          or (cardinality(p_shop_ids) = 1 and private.has_permission('shops.read'))) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if coalesce(p_status, 'all') not in ('all', 'published', 'draft', 'archived', 'no_category', 'out') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  if coalesce(p_sort, 'recent') not in ('recent', 'name', 'price_asc', 'price_desc', 'stock') then
    raise exception 'Tri inconnu.' using errcode = '22023';
  end if;
  return (
    with rows as materialized (
      select p.id, p.name, p.status, p.category_id, p.shop_id, p.updated_at, p.slug, p.price_fcfa, p.withdrawn_at is not null as withdrawn,
             case when coalesce(p.promo_starts_at, now()) <= now() and coalesce(p.promo_ends_at, 'infinity') > now() then p.promo_price_fcfa end as promo_price_fcfa,
             s.name as shop_name, s.is_platform, c.name as category,
             coalesce(k.on_hand, 0) - coalesce(k.reserved, 0) as available,
             p.status <> 'archived' and coalesce(k.on_hand, 0) - coalesce(k.reserved, 0) <= 0 as out_of_stock,
             p.is_test or private.staff_edits_shop(p.shop_id) or private.owns_shop(p.shop_id) as can_edit
      from public.products p
      join public.shops s on s.id = p.shop_id
      left join public.categories c on c.id = p.category_id
      left join public.product_stock k on k.product_id = p.id
      where (p_shop_ids is null or p.shop_id = any(p_shop_ids))
        and (p_category_ids is null or p.category_id = any(p_category_ids) or c.parent_id = any(p_category_ids))
        and (v_search is null or strpos(private.fold_text(p.name), v_search) > 0)),
    kept as (
      select * from rows r
      where case coalesce(p_status, 'all') when 'all' then r.status <> 'archived' when 'out' then r.out_of_stock
                 when 'no_category' then r.category_id is null and r.status <> 'archived' else r.status::text = p_status end)
    select jsonb_build_object(
      'total', (select count(*) from kept),
      'counts', (select jsonb_build_object('all', count(*) filter (where status <> 'archived'), 'published', count(*) filter (where status = 'published'),
                   'draft', count(*) filter (where status = 'draft'), 'out', count(*) filter (where out_of_stock),
                   'no_category', count(*) filter (where category_id is null and status <> 'archived'),
                   'archived', count(*) filter (where status = 'archived')) from rows),
      'shops', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'products', n) order by s.is_platform desc, s.name), '[]')
                from (select p.shop_id, count(*) as n from public.products p where p.status <> 'archived' group by p.shop_id) q
                join public.shops s on s.id = q.shop_id),
      'items', (select coalesce(jsonb_agg(to_jsonb(x) || jsonb_build_object(
                    'thumb', private.product_thumb(x.id),
                    'sizes', (select count(distinct v.size) from public.product_variants v where v.product_id = x.id and v.archived_at is null),
                    'colors', (select count(distinct lower(v.color_name)) from public.product_variants v where v.product_id = x.id and v.archived_at is null))
                  order by x.rn), '[]')
                from (select r.*, row_number() over (order by
                          case when p_sort = 'name' then private.fold_text(r.name) end,
                          case when p_sort = 'price_asc' then r.price_fcfa end nulls last,
                          case when p_sort = 'price_desc' then r.price_fcfa end desc nulls last,
                          case when p_sort = 'stock' then r.available end nulls last,
                          r.updated_at desc, r.id) as rn
                      from kept r order by rn
                      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x)));
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_audit_log(p_entity text DEFAULT NULL::text, p_actor uuid DEFAULT NULL::uuid, p_search text DEFAULT NULL::text, p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date, p_before bigint DEFAULT NULL::bigint, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_search text := nullif(btrim(p_search), '');
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_items jsonb;
begin
  if not private.has_permission('audit.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id, 'at', a.created_at, 'actor_id', a.actor_id,
      'actor', coalesce(private.person_name(a.actor_id), case when a.actor_id is null then 'Système' end),
      'action', a.action, 'entity', a.entity, 'entity_label', private.audit_entity_label(a.entity),
      'entity_id', a.entity_id, 'line', private.audit_line(a),
      'changes', case when a.action = 'update' then private.audit_changes(a.before, a.after) end,
      'record', case when a.action = 'insert' then a.after - 'search'
                     when a.action = 'delete' then a.before - 'search'
                     when a.action not in ('update') then coalesce(a.after, a.before) end)
    order by a.id desc), '[]')
  into v_items
  from (select l.* from private.audit_logs l
        where (p_entity is null or l.entity = p_entity)
          and (p_actor is null or l.actor_id = p_actor)
          and (p_before is null or l.id < p_before)
          and (p_from is null or l.created_at >= p_from::timestamp at time zone 'Africa/Ouagadougou')
          and (p_to is null or l.created_at < (p_to + 1)::timestamp at time zone 'Africa/Ouagadougou')
          and (v_search is null or l.entity_id ilike '%' || v_search || '%'
               or coalesce(l.after, l.before)::text ilike '%' || v_search || '%')
        order by l.id desc
        limit v_limit) a;
  return jsonb_build_object(
    'items', v_items,
    'next_before', case when jsonb_array_length(v_items) = v_limit then (v_items -> (v_limit - 1) ->> 'id')::bigint end,
    'entities', (select coalesce(jsonb_agg(jsonb_build_object('entity', e, 'label', private.audit_entity_label(e))
                                           order by private.audit_entity_label(e)), '[]')
                 from (select distinct entity as e from private.audit_logs) x),
    'actors', (select coalesce(jsonb_agg(jsonb_build_object('id', u, 'name', private.person_name(u))
                                         order by private.person_name(u)), '[]')
               from (select distinct user_id as u from public.user_roles) r));
end;
$function$;

CREATE OR REPLACE FUNCTION private.audit_entity_label(p_entity text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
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
    when 'public.shops' then 'Boutique'
    when 'public.shop_documents' then 'Pièce d''un vendeur'
    when 'public.brands' then 'Marques'
    when 'public.shop_payouts' then 'Retraits'
    when 'public.shop_settlements' then 'Règlements des boutiques'
    when 'public.shop_payout_accounts' then 'Comptes de retrait'
    when 'public.expenses' then 'Dépenses'
    when 'public.expense_categories' then 'Types de dépense'
    when 'public.stock_receipts' then 'Entrées de stock'
    when 'public.suppliers' then 'Fournisseurs'
    when 'public.customer_notes' then 'Notes sur les clients'
    when 'public.loyalty_ledger' then 'Points de fidélité'
    when 'public.review_photos' then 'Photos des avis'
    when 'public.product_costs' then 'Prix d''achat'
    when 'public.product_size_costs' then 'Prix d''achat'
    when 'public.admin_email_templates' then 'E-mails à l''administrateur'
    when 'public.client_email_templates' then 'E-mails aux clients'
    when 'public.legal_documents' then 'Textes juridiques'
    when 'public.pricing_rules' then 'Anciens tarifs'
    when 'public.pricing_rule_sets' then 'Anciens tarifs'
    else replace(p_entity, 'public.', '')
  end;
$function$;

do $$
declare f record;
begin
  for f in (select p.oid::regprocedure::text as sig, n.nspname as ns from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where (n.nspname = 'private' and p.proname in ('audit_field_label', 'audit_setting_label', 'audit_value', 'audit_line', 'announcement_week_full',
                                                           'deliver_announcement', 'send_due_announcements', 'watch_marketplace', 'shop_window', 'audit_entity_label'))
               or (n.nspname = 'public' and p.proname in ('send_announcement', 'cancel_announcement', 'announcement_preview', 'list_announcements', 'admin_remind_shop',
                                                          'admin_get_customer', 'console_overview', 'admin_shop_sheet', 'admin_list_reviews', 'admin_review_stats', 'admin_list_products',
                                                          'admin_audit_log'))) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.ns = 'public' then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end;
$$;
