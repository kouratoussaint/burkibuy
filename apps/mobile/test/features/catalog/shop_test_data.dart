/// Catalogue d'exemple partagé par les tests de la boutique.
library;

final shopCatalogJson = {
  'fetched_at': '2026-12-13T20:00:00Z',
  'categories': [
    {'id': 'c-vet', 'parent_id': null, 'slug': 'vetements', 'name': 'Vêtements', 'position': 0},
    {'id': 'c-ts', 'parent_id': 'c-vet', 'slug': 't-shirts', 'name': 'T-shirts', 'position': 1},
    {'id': 'c-mug', 'parent_id': null, 'slug': 'mugs', 'name': 'Mugs', 'position': 2},
  ],
  'products': [
    {
      'id': 'p-ts',
      'slug': 't-shirt-unisexe',
      'name': 'T-shirt unisexe',
      'description': 'Coton doux, idéal pour l\'été',
      'category_id': 'c-ts',
      'position': 0,
      'price_fcfa': 5000,
      'promo_price_fcfa': 4000,
      'product_variants': [
        {
          'id': 'v1',
          'sku': 'TS-M-BLANC',
          'size': 'M',
          'color_name': 'Blanc',
          'color_hex': '#FFFFFF',
          'availability': 'available',
          'position': 1,
        },
        {
          'id': 'v2',
          'sku': 'TS-L-BLANC',
          'size': 'L',
          'color_name': 'Blanc',
          'color_hex': '#FFFFFF',
          'availability': 'unavailable',
          'position': 2,
        },
        {
          'id': 'v3',
          'sku': 'TS-L-NOIR',
          'price_fcfa': 6000,
          'promo_price_fcfa': 5500,
          'size': 'L',
          'color_name': 'Noir',
          'color_hex': '#111827',
          'availability': 'available',
          'position': 3,
        },
        {
          'id': 'v4',
          'sku': 'TS-XL-NOIR',
          'size': 'XL',
          'color_name': 'Noir',
          'color_hex': '#111827',
          'availability': 'available',
          'position': 4,
          'archived_at': '2026-12-01T00:00:00Z',
        },
      ],
      'product_media': [
        {'id': 'm2', 'variant_id': 'v3', 'kind': 'face_front', 'path': 'products/p-ts/noir.webp', 'position': 2},
        {'id': 'm1', 'variant_id': null, 'kind': 'photo', 'path': 'products/p-ts/blanc.webp', 'position': 1},
        {'id': 'm3', 'variant_id': null, 'kind': 'model_3d', 'path': 'products/p-ts/modele.glb', 'position': 3},
      ],
    },
    {
      'id': 'p-mug',
      'slug': 'mug-blanc',
      'name': 'Mug blanc',
      'description': null,
      'category_id': 'c-mug',
      'position': 1,
      'product_variants': [
        {
          'id': 'v9',
          'sku': 'MUG',
          'size': null,
          'color_name': 'Blanc',
          'color_hex': '#FFFFFF',
          'availability': 'unavailable',
          'position': 1,
        },
      ],
      'product_media': <Map<String, dynamic>>[],
    },
  ],
};
