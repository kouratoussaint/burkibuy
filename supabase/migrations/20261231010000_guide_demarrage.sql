-- Guide de démarrage de l'application (maquettes DG-1 à DG-10, 31/12/2026) : textes et parties réglés dans la console.
-- « version » monte quand l'équipe demande de montrer le guide de nouveau ; chaque téléphone garde la dernière vue.
insert into private.setting_specs (key, kind, is_public, label) values ('app.guide', 'json', true, 'Guide de démarrage')
on conflict (key) do nothing;

create or replace function private.check_guide_setting() returns trigger language plpgsql security definer set search_path to '' as $$
declare
  v jsonb := new.value;
  p record;
begin
  if jsonb_typeof(v) <> 'object' then raise exception 'Guide de démarrage invalide.' using errcode = '22023'; end if;
  for p in select * from (values ('order', 4, 'Comment se passe une commande'), ('protection', 3, 'Protection de l''acheteur'), ('bubbles', 4, 'Bulles sur l''accueil')) x (key, n, label) loop
    if jsonb_typeof(v -> p.key) is distinct from 'object' or jsonb_typeof(v -> p.key -> 'items') is distinct from 'array'
       or jsonb_array_length(v -> p.key -> 'items') <> p.n then
      raise exception 'Guide de démarrage invalide : %.', p.label using errcode = '22023';
    end if;
    if exists (select 1 from jsonb_array_elements(v -> p.key -> 'items') i
               where btrim(coalesce(i ->> 'title', '')) = '' or btrim(coalesce(i ->> 'text', '')) = ''
                  or char_length(i ->> 'title') > 40 or char_length(i ->> 'text') > 140) then
      raise exception '% : titres de 40 caractères et textes de 140 au plus, sans vide.', p.label using errcode = '22023';
    end if;
    if p.key <> 'bubbles' and (btrim(coalesce(v -> p.key ->> 'title', '')) = '' or char_length(v -> p.key ->> 'title') > 50) then
      raise exception '% : titre de la page de 50 caractères au plus.', p.label using errcode = '22023';
    end if;
    perform (v -> p.key ->> 'on')::boolean;
  end loop;
  if btrim(coalesce(v #>> '{protection,warning_title}', '')) = '' or btrim(coalesce(v #>> '{protection,warning}', '')) = ''
     or char_length(v #>> '{protection,warning_title}') > 50 or char_length(v #>> '{protection,warning}') > 200 then
    raise exception 'Écrivez l''avertissement de la protection (200 caractères au plus).' using errcode = '22023';
  end if;
  -- Une page ouverte avant « Montrer » ne peut pas faire reculer la version.
  new.value := jsonb_set(v || jsonb_build_object('on', coalesce((v ->> 'on')::boolean, true)), '{version}',
    to_jsonb(greatest(coalesce((v ->> 'version')::integer, 1), case when tg_op = 'UPDATE' then coalesce((old.value ->> 'version')::integer, 1) else 1 end)));
  return new;
exception when invalid_text_representation or numeric_value_out_of_range then
  raise exception 'Guide de démarrage invalide.' using errcode = '22023';
end $$;
revoke all on function private.check_guide_setting() from public;
drop trigger if exists app_settings_guide on public.app_settings;
create trigger app_settings_guide before insert or update on public.app_settings for each row
  when (new.key = 'app.guide') execute function private.check_guide_setting();

insert into public.app_settings (key, value, is_public) values ('app.guide', $json${
  "on": true, "version": 1,
  "order": {"on": true, "title": "Suivez votre commande pas à pas", "items": [
    {"title": "Choisissez", "text": "Plusieurs boutiques, un seul panier."},
    {"title": "Payez", "text": "Les articles par Orange Money ou Moov Money, ou à la réception si la boutique l’accepte."},
    {"title": "Suivez", "text": "La boutique confirme et prépare. Vous êtes prévenu à chaque étape."},
    {"title": "Recevez", "text": "Payez la livraison au livreur, vérifiez, puis appuyez sur « J’ai bien reçu »."}]},
  "protection": {"on": true, "title": "Votre achat est protégé", "items": [
    {"title": "Votre argent est gardé", "text": "Payé d’avance, il reste chez BurkiBuy jusqu’à la réception de votre commande."},
    {"title": "{jours} pour un retour", "text": "Article défectueux, différent de l’annonce ou mauvaise taille. Aliments et beauté ouverte exclus, sauf défaut."},
    {"title": "BurkiBuy décide si besoin", "text": "Pas d’accord avec la boutique ? Nous examinons votre demande."}],
    "warning_title": "Payez toujours dans BurkiBuy",
    "warning": "En dehors, aucune garantie : ni livraison, ni retour, ni remboursement. Ne donnez jamais votre code secret."},
  "bubbles": {"on": true, "items": [
    {"title": "Cherchez ici", "text": "Un article, une marque ou une boutique."},
    {"title": "Tous les articles", "text": "Le bouton rond ouvre tout le marché, avec les tris et les filtres."},
    {"title": "Votre panier", "text": "Vos articles vous attendent ici, toutes boutiques réunies."},
    {"title": "Votre compte", "text": "Suivez vos commandes, réglez l’application ou ouvrez votre boutique."}]}
}$json$, true) on conflict (key) do nothing;

-- « Montrer de nouveau à tout le monde » : une fois, à la prochaine ouverture de l'application.
create or replace function public.admin_show_guide_again() returns integer language plpgsql security definer set search_path to '' as $$
declare v integer;
begin
  if not private.has_permission('settings.manage') then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  update public.app_settings set value = jsonb_set(value, '{version}', to_jsonb((value ->> 'version')::integer + 1)), updated_by = auth.uid()
  where key = 'app.guide' returning (value ->> 'version')::integer into v;
  return v;
end $$;
revoke all on function public.admin_show_guide_again() from public, anon;
grant execute on function public.admin_show_guide_again() to authenticated;

-- Nom lisible dans le journal des opérations.
do $$ begin
  execute replace(pg_get_functiondef('private.audit_setting_label(text)'::regprocedure), $q$when 'app.notice' then$q$, $q$when 'app.guide' then 'Guide de démarrage' when 'app.notice' then$q$);
end $$;
