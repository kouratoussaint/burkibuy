import 'package:material_ui/material_ui.dart';

import '../../data/catalog_repository.dart';
import '../../domain/catalog_helpers.dart';
import '../../domain/shop_models.dart' show ShopCategory;

/// Catégories d'une liste déroulante : chaque type en retrait sous sa catégorie.
List<DropdownMenuItem<String>> categoryItems(List<CatalogCategory> list, {bool status = false}) => [
  for (final (:item, :depth) in treeOrder(list, id: (c) => c.id, parent: (c) => c.parentId))
    DropdownMenuItem(
      value: item.id,
      child: Padding(
        padding: EdgeInsets.only(left: depth * 16),
        child: Text(
          status && item.status != PublicationStatus.published
              ? '${item.name} (${item.status.label.toLowerCase()})'
              : item.name,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ),
];

/// Même liste, avec les catégories vues par les clients.
List<DropdownMenuItem<String>> shopCategoryItems(List<ShopCategory> list) => [
  for (final (:item, :depth) in treeOrder(list, id: (c) => c.id, parent: (c) => c.parentId))
    DropdownMenuItem(
      value: item.id,
      child: Padding(
        padding: EdgeInsets.only(left: depth * 16),
        child: Text(item.name, overflow: TextOverflow.ellipsis),
      ),
    ),
];
