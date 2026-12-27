/// Choix du client et caractéristiques d'un article, selon son type de produit (B72, maquettes V6).
library;

/// Valeur d'un choix (« 512 Go », « Noir ») ; [hex] pour une couleur ; [from] = ancien nom d'une valeur renommée.
class ChoiceValue {
  const ChoiceValue(this.value, {this.hex, this.from});

  factory ChoiceValue.fromJson(Object? j) => switch (j) {
    final String s => ChoiceValue(s),
    final Map<dynamic, dynamic> m => ChoiceValue('${m['value'] ?? ''}', hex: m['hex'] as String?),
    _ => const ChoiceValue(''),
  };

  final String value;
  final String? hex;
  final String? from;

  Map<String, dynamic> toJson() => {'value': value, 'hex': ?hex, if (from != null && from != value) 'from': from};

  ChoiceValue copyWith({String? hex}) => ChoiceValue(value, hex: hex ?? this.hex, from: from);
}

/// Choix proposé au client (Stockage, RAM, Couleur, Taille, Poids…). [price] : le prix change selon ce choix.
class ProductChoice {
  const ProductChoice({required this.name, this.color = false, this.price = false, this.values = const []});

  factory ProductChoice.fromJson(Map<String, dynamic> j) => ProductChoice(
    name: j['name'] as String,
    color: j['color'] as bool? ?? false,
    price: j['price'] as bool? ?? false,
    values: [for (final v in (j['values'] as List? ?? const [])) ChoiceValue.fromJson(v)],
  );

  final String name;
  final bool color;
  final bool price;
  final List<ChoiceValue> values;

  String get key => name.toLowerCase();

  Map<String, dynamic> toJson() => {
    'name': name,
    'color': color,
    'price': price,
    'values': [for (final v in values) v.toJson()],
  };
}

/// Prix d'une combinaison des choix qui changent le prix ; null = prix de l'article.
class ComboPrice {
  const ComboPrice({required this.values, this.price, this.available = true});

  factory ComboPrice.fromJson(Map<String, dynamic> j) => ComboPrice(
    values: [for (final v in (j['values'] as List? ?? const [])) '$v'],
    price: (j['price'] as num?)?.toInt(),
    available: j['available'] as bool? ?? true,
  );

  final List<String> values;
  final int? price;
  final bool available;

  String get key => values.map((v) => v.toLowerCase()).join('|');

  Map<String, dynamic> toJson() => {'values': values, 'price': price, 'available': available};
}

/// Caractéristique affichée sur la fiche (État : Neuf).
class ProductFeature {
  const ProductFeature(this.name, this.value);

  factory ProductFeature.fromJson(Map<String, dynamic> j) => ProductFeature('${j['name']}', '${j['value'] ?? ''}');

  final String name;
  final String value;

  Map<String, dynamic> toJson() => {'name': name, 'value': value};
}

/// Caractéristique d'un modèle : liste de valeurs ou texte libre, éventuellement obligatoire.
class TemplateFeature {
  const TemplateFeature({required this.name, this.list = false, this.required = false, this.values = const []});

  factory TemplateFeature.fromJson(Map<String, dynamic> j) => TemplateFeature(
    name: j['name'] as String,
    list: j['list'] as bool? ?? false,
    required: j['required'] as bool? ?? false,
    values: [for (final v in (j['values'] as List? ?? const [])) ChoiceValue.fromJson(v).value],
  );

  final String name;
  final bool list;
  final bool required;
  final List<String> values;

  Map<String, dynamic> toJson() => {
    'name': name,
    'list': list,
    'required': required,
    'values': [for (final v in values) v],
  };
}

/// Modèle d'un type de produit (réglé dans la console) ; [inheritedFrom] : repris de la catégorie.
class TypeTemplate {
  const TypeTemplate({this.choices = const [], this.features = const [], this.inheritedFrom});

  factory TypeTemplate.fromJson(Map<String, dynamic> j) => TypeTemplate(
    inheritedFrom: j['inherited_from'] as String?,
    choices: [for (final c in (j['choices'] as List? ?? const [])) ProductChoice.fromJson(c as Map<String, dynamic>)],
    features: [
      for (final f in (j['features'] as List? ?? const [])) TemplateFeature.fromJson(f as Map<String, dynamic>),
    ],
  );

  static const empty = TypeTemplate();

  final List<ProductChoice> choices;
  final List<TemplateFeature> features;
  final String? inheritedFrom;

  Map<String, dynamic> toJson() => {
    'choices': [for (final c in choices) c.toJson()],
    'features': [for (final f in features) f.toJson()],
  };
}

/// Valeur d'une combinaison (« RAM : 12 Go »).
typedef VariantOption = ({String name, String value, String? hex, bool color});

List<VariantOption> parseVariantOptions(Object? j) => [
  for (final e in (j as List? ?? const []))
    if (e is Map)
      (name: '${e['name']}', value: '${e['value']}', hex: e['hex'] as String?, color: e['color'] as bool? ?? false),
];

List<Map<String, dynamic>> variantOptionsJson(List<VariantOption> options) => [
  for (final o in options) {'name': o.name, 'value': o.value, 'hex': ?o.hex, if (o.color) 'color': true},
];

/// Toutes les combinaisons des valeurs [lists] (dans l'ordre) : [[a, x], [a, y], [b, x]…].
List<List<String>> combinations(List<List<String>> lists) {
  var out = <List<String>>[[]];
  for (final l in lists) {
    out = [
      for (final c in out)
        for (final v in l) [...c, v],
    ];
  }
  return out;
}
