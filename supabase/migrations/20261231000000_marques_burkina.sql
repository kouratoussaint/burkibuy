-- 102 marques courantes au Burkina (B105, liste validée le 31/12/2026 à 00:00, sans Yamchi ni MariaTrans).
-- Sans logo : à ajouter dans la console. Le client ne voit que les marques qui ont un article en vente.
create temp table marques_b105 (name text primary key);
insert into marques_b105 values
  ('Tecno'), ('Infinix'), ('itel'), ('Samsung'), ('Xiaomi'), ('Redmi'), ('Oppo'), ('Vivo'), ('Huawei'), ('Honor'), ('Nokia'),
  ('Oraimo'), ('JBL'), ('Anker'), ('Baseus'), ('Remax'), ('Hoco'), ('SanDisk'), ('Kingston'),
  ('Dell'), ('Lenovo'), ('Asus'), ('Acer'), ('Toshiba'), ('Canon'), ('Epson'), ('Logitech'), ('TP-Link'),
  ('LG'), ('Hisense'), ('TCL'), ('Nasco'), ('Roch'), ('Sharp'), ('Midea'), ('Smart Technology'), ('Syinix'), ('Beko'), ('Haier'), ('Philips'), ('Binatone'), ('Moulinex'),
  ('Felicity Solar'), ('Victron Energy'), ('Jinko Solar'), ('Growatt'), ('Sun King'),
  ('Yamaha'), ('Honda'), ('Suzuki'), ('Haojue'), ('Apsonic'), ('Sanili'), ('Royal'), ('Bajaj'), ('TVS'), ('KTM'), ('Toyota'), ('Peugeot'), ('TotalEnergies'), ('Michelin'), ('Bosch'),
  ('Nike'), ('Adidas'), ('Puma'), ('New Balance'), ('Lacoste'), ('Vlisco'), ('Uniwax'), ('Woodin'),
  ('Nivea'), ('Dove'), ('Vaseline'), ('Dark and Lovely'), ('Colgate'), ('Signal'), ('Palmolive'), ('Garnier'), ('L''Oréal Paris'), ('Gillette'),
  ('Maggi'), ('Jumbo'), ('Nescafé'), ('Nido'), ('Lipton'), ('Coca-Cola'), ('Fanta'), ('Bonnet Rouge'),
  ('Dafani'), ('Lafi'), ('SN Citec'), ('SN Sosuco'),
  ('Pampers'), ('Huggies'), ('Molfix'), ('Cerelac'), ('Lego'),
  ('Bic'), ('Casio'), ('Maped'), ('Stabilo'), ('Oxford');

-- Une marque déjà proposée par un vendeur sous le même nom est acceptée, sans doublon.
update public.brands b set status = 'published', pending = false
where b.pending and exists (select 1 from marques_b105 m where private.fold_text(m.name) = private.fold_text(b.name));

insert into public.brands (slug, name, status)
select trim(both '-' from regexp_replace(private.fold_text(m.name), '[^a-z0-9]+', '-', 'g')), m.name, 'published'
from marques_b105 m
where not exists (select 1 from public.brands b where private.fold_text(b.name) = private.fold_text(m.name))
on conflict do nothing;
drop table marques_b105;
