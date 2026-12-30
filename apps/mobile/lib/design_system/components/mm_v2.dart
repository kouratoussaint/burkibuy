import 'package:material_ui/material_ui.dart';

import 'mm_tone.dart';

import '../tokens.g.dart';

/// Composants du système de design v2 (lot 10.1, maquettes validées D27/D30).
///
/// Règles : un prix n'est jamais tronqué ; les hauteurs se calculent avec la taille de texte du téléphone, pour
/// qu'une grille garde des cartes alignées même en caractères agrandis.

/// 4000 → « 4 000 » (espace fine insécable), sans devise.
String mmAmount(num amount) {
  final s = amount.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0 && s[i - 1] != '-') b.write(' ');
    b.write(s[i]);
  }
  return b.toString();
}

/// Texte agrandi dans les réglages du téléphone : les écrans serrés passent alors sur plusieurs lignes.
bool mmBigText(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 11.5;

/// Hauteur d'une ligne de texte de [size] px, à la taille de texte du téléphone.
double mmLineHeight(BuildContext context, double size, {double height = 1.3}) =>
    MediaQuery.textScalerOf(context).scale(size) * height;

enum MmPriceSize {
  /// Carte article (16 px).
  card(16, 11),

  /// Petite carte des ventes flash (14 px).
  small(14, 11),

  /// Fiche article (28 px).
  hero(28, 15);

  const MmPriceSize(this.amount, this.currency);
  final double amount;
  final double currency;
}

/// Prix v2 : « 4 000 F » (montant en gras, devise plus petite) ; dessous, l'ancien prix barré et la remise
/// ([discount], « −1 000 F » ou « −20 % » selon le réglage de la boutique ; rien si null).
/// La seconde ligne est réservée même sans promotion, pour aligner les cartes. Le montant réduit sa taille plutôt
/// que d'être coupé.
class MmPrice extends StatelessWidget {
  const MmPrice({
    super.key,
    required this.current,
    this.regular,
    this.fromPrefix = false,
    this.size = MmPriceSize.card,
    this.reserveSecondLine = true,
    this.inline = false,
    this.discount,
    this.short = false,
  });

  final int current;

  /// Carte d'article : « 6 000 F », en rouge pendant une promotion.
  final bool short;

  /// Remise affichée après l'ancien prix (pastille orange sur la fiche) ; null : pas de remise affichée.
  final String? discount;

  /// Prix habituel ; une promotion s'affiche quand il est supérieur à [current].
  final int? regular;

  /// « Dès » quand le prix dépend de la variante.
  final bool fromPrefix;
  final MmPriceSize size;
  final bool reserveSecondLine;

  /// Ancien prix et remise sur la même ligne (fiche article).
  final bool inline;

  bool get onPromo => regular != null && regular! > current;

  /// Hauteur totale (deux lignes), pour réserver la place dans une carte.
  static double extent(BuildContext context, {MmPriceSize size = MmPriceSize.card}) =>
      mmLineHeight(context, size.amount, height: 1.2) + mmLineHeight(context, 12);

  @override
  Widget build(BuildContext context) {
    final promoColor = onPromo ? MmColors.discount : MmColors.ink;
    final color = short || size == MmPriceSize.hero ? promoColor : MmColors.ink;
    const unit = 'F';
    final main = SizedBox(
      height: mmLineHeight(context, size.amount, height: 1.2),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text.rich(
          TextSpan(
            style: TextStyle(fontSize: size.amount, height: 1.2),
            children: [
              if (fromPrefix)
                TextSpan(
                  text: 'Dès ',
                  style: TextStyle(fontSize: size.currency, fontWeight: FontWeight.w500, color: MmColors.inkMuted),
                ),
              TextSpan(
                text: mmAmount(current),
                style: TextStyle(
                  fontFamily: size == MmPriceSize.hero ? MmFonts.heading : null,
                  fontSize: size.amount,
                  fontWeight: FontWeight.w700,
                  color: color,
                  height: 1.2,
                ),
              ),
              TextSpan(
                text: '\u00A0F',
                style: TextStyle(
                  fontSize: short ? size.amount : size.currency,
                  fontWeight: FontWeight.w700,
                  color: short ? color : MmColors.ink,
                ),
              ),
            ],
          ),
          maxLines: 1,
          semanticsLabel: '${fromPrefix ? 'À partir de ' : ''}${mmAmount(current)} francs CFA',
        ),
      ),
    );
    final second = onPromo
        ? Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${mmAmount(regular!)}\u00A0$unit',
                  style: const TextStyle(color: MmColors.inkMuted, decoration: TextDecoration.lineThrough),
                ),
                if (discount != null && !inline)
                  TextSpan(
                    text: '  $discount',
                    style: const TextStyle(color: MmColors.discount, fontWeight: FontWeight.w700),
                  ),
              ],
            ),
            style: TextStyle(fontSize: short ? 12.5 : (inline ? 14 : 12), height: 1.3),
            maxLines: 1,
            overflow: TextOverflow.fade,
            softWrap: false,
            semanticsLabel:
                'Au lieu de ${mmAmount(regular!)} francs CFA${discount == null ? '' : ', remise $discount'}',
          )
        : null;
    final chip = onPromo && inline && discount != null ? MmDiscountChip(label: discount!, large: true) : null;
    if (inline) {
      return Wrap(spacing: MmSpace.s2, crossAxisAlignment: WrapCrossAlignment.center, children: [main, ?second, ?chip]);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        main,
        // Hauteur fixe : une carte avec ou sans promotion garde la même hauteur.
        if (second != null || reserveSecondLine)
          SizedBox(
            height: mmLineHeight(context, 12),
            child: second == null
                ? null
                : FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: second),
          ),
      ],
    );
  }
}

/// Pastille orange de remise (« −1 000 F » ou « −20 % »), texte #111827 sur orange (D2).
class MmDiscountChip extends StatelessWidget {
  const MmDiscountChip({super.key, required this.label, this.large = false, this.color = MmColors.discount});

  final Color color;

  final String label;
  final bool large;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(horizontal: large ? 7 : 5, vertical: large ? 2 : 1),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(large ? 6 : 5)),
    child: Text(
      label,
      maxLines: 1,
      softWrap: false,
      style: TextStyle(fontSize: large ? 13 : 11, height: 1.3, fontWeight: FontWeight.w700, color: MmColors.onPrimary),
    ),
  );
}

/// « ★ 4,6 · 120 vendus » ; vide (mais de même hauteur) quand il n'y a ni note ni ventes affichables.
/// « 0 vendu », « 12 vendus ».
String mmSold(int n) => '${mmAmount(n)} vendu${n > 1 ? 's' : ''}';

class MmRatingLine extends StatelessWidget {
  const MmRatingLine({super.key, this.average, this.count, this.sold, this.reserve = true, this.stars = false});

  final double? average;

  /// Nombre d'avis, entre parenthèses.
  final int? count;

  /// Ventes déjà filtrées par le réglage de la boutique (seuil, cartes ou fiche) ; null : non affichées.
  final int? sold;
  final bool reserve;

  /// Sans note : cinq étoiles vides, au lieu de rien.
  final bool stars;

  static double extent(BuildContext context) => mmLineHeight(context, 12);

  @override
  Widget build(BuildContext context) {
    final parts = <InlineSpan>[];
    if (average != null) {
      parts
        ..add(
          const WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(Icons.star_rounded, size: 14, color: MmColors.rating),
          ),
        )
        ..add(
          TextSpan(
            text: ' ${average!.toStringAsFixed(1).replaceAll('.', ',')}',
            style: const TextStyle(fontWeight: FontWeight.w700, color: MmColors.ink),
          ),
        );
      if (count != null) parts.add(TextSpan(text: ' ($count)'));
    } else if (stars) {
      parts.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Semantics(
            label: 'Pas encore noté',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 5; i++) const Icon(Icons.star_outline_rounded, size: 13, color: MmColors.rating),
              ],
            ),
          ),
        ),
      );
    }
    if (sold != null) {
      parts.add(TextSpan(text: '${parts.isEmpty ? '' : ' · '}${mmSold(sold!)}'));
    }
    if (parts.isEmpty) return reserve ? SizedBox(height: extent(context)) : const SizedBox.shrink();
    final line = Text.rich(
      TextSpan(children: parts),
      style: const TextStyle(fontSize: 12, height: 1.3, color: MmColors.inkMuted),
      maxLines: 1,
      overflow: TextOverflow.fade,
      softWrap: false,
    );
    final fitted = FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: line);
    return reserve ? SizedBox(height: extent(context), child: fitted) : fitted;
  }
}

enum MmPillKind {
  ok(Color(0xFFD1FAE5), Color(0xFF065F46)),
  warn(Color(0xFFFEF3C7), Color(0xFF92400E)),
  bad(Color(0xFFFEE2E2), Color(0xFF991B1B)),
  info(Color(0xFFDBEAFE), Color(0xFF1E40AF)),
  mute(Color(0xFFF3F4F6), Color(0xFF374151)),
  orange(MmColors.iconTint, Color(0xFF1F4D25));

  const MmPillKind(this.background, this.foreground);
  final Color background;
  final Color foreground;
}

/// Pastille de statut : point de couleur (ou icône de la notion) + libellé, jamais la couleur seule. La seule pastille
/// des deux consoles depuis le lot C5.
class MmStatusPill extends StatelessWidget {
  const MmStatusPill({super.key, required this.label, this.kind = MmPillKind.mute, this.icon});

  final String label;
  final MmPillKind kind;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(color: kind.background, borderRadius: BorderRadius.circular(999)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null)
          Icon(icon, size: 14, color: kind.foreground)
        else
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: kind.foreground, shape: BoxShape.circle),
          ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kind.foreground),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}

/// Bloc de chargement (squelette) qui respire doucement ; remplace les indicateurs tournants dans les listes.
class MmSkeleton extends StatefulWidget {
  const MmSkeleton({super.key, this.width, this.height = 12, this.radius = 6});

  final double? width;
  final double height;
  final double radius;

  @override
  State<MmSkeleton> createState() => _MmSkeletonState();
}

class _MmSkeletonState extends State<MmSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    Widget box(double t) => Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: Color.lerp(const Color(0xFFEEF0F3), const Color(0xFFF7F8FA), t),
        borderRadius: BorderRadius.circular(widget.radius),
      ),
    );
    if (reduce) return box(0);
    return Semantics(
      label: 'Chargement',
      child: AnimatedBuilder(animation: _c, builder: (_, _) => box(_c.value)),
    );
  }
}

/// État vide ou d'erreur v2 : pastille, titre, explication, action facultative.
class MmEmptyState extends StatelessWidget {
  const MmEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.iconBackground = MmColors.iconTint,
    this.iconColor = MmColors.ink,
    this.actionIcon,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Couleurs de l'icône selon son sens (lot C1) : rouge pour une erreur, bleu pour une information.
  final Color iconBackground;
  final Color iconColor;
  final IconData? actionIcon;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MmSpace.s6, vertical: MmSpace.s8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: iconBackground, borderRadius: BorderRadius.circular(20)),
            child: Icon(icon, size: 30, color: iconColor),
          ),
          const SizedBox(height: MmSpace.s3),
          Text(
            title,
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            textAlign: TextAlign.center,
          ),
          if (message != null) ...[
            const SizedBox(height: MmSpace.s1),
            Text(
              message!,
              style: text.bodyMedium?.copyWith(color: MmColors.inkMuted),
              textAlign: TextAlign.center,
            ),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: MmSpace.s4),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: MmColors.primary,
                foregroundColor: MmColors.onPrimary,
                minimumSize: const Size(0, 44),
              ),
              onPressed: onAction,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (actionIcon != null) ...[Icon(actionIcon, size: 20), const SizedBox(width: 8)],
                  Flexible(
                    child: Text(actionLabel!, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Section blanche v2 : titre en Poppins, lien « Tout voir › » facultatif.
class MmSection extends StatelessWidget {
  const MmSection({
    super.key,
    required this.title,
    required this.child,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.fromLTRB(14, 12, 14, 14),
    this.margin = const EdgeInsets.fromLTRB(10, 8, 10, 0),
  });

  final Widget title;
  final Widget child;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: DefaultTextStyle.merge(
                  style: text.titleMedium?.copyWith(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600),
                  child: title,
                ),
              ),
              if (actionLabel != null)
                TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(foregroundColor: MmColors.inkMuted, minimumSize: const Size(44, 44)),
                  child: Text('$actionLabel ›', style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
            ],
          ),
          const SizedBox(height: MmSpace.s2),
          child,
        ],
      ),
    );
  }
}

/// Entrée de la barre du bas v2.
typedef MmNavItem = ({IconData icon, IconData selected, String label, int badge});

/// Barre du bas v2, commune à l'espace client et à la console : fond blanc, icône active orange, libellé actif
/// noir gras (contraste AA), pastille orange de nombre. Hauteur 64, cibles de 48 dp minimum.
class MmBottomNav extends StatelessWidget {
  const MmBottomNav({super.key, required this.items, required this.selectedIndex, required this.onSelected});

  final List<MmNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  Widget _icon(MmNavItem d, Widget icon) => d.badge > 0
      ? Badge(
          label: Text(d.badge > 99 ? '99+' : '${d.badge}', style: const TextStyle(fontWeight: FontWeight.w700)),
          backgroundColor: MmColors.brandYellow,
          textColor: MmColors.ink,
          child: icon,
        )
      : icon;

  @override
  Widget build(BuildContext context) => NavigationBarTheme(
    data: NavigationBarThemeData(
      backgroundColor: MmColors.surface,
      indicatorColor: Colors.transparent,
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: MediaQuery.sizeOf(context).width < 350 ? 10 : 11,
          letterSpacing: 0,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? MmColors.ink : MmColors.inkMuted,
        ),
      ),
    ),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: MmColors.border)),
      ),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1,
        child: NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: onSelected,
          destinations: [
            for (final d in items)
              NavigationDestination(
                icon: _icon(d, Icon(d.icon, color: MmColors.inkMuted)),
                selectedIcon: _icon(d, Icon(d.selected, color: MmColors.primary)),
                label: d.label,
                tooltip: d.badge > 0 ? '${d.label}, ${d.badge}' : d.label,
              ),
          ],
        ),
      ),
    ),
  );
}

/// Barre du bas du design mixte (maquettes KM, validées le 27/12/2026) : cinq entrées, celle du milieu en gros bouton
/// rond vert à icône jaune, posé au-dessus de la barre. L'entrée active est en vert.
class MmCenterNav extends StatelessWidget {
  const MmCenterNav({super.key, required this.items, required this.selectedIndex, required this.onSelected});

  /// Cinq entrées ; la troisième est le bouton central.
  final List<MmNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final small = MediaQuery.sizeOf(context).width < 350;
    final center = items.length ~/ 2;
    Widget entry(int i) {
      final d = items[i];
      final on = i == selectedIndex;
      final label = Text(
        d.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: small ? 10 : 11.5,
          letterSpacing: 0,
          fontWeight: on ? FontWeight.w700 : FontWeight.w500,
          color: on ? MmColors.primary : MmColors.inkMuted,
        ),
      );
      if (i == center) {
        return Expanded(
          child: Semantics(
            button: true,
            selected: on,
            label: d.label,
            excludeSemantics: true,
            child: GestureDetector(
              key: ValueKey('nav-$i'),
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelected(i),
              child: SizedBox(
                height: 60,
                child: OverflowBox(
                  maxHeight: 100,
                  alignment: Alignment.bottomCenter,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          color: MmColors.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: MmColors.surface, width: 4),
                          boxShadow: const [BoxShadow(color: Color(0x59306E35), blurRadius: 12, offset: Offset(0, 4))],
                        ),
                        child: Icon(on ? d.selected : d.icon, size: 26, color: MmColors.highlight),
                      ),
                      const SizedBox(height: 3),
                      label,
                      const SizedBox(height: 7),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }
      final icon = Icon(on ? d.selected : d.icon, size: 24, color: on ? MmColors.primary : MmColors.inkMuted);
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          label: d.badge > 0 ? '${d.label}, ${d.badge}' : d.label,
          excludeSemantics: true,
          child: InkResponse(
            key: ValueKey('nav-$i'),
            onTap: () => onSelected(i),
            child: SizedBox(
              height: 60,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 4,
                children: [
                  d.badge > 0
                      ? Badge(
                          label: Text('${d.badge > 99 ? '99+' : d.badge}'),
                          backgroundColor: MmColors.brandYellow,
                          textColor: MmColors.ink,
                          child: icon,
                        )
                      : icon,
                  label,
                ],
              ),
            ),
          ),
        ),
      );
    }

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: MmColors.surface,
          border: Border(top: BorderSide(color: MmColors.border)),
          boxShadow: [BoxShadow(color: Color(0x0F111827), blurRadius: 14, offset: Offset(0, -4))],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (var i = 0; i < items.length; i++) entry(i)],
            ),
          ),
        ),
      ),
    );
  }
}

/// État d'erreur v2 : message clair et « Réessayer » (connexion, serveur).
class MmErrorState extends StatelessWidget {
  const MmErrorState({super.key, required this.message, this.onRetry, this.offline = false, this.what});

  final String message;
  final VoidCallback? onRetry;

  /// Icône « hors connexion » plutôt que l'alerte générique.
  final bool offline;

  /// Ce qui ne s'affiche pas (« les commandes ») : titre « Impossible d'afficher les commandes » (lot C1).
  final String? what;

  @override
  Widget build(BuildContext context) => MmEmptyState(
    icon: offline ? Icons.wifi_off_rounded : Icons.warning_amber_rounded,
    iconBackground: offline ? MmTone.mute.background : MmTone.bad.background,
    iconColor: offline ? MmTone.mute.foreground : MmTone.bad.foreground,
    title: offline ? 'Pas de connexion' : (what == null ? 'Un problème est survenu' : 'Impossible d\'afficher $what'),
    message: message,
    actionLabel: onRetry == null ? null : 'Réessayer',
    actionIcon: MmIcons.retry,
    onAction: onRetry,
  );
}

/// Liste en cours de chargement : lignes squelettes (vignette, deux lignes de texte).
class MmListSkeleton extends StatelessWidget {
  const MmListSkeleton({super.key, this.rows = 6, this.thumbnail = true, this.padding = const EdgeInsets.all(16)});

  final int rows;
  final bool thumbnail;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Column(
      spacing: 14,
      children: [
        for (var i = 0; i < rows; i++)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                if (thumbnail) ...[const MmSkeleton(width: 52, height: 52, radius: 10), const SizedBox(width: 12)],
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, c) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        MmSkeleton(width: c.maxWidth * (i.isEven ? .7 : .55)),
                        MmSkeleton(width: c.maxWidth * .4, height: 10),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Message d'erreur lisible : celui de l'application s'il en porte un, sinon [fallback].
final _technical = RegExp(
  r'^\s*[\[{]|is not a subtype|Null check|NoSuchMethod|RangeError|FormatException|does not exist|violates|syntax error|'
  r'Exception:|Error:|\bexpected\b',
);

String mmErrorMessage(Object error, String fallback) {
  try {
    // Réseau coupé : jamais le message technique ni l'adresse du serveur.
    if (RegExp('SocketException|ClientException|HandshakeException|TimeoutException|Failed host lookup|Failed to fetch')
        .hasMatch('$error')) {
      return 'Connexion impossible. Vérifiez votre réseau et réessayez.';
    }
    final m = (error as dynamic).message;
    // Lot C1 : jamais de texte du programme (message technique en anglais) à l'écran.
    if (m is String && m.isNotEmpty && !_technical.hasMatch(m)) return m;
  } catch (_) {}
  return fallback;
}

/// Vrai pour une erreur de réseau (message « connexion »), pour choisir l'icône.
bool mmIsOffline(Object error) => mmErrorMessage(error, '').toLowerCase().contains('connexion');
