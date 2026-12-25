-- Réponses du 25/12/2026 à 16:36.
-- B45 : quand le client a payé le vendeur en espèces, c'est le vendeur qui rend l'argent d'un retour remboursé.
--       Le grand livre le compte déjà ainsi (20261225180000) ; le vendeur reçoit maintenant la somme à rendre.
-- O16 : conditions des vendeurs, article 9, phrase approuvée sur la fermeture.

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('shop.return_cash', 'account', 'client', 'Retour : rendez l''argent au client',
   'Commande {{numero}} : rendez {{montant}} au client, qui vous avait payé en espèces. La commission sur cette vente est annulée.',
   'Commande {{numero}} : rendez {{montant}} au client.', 'Vendeur : retour remboursé d''une vente payée en espèces (V3)')
on conflict (code) do nothing;

create or replace function private.return_to_ledger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_last bigint;
  v_cash integer;
  v_order record;
begin
  if new.refund_counted is not distinct from old.refund_counted then
    return null;
  end if;
  select coalesce(max(id), 0) into v_last from public.shop_ledger where order_id = new.order_id;
  perform private.sync_order_ledger(new.order_id, 'return');
  if new.refund_counted then
    -- Espèces gardées par le vendeur que ce retour retire : la somme à rendre au client.
    select -coalesce(sum(cash_fcfa), 0) into v_cash from public.shop_ledger where order_id = new.order_id and id > v_last;
    if v_cash > 0 then
      select o.id, o.number, s.owner_id into v_order from public.orders o join public.shops s on s.id = o.shop_id where o.id = new.order_id;
      perform private.notify(v_order.owner_id, 'shop.return_cash',
        jsonb_build_object('numero', v_order.number, 'montant', private.fcfa(v_cash)),
        jsonb_build_object('route', '/ma-boutique/commandes/' || v_order.id, 'order_id', v_order.id));
    end if;
  end if;
  return null;
end;
$$;
revoke all on function private.return_to_ledger() from public, anon, authenticated;

-- Ne touche pas un texte déjà modifié dans la console à cet endroit.
with maj as (
  update public.legal_documents set version = '2026-12-25.2', published_at = now(), body = replace(body,
    $t$Vos documents et votre numéro sont alors effacés.$t$,
    $t$Vos documents et votre numéro sont alors effacés.
- Votre boutique se ferme après votre dernier versement et le règlement de toute somme due à BurkiBuy.$t$)
  where id = 'vendeurs' and version = '2026-12-25' and strpos(body, 'Vos documents et votre numéro sont alors effacés.') > 0
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Fermeture après le dernier versement et le règlement des sommes dues' from maj;
