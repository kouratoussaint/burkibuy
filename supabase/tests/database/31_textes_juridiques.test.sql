-- Lot 9.3 : version des conditions et acceptation.
begin;
create extension if not exists pgtap with schema extensions;
select plan(4);

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', '{"terms_version": "2026-12-13"}');

select is((select value #>> '{}' from public.app_settings where key = 'legal.terms_version' and is_public), '2026-12-25.2',
  'Version en vigueur publique : 2026-12-25.2');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.accept_terms('2026-12-13')$$, '22023',
  'Les conditions ont changé : relisez la dernière version avant de l''accepter.', 'Ancienne version refusée');
select is(public.accept_terms('2026-12-25.2'), '2026-12-25.2', 'Version en vigueur acceptée');
reset role;
select ok((select terms_version = '2026-12-25.2' and terms_accepted_at is not null from public.profiles
           where id = '00000000-0000-0000-0000-0000000000c1'), 'Acceptation enregistrée et datée');

select * from finish();
rollback;
