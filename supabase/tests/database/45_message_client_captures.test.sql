-- Message au client au changement d'étape ; captures dans la fiche commande.
begin;
create extension if not exists pgtap with schema extensions;
select plan(8);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000006a1', 'gerant6@test.bf'),
  ('00000000-0000-0000-0000-0000000006c1', 'cliente6@test.bf'),
  ('00000000-0000-0000-0000-0000000006b1', 'livreur6@test.bf');
insert into public.user_roles (user_id, role_id)
  select '00000000-0000-0000-0000-0000000006a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id)
  select '00000000-0000-0000-0000-0000000006b1', id from public.roles where code = 'livraison';
update public.profiles set first_name = 'Moussa', last_name = 'Sanou' where id = '00000000-0000-0000-0000-0000000006a1';
insert into public.orders (id, number, owner_id, fulfillment, contact_phone, items_total_fcfa, total_fcfa, rule_set_id, idempotency_key)
values ('60000000-0000-0000-0000-0000000000a1', 'MSG-000001', '00000000-0000-0000-0000-0000000006c1', 'pickup', '+22670123456',
        5000, 5000, (select id from public.pricing_rule_sets order by version_no limit 1), gen_random_uuid());
insert into public.payment_proofs (order_id, method, amount_fcfa, status)
values ('60000000-0000-0000-0000-0000000000a1', 'orange_money', 5000, 'pending');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000006a1","role":"authenticated"}';
select public.transition_order('60000000-0000-0000-0000-0000000000a1', 'received', 'approved',
  'Votre article part en impression, il sera prêt demain matin.');
select is(jsonb_array_length(public.admin_get_order('60000000-0000-0000-0000-0000000000a1') -> 'proofs'), 1,
  'fiche commande : la capture de la commande est jointe');
select is(public.admin_get_order('60000000-0000-0000-0000-0000000000a1') -> 'proofs' -> 0 ->> 'status', 'pending',
  'fiche commande : capture à vérifier');
select ok(jsonb_array_length(public.admin_get_order('60000000-0000-0000-0000-0000000000a1') -> 'quick_messages') >= 1,
  'fiche commande : messages rapides');
reset role;

select is((select push_body from public.notifications where template_code = 'order.approved'),
  'MSG-000001 : Votre article part en impression, il sera prêt demain matin.', 'notification : le message de l''équipe');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000006c1","role":"authenticated"}';
select is(public.get_order('60000000-0000-0000-0000-0000000000a1') -> 'step_messages' -> 0 ->> 'author', 'Moussa',
  'suivi : prénom de la personne de l''équipe');
select is(public.get_order('60000000-0000-0000-0000-0000000000a1') -> 'step_messages' -> 0 ->> 'to_status', 'approved',
  'suivi : message rattaché à son étape');
select is(public.my_orders() -> 0 ->> 'last_message', 'Votre article part en impression, il sera prêt demain matin.',
  'liste : dernier message sous l''étape');
reset role;

-- Gérant : peut valider ou refuser depuis la fiche.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000006a1","role":"authenticated"}';
select is(public.admin_get_order('60000000-0000-0000-0000-0000000000a1') ->> 'can_review_proofs', 'true',
  'fiche commande : décision sur la capture permise');
reset role;

select * from finish();
rollback;
