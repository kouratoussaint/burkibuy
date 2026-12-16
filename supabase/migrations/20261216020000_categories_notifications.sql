-- Lot 10.2 : catégories de notifications « promotions » (baisses de prix, retours en stock) et « compte ».
-- Fichier séparé : une nouvelle valeur d'énumération ne peut pas servir dans la transaction qui la crée.
alter type public.notification_category add value if not exists 'promotions';
alter type public.notification_category add value if not exists 'account';
