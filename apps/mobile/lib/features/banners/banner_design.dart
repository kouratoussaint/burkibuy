import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../design_system/tokens.g.dart';
import '../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../orders/presentation/order_parts.dart' show mmF;

/// Modèles de bannières (lot 4) : l'accueil de BurkiBuy en a huit, une boutique en a cinq.
enum BannerTemplate {
  promo('promo', 'Promo', 'yellow'),
  fresh('new', 'Nouveautés', 'mint'),
  star('star', 'Article vedette', 'green'),
  holiday('holiday', 'Fêtes', 'red'),
  delivery('delivery', 'Livraison', 'blue'),
  shop('shop', 'Boutique du moment', 'white'),
  category('category', 'Catégorie', 'sand'),
  notice('notice', 'Annonce', 'ink');

  const BannerTemplate(this.db, this.label, this.color);
  final String db;
  final String label;

  /// Couleur de départ.
  final String color;

  static BannerTemplate? parse(Object? v) => values.where((t) => t.db == v).firstOrNull;

  /// Modèles proposés à un vendeur.
  static const seller = [promo, fresh, star, holiday, notice];
}

const bannerColors = <String, ({String label, Color background, Color ink, Color accent, Color buttonInk})>{
  'yellow': (
    label: 'Jaune',
    background: MmColors.brandYellow,
    ink: Color(0xFF14361A),
    accent: Color(0xFF14361A),
    buttonInk: Colors.white,
  ),
  'green': (
    label: 'Vert',
    background: Color(0xFF14361A),
    ink: Colors.white,
    accent: MmColors.brandYellow,
    buttonInk: MmColors.ink,
  ),
  'red': (
    label: 'Rouge',
    background: Color(0xFF8F1D1D),
    ink: Colors.white,
    accent: MmColors.brandYellow,
    buttonInk: MmColors.ink,
  ),
  'blue': (
    label: 'Bleu',
    background: Color(0xFFDBEAFE),
    ink: Color(0xFF1E3A8A),
    accent: Color(0xFF1E3A8A),
    buttonInk: Colors.white,
  ),
  'sand': (
    label: 'Sable',
    background: Color(0xFFFDE9D9),
    ink: Color(0xFF7C2D12),
    accent: Color(0xFF7C2D12),
    buttonInk: Colors.white,
  ),
  'white': (
    label: 'Blanc',
    background: Colors.white,
    ink: MmColors.ink,
    accent: MmColors.primary,
    buttonInk: Colors.white,
  ),
  'mint': (
    label: 'Vert clair',
    background: Color(0xFFE2EFE3),
    ink: Color(0xFF14361A),
    accent: MmColors.primary,
    buttonInk: Colors.white,
  ),
  'ink': (
    label: 'Noir',
    background: MmColors.ink,
    ink: Colors.white,
    accent: MmColors.brandYellow,
    buttonInk: MmColors.ink,
  ),
};

const bannerOccasions = <String, ({String label, String title, IconData icon})>{
  'year_end': (label: 'Fin d’année', title: 'Joyeuses fêtes', icon: Icons.card_giftcard),
  'tabaski': (label: 'Tabaski', title: 'Bonne fête de Tabaski', icon: Icons.mosque_outlined),
  'ramadan': (label: 'Ramadan', title: 'Bon Ramadan', icon: Icons.nightlight_outlined),
  'women': (label: '8 mars', title: 'Bonne fête du 8 mars', icon: Icons.local_florist_outlined),
  'school': (label: 'Rentrée', title: 'C’est la rentrée', icon: Icons.backpack_outlined),
};

typedef BannerProduct = ({String id, String name, String? thumb, int? price});

/// Une bannière faite d'un modèle : ce que l'on enregistre ([toJson]) et ce qu'il faut pour la dessiner.
class BannerDesign {
  const BannerDesign({
    required this.template,
    this.title,
    this.text,
    this.button,
    required this.color,
    this.occasion = 'year_end',
    this.percent,
    this.endsAt,
    this.productIds = const [],
    this.shopId,
    this.link,
    this.products = const [],
    this.shop,
  });

  factory BannerDesign.start(BannerTemplate t, {bool seller = false}) => BannerDesign(
    template: t,
    color: t.color,
    title: switch (t) {
      BannerTemplate.fresh => 'Nouveautés de la semaine',
      BannerTemplate.holiday => bannerOccasions['year_end']!.title,
      BannerTemplate.delivery => 'Livré vite chez vous',
      _ => null,
    },
    text: switch (t) {
      BannerTemplate.promo => 'sur une sélection d’articles',
      BannerTemplate.holiday => 'Trouvez vos cadeaux ici',
      _ => null,
    },
    button: switch (t) {
      BannerTemplate.fresh => 'Découvrir',
      BannerTemplate.holiday => 'Choisir un cadeau',
      BannerTemplate.delivery => 'Commander',
      BannerTemplate.shop => 'Voir la boutique',
      BannerTemplate.category => 'Voir la catégorie',
      _ => null,
    },
    percent: t == BannerTemplate.promo ? 20 : null,
    link: switch (t) {
      BannerTemplate.promo => 'promo',
      BannerTemplate.fresh || BannerTemplate.holiday => 'newest',
      BannerTemplate.star => 'product',
      _ => 'none',
    },
  );

  static BannerDesign? fromJson(Map<String, dynamic>? j) {
    final t = BannerTemplate.parse(j?['template']);
    if (j == null || t == null) return null;
    final shop = j['shop'] as Map<String, dynamic>?;
    return BannerDesign(
      template: t,
      title: j['title'] as String?,
      text: j['text'] as String?,
      button: j['button'] as String?,
      color: bannerColors.containsKey(j['color']) ? j['color'] as String : t.color,
      occasion: bannerOccasions.containsKey(j['occasion']) ? j['occasion'] as String : 'year_end',
      percent: (j['percent'] as num?)?.toInt(),
      endsAt: DateTime.tryParse(j['ends_at'] as String? ?? '')?.toLocal(),
      productIds: [for (final p in j['product_ids'] as List? ?? const []) p as String],
      shopId: j['shop_id'] as String?,
      link: j['link'] as String?,
      products: [
        for (final p in (j['products'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            id: p['id'] as String,
            name: p['name'] as String,
            thumb: p['thumb'] as String?,
            price: (p['price'] as num?)?.toInt(),
          ),
      ],
      shop: shop == null
          ? null
          : (
              id: shop['id'] as String,
              name: shop['name'] as String,
              logo: shop['logo_path'] as String?,
              rating: (shop['rating'] as num?)?.toDouble(),
              reviews: (shop['reviews'] as num? ?? 0).toInt(),
            ),
    );
  }

  final BannerTemplate template;
  final String? title;
  final String? text;
  final String? button;
  final String color;
  final String occasion;
  final int? percent;
  final DateTime? endsAt;
  final List<String> productIds;
  final String? shopId;

  /// Page ouverte depuis la bannière d'une boutique : none, promo, newest ou product.
  final String? link;
  final List<BannerProduct> products;
  final ({String id, String name, String? logo, double? rating, int reviews})? shop;

  /// Titre toujours rempli : la bannière en a besoin pour les anciennes versions de l'application et les lecteurs d'écran.
  String get heading => switch (template) {
    BannerTemplate.promo => '−${percent ?? 0} %',
    BannerTemplate.star => title ?? products.firstOrNull?.name ?? 'Article vedette',
    BannerTemplate.shop => shop?.name ?? 'Boutique du moment',
    _ => title ?? template.label,
  };

  BannerDesign copyWith({
    String? Function()? title,
    String? Function()? text,
    String? Function()? button,
    String? color,
    String? occasion,
    int? Function()? percent,
    DateTime? Function()? endsAt,
    List<BannerProduct>? products,
    ({String id, String name, String? logo, double? rating, int reviews})? shop,
    String? link,
  }) => BannerDesign(
    template: template,
    title: title == null ? this.title : title(),
    text: text == null ? this.text : text(),
    button: button == null ? this.button : button(),
    color: color ?? this.color,
    occasion: occasion ?? this.occasion,
    percent: percent == null ? this.percent : percent(),
    endsAt: endsAt == null ? this.endsAt : endsAt(),
    productIds: products == null ? productIds : [for (final p in products) p.id],
    products: products ?? this.products,
    shopId: shop?.id ?? shopId,
    shop: shop ?? this.shop,
    link: link ?? this.link,
  );

  Map<String, Object?> toJson() => {
    'template': template.db,
    'title': ?title,
    'text': ?text,
    'button': ?button,
    'color': color,
    if (template == BannerTemplate.holiday) 'occasion': occasion,
    'percent': ?percent,
    'ends_at': ?endsAt?.toUtc().toIso8601String(),
    'product_ids': productIds,
    if (template == BannerTemplate.shop) 'shop_id': shopId,
    'link': ?link,
  };
}

/// Dessine une bannière à la largeur donnée (3 × 1, ou plus haute si son cadre l'est).
class DesignBanner extends StatelessWidget {
  const DesignBanner(this.design, {super.key, this.onTap, this.fill = false});

  final BannerDesign design;
  final VoidCallback? onTap;

  /// Prend toute la hauteur de son cadre (défilé de l'accueil).
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final banner = LayoutBuilder(
      builder: (context, c) => MediaQuery.withNoTextScaling(child: _Art(design, c.maxWidth / 100)),
    );
    return Semantics(
      button: onTap != null,
      image: onTap == null,
      label: [design.heading, ?design.text].join('. '),
      excludeSemantics: true,
      child: Material(
        color: bannerColors[design.color]!.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MmRadius.lg),
          side: const BorderSide(color: MmColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: fill ? banner : AspectRatio(aspectRatio: 3, child: banner),
        ),
      ),
    );
  }
}

class _Art extends StatelessWidget {
  const _Art(this.d, this.u);

  final BannerDesign d;

  /// Un centième de la largeur.
  final double u;

  @override
  Widget build(BuildContext context) {
    final c = bannerColors[d.color]!;
    Widget title(String t, double size, {Color? color, int lines = 2}) => Text(
      t,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: MmFonts.heading,
        fontWeight: FontWeight.w700,
        fontSize: size * u,
        height: 1.1,
        color: color ?? c.ink,
      ),
    );
    Widget line(String t, {double size = 3.1}) => Text(
      t,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: size * u, height: 1.25, color: c.ink),
    );
    Widget photo(BannerProduct? p, double size) => Container(
      width: size * u,
      height: size * u,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(2 * u),
        border: d.color == 'white' ? Border.all(color: MmColors.border) : null,
      ),
      child: p?.thumb == null
          ? Icon(Icons.image_outlined, color: MmColors.disabled, size: size * u * .4)
          : CatalogImage(path: p!.thumb, decodeWidth: 400, fit: BoxFit.contain),
    );
    final button = d.button == null
        ? null
        : Container(
            margin: EdgeInsets.only(top: u),
            padding: EdgeInsets.symmetric(horizontal: 2.6 * u, vertical: 1.1 * u),
            decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(1.4 * u)),
            child: Text(
              d.button!,
              maxLines: 1,
              style: TextStyle(fontSize: 2.8 * u, fontWeight: FontWeight.w700, color: c.buttonInk),
            ),
          );
    // Un texte trop long rétrécit au lieu de sortir du cadre.
    Widget words(List<Widget?> children) => LayoutBuilder(
      builder: (context, b) => Align(
        alignment: Alignment.centerLeft,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: b.maxWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: u,
              children: children.nonNulls.toList(),
            ),
          ),
        ),
      ),
    );
    Widget split(List<Widget?> left, Widget? right, {int flex = 54}) => Row(
      children: [
        Expanded(
          flex: flex,
          child: Padding(
            padding: EdgeInsets.only(left: 4.5 * u, right: u),
            child: words(left),
          ),
        ),
        if (right != null)
          Expanded(
            flex: 100 - flex,
            child: Center(child: right),
          ),
      ],
    );
    final p = d.products;
    BannerProduct? at(int i) => i < p.length ? p[i] : null;
    Widget trio(double a, double b) => Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 1.6 * u,
      children: [for (final (i, x) in p.take(3).indexed) photo(x, i == 1 ? b : a)],
    );
    Widget band(Widget child) => Stack(
      fit: StackFit.expand,
      children: [
        child,
        Align(
          alignment: Alignment.bottomCenter,
          child: CustomPaint(size: Size(100 * u, 1.8 * u), painter: const DanfaniBand()),
        ),
      ],
    );
    return switch (d.template) {
      BannerTemplate.promo => split([
        title('−${d.percent ?? 0} %', 12, lines: 1),
        if (d.text != null) line(d.text!),
        if (d.endsAt != null) BannerCountdown(until: d.endsAt!, unit: u),
      ], p.isEmpty ? Icon(Icons.percent_rounded, size: 24 * u, color: c.accent) : photo(at(0), 27)),
      BannerTemplate.fresh => split(
        [title(d.title ?? 'Nouveautés', 5.2, lines: 3), button],
        p.isEmpty ? Icon(Icons.auto_awesome_outlined, size: 22 * u, color: c.accent) : trio(15, 20),
        flex: p.isEmpty ? 60 : 40,
      ),
      BannerTemplate.star => Row(
        children: [
          Expanded(
            flex: 55,
            child: Padding(
              padding: EdgeInsets.only(left: 4.5 * u, right: 2 * u),
              child: words([
                line(d.text ?? 'Article vedette', size: 2.9),
                title(d.title ?? at(0)?.name ?? 'Choisissez un article', 5),
                if (at(0)?.price != null) title(mmF(at(0)!.price!), 6, color: c.accent, lines: 1),
              ]),
            ),
          ),
          Expanded(
            flex: 45,
            child: Container(
              padding: EdgeInsets.all(1.6 * u),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.horizontal(left: Radius.circular(14 * u)),
              ),
              child: at(0)?.thumb == null
                  ? Icon(Icons.image_outlined, color: MmColors.disabled, size: 10 * u)
                  : CatalogImage(path: at(0)!.thumb, decodeWidth: 500, fit: BoxFit.contain),
            ),
          ),
        ],
      ),
      BannerTemplate.holiday => band(
        split(
          [title(d.title ?? '', 6), if (d.text != null) line(d.text!), button],
          p.isEmpty ? Icon(bannerOccasions[d.occasion]!.icon, size: 22 * u, color: c.accent) : photo(at(0), 25),
          flex: 60,
        ),
      ),
      BannerTemplate.delivery => split(
        [title(d.title ?? '', 5.4), if (d.text != null) line(d.text!), button],
        Icon(Icons.local_shipping_outlined, size: 25 * u, color: c.accent),
        flex: 60,
      ),
      BannerTemplate.shop => band(
        split(
          [
            title(d.shop?.name ?? 'Choisissez une boutique', 5),
            if ((d.shop?.reviews ?? 0) > 0)
              line('${'${d.shop!.rating}'.replaceAll('.', ',')} sur 5, ${d.shop!.reviews} avis', size: 2.7),
            button,
          ],
          p.isEmpty ? Icon(Icons.storefront_outlined, size: 22 * u, color: c.accent) : trio(15, 15),
          flex: p.isEmpty ? 60 : 44,
        ),
      ),
      BannerTemplate.category => split([
        title(d.title ?? '', 6),
        if (d.text != null) line(d.text!),
        button,
      ], p.isEmpty ? Icon(Icons.category_outlined, size: 22 * u, color: c.accent) : photo(at(0), 26)),
      BannerTemplate.notice => split(
        [title(d.title ?? '', 5.6), if (d.text != null) line(d.text!)],
        Icon(Icons.campaign_outlined, size: 14 * u, color: c.accent),
        flex: 78,
      ),
    };
  }
}

/// Bande tissée, comme sur un faso danfani.
class DanfaniBand extends CustomPainter {
  const DanfaniBand();

  static const _threads = [
    (6.0, MmColors.brandYellow),
    (3.0, Color(0xFF14361A)),
    (3.0, Colors.white),
    (3.0, Color(0xFFB91C1C)),
    (5.0, Color(0xFF14361A)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    var x = 0.0;
    for (var i = 0; x < size.width; i++) {
      final (w, color) = _threads[i % _threads.length];
      canvas.drawRect(Rect.fromLTWH(x, 0, w, size.height), Paint()..color = color);
      x += w;
    }
  }

  @override
  bool shouldRepaint(DanfaniBand old) => false;
}

/// Jours, heures et minutes avant la fin ; se met à jour chaque minute.
class BannerCountdown extends StatefulWidget {
  const BannerCountdown({super.key, required this.until, required this.unit});

  final DateTime until;
  final double unit;

  @override
  State<BannerCountdown> createState() => _BannerCountdownState();
}

class _BannerCountdownState extends State<BannerCountdown> {
  late final Timer _timer = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _timer.isActive;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.until.difference(DateTime.now());
    final d = left.isNegative ? Duration.zero : left;
    final u = widget.unit;
    Widget cell(int n, String label) => Container(
      width: 8 * u,
      padding: EdgeInsets.symmetric(vertical: .7 * u),
      decoration: BoxDecoration(color: const Color(0xFF14361A), borderRadius: BorderRadius.circular(1.2 * u)),
      child: Column(
        children: [
          Text(
            '$n',
            style: TextStyle(fontSize: 3.8 * u, height: 1.1, fontWeight: FontWeight.w700, color: MmColors.brandYellow),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 2.2 * u, height: 1.1, color: Colors.white),
          ),
        ],
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: u,
      children: [
        cell(d.inDays, d.inDays > 1 ? 'jours' : 'jour'),
        cell(d.inHours % 24, 'h'),
        cell(d.inMinutes % 60, 'min'),
      ],
    );
  }
}
