-- Type de produit « Consoles et jeux vidéo » (B90, accord du 30/12/2026 à 04:42), avec son modèle, et rangement des trois
-- consoles de FS SHOP, jusque-là directement dans « Téléphone et électronique ».
insert into public.categories (parent_id, slug, name, position, status)
select id, 'consoles-et-jeux-video', 'Consoles et jeux vidéo', 11, 'published'
from public.categories where slug = 'telephone-electronique'
on conflict (slug) do nothing;

insert into public.category_attributes (category_id, kind, name, input, values, required, affects_price, position)
select c.id, t.kind, t.name, t.input, t.vals::jsonb, t.required, t.price, t.pos
from public.categories c, (values
  ('choice', 'Stockage', 'list', '[{"value": "64 Go"}, {"value": "128 Go"}, {"value": "256 Go"}, {"value": "512 Go"}, {"value": "1 To"}, {"value": "2 To"}]', false, true, 1),
  ('choice', 'Couleur', 'color', '[{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}]', false, false, 2),
  ('feature', 'État', 'list', '[{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]', true, false, 3),
  ('feature', 'Garantie', 'text', '[]', false, false, 4),
  ('feature', 'Plateforme', 'text', '[]', false, false, 5)
) t(kind, name, input, vals, required, price, pos)
where c.slug = 'consoles-et-jeux-video'
  and not exists (select 1 from public.category_attributes a where a.category_id = c.id);

update public.products p
   set category_id = (select id from public.categories where slug = 'consoles-et-jeux-video')
 where p.category_id = (select id from public.categories where slug = 'telephone-electronique')
   and p.name in ('Console PlayStation 5 Slim', 'Console Xbox Series S', 'Console Nintendo Switch OLED');
