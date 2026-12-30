-- Lot 1 (B98, maquettes L1 validées le 30/12/2026 à 14:34).
--  * « Vente flash » devient « Promo » : toutes les promotions, celles qui finissent bientôt en premier.
--  * Clignotement de « Promo » et téléchargement des images d'un article : réglables depuis la console.
--  * « Demande de badge » devient « Demande de vérification ».

insert into private.setting_specs (key, kind, is_public, label) values
  ('promo.blink', 'boolean', true, 'Le mot « Promo » clignote'),
  ('product.image_download', 'boolean', true, 'Téléchargement des images d''un article');
insert into public.app_settings (key, value, is_public) values
  ('promo.blink', 'true', true), ('product.image_download', 'true', true);

update private.setting_specs set label = 'Compte à rebours d''une promo qui finit dans (jours)' where key = 'site.flash_days';
-- Toute promotion qui a une date de fin garde son compte à rebours, sauf réglage déjà changé par l'équipe.
update public.app_settings set value = '60' where key = 'site.flash_days' and value = '7';

-- Remplace un passage d'une fonction ; échoue si le passage n'y est pas, pour ne jamais passer à côté sans le voir.
create function pg_temp.patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_fn);
begin
  if strpos(v_def, p_old) = 0 then
    raise exception 'Passage absent de % : %', p_fn, p_old;
  end if;
  execute replace(v_def, p_old, p_new);
end;
$$;

select pg_temp.patch('public.site_home(text)',
  'row_number() over (order by i.ends_at, i.recent desc, i.id) as rn from i where i.flash)',
  'row_number() over (order by i.ends_at nulls last, i.recent desc, i.id) as rn from i where i.on_promo)');
select pg_temp.patch('public.site_home(text)', 'where flash.rn <= 6)', 'where flash.rn <= 12)');

-- Page « Promo » : sans autre tri, la promotion qui finit la première d'abord.
select pg_temp.patch('public.site_search(jsonb)', 'i.quick, i.pickup, i.verified, i.on_promo,', 'i.quick, i.pickup, i.verified, i.on_promo, i.ends_at,');
select pg_temp.patch('public.site_search(jsonb)', 'case v_sort when ''price_asc''',
  'case when v_sort = ''relevance'' and p ->> ''promo'' = ''true'' and cardinality(v_words) = 0 then f.ends_at end asc nulls last,
        case v_sort when ''price_asc''');

-- « Demande de vérification », dans les messages du serveur, les réglages et les avis envoyés (textes non modifiés par l'équipe).
do $$
declare
  f record;
begin
  for f in select p.oid::regprocedure as fn from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname in ('public', 'private') and p.prokind = 'f' and p.prosrc ~ '(emandes? de badge|Demandez votre badge)' loop
    execute replace(replace(replace(pg_get_functiondef(f.fn), 'emandes de badge', 'emandes de vérification'), 'emande de badge', 'emande de vérification'),
                    'Demandez votre badge', 'Demandez la vérification de votre boutique');
  end loop;
end;
$$;
update private.setting_specs set label = 'Demandes de vérification' where key = 'marketplace.badge_enabled';
update public.notification_templates set
  title_tpl = replace(title_tpl, 'emande de badge', 'emande de vérification'),
  body_tpl = replace(body_tpl, 'emande de badge', 'emande de vérification'),
  push_body_tpl = replace(push_body_tpl, 'emande de badge', 'emande de vérification')
where (title_tpl || body_tpl || coalesce(push_body_tpl, '')) ~ 'emande de badge';
