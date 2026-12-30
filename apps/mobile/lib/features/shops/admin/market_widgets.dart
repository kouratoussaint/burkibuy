import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;

/// Page de la console réservée à un droit : message clair si on ne l'a pas.
class MarketGate extends StatelessWidget {
  const MarketGate({super.key, required this.title, required this.right, required this.allowed, required this.child});

  final String title;
  final String right;
  final bool allowed;
  final Widget child;

  @override
  Widget build(BuildContext context) => allowed
      ? child
      : Scaffold(
          appBar: AppBar(title: Text(title)),
          body: Padding(
            padding: const EdgeInsets.all(MmSizes.pageGutter),
            child: MmBanner(kind: MmBannerKind.info, message: 'Cette page demande le droit « $right ».'),
          ),
        );
}

/// Carte cliquable d'une file : image, texte, chevron.
class MarketCard extends StatelessWidget {
  const MarketCard({super.key, required this.leading, required this.child, this.onTap, this.flat = false});

  final Widget leading;
  final Widget child;
  final VoidCallback? onTap;
  final bool flat;

  @override
  Widget build(BuildContext context) => Material(
    color: flat ? MmColors.fieldOnTile : MmColors.tile,
    borderRadius: BorderRadius.circular(MmRadius.tile),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(child: child),
            if (onTap != null) const Icon(Icons.chevron_right, color: MmColors.inkMuted),
          ],
        ),
      ),
    ),
  );
}

/// Bandeau vert d'une fiche : nom en jaune, précision en blanc, état à droite.
class MarketHero extends StatelessWidget {
  const MarketHero({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.tile)),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
          child: leading,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontFamily: MmFonts.heading,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: MmColors.highlight,
                ),
              ),
              Text(subtitle, style: const TextStyle(fontSize: 13, color: MmColors.onPrimary)),
            ],
          ),
        ),
        const SizedBox(width: 8),
        trailing,
      ],
    ),
  );
}

/// « +226 70 00 00 01 » ; un autre format est laissé tel quel.
String marketPhone(String e164) {
  final m = RegExp(r'^\+226(\d{2})(\d{2})(\d{2})(\d{2})$').firstMatch(e164);
  return m == null ? e164 : '+226 ${m[1]} ${m[2]} ${m[3]} ${m[4]}';
}

/// « Libellé … valeur » sur une ligne.
class MarketLine extends StatelessWidget {
  const MarketLine(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: MmColors.inkMuted)),
      const SizedBox(width: 16),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.right,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );
}

/// Nombre sur fond jaune (compteur à remarquer).
class MarketCount extends StatelessWidget {
  const MarketCount(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 22),
    height: 22,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    alignment: Alignment.center,
    decoration: BoxDecoration(color: MmColors.brandYellow, borderRadius: BorderRadius.circular(11)),
    child: Text(
      '$count',
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: MmColors.ink),
    ),
  );
}

class MarketThumb extends StatelessWidget {
  const MarketThumb({super.key, this.path, this.size = 56, this.icon = Icons.image_outlined});

  final String? path;
  final double size;

  /// Montrée quand il n'y a pas de photo.
  final IconData icon;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: SizedBox.square(
      dimension: size,
      child: path == null
          ? ColoredBox(
              color: MmColors.iconTint,
              child: Icon(icon, color: MmColors.primary),
            )
          : CatalogImage(path: path, decodeWidth: 240),
    ),
  );
}

/// Filtre en pastille, comme dans « Mes articles ».
class MarketChip extends StatelessWidget {
  const MarketChip({super.key, required this.label, required this.selected, required this.onSelected});

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) =>
      ChoiceChip(label: Text(label), selected: selected, onSelected: (_) => onSelected());
}

/// Demande le motif envoyé au vendeur ; null si la personne annule.
Future<String?> askReason(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
  String hint = 'Ex. Produit interdit sur BurkiBuy.',
}) => showDialog<String>(
  context: context,
  builder: (_) => _ReasonDialog(title: title, message: message, confirm: confirm, hint: hint),
);

/// Motifs du retrait d'une bannière (maquette B5-10) ; « Autre motif » ouvre la saisie. null : annulé.
Future<String?> askBannerReason(BuildContext context) async {
  final picked = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: MmColors.tile,
    builder: (_) => const _BannerReasonSheet(),
  );
  if (picked == null || picked.isNotEmpty || !context.mounted) return picked;
  return askReason(
    context,
    title: 'Retirer la bannière ?',
    message: 'Le vendeur reçoit ce motif et peut en ajouter une autre.',
    confirm: 'Retirer',
    hint: 'Ex. Image trop floue.',
  );
}

class _BannerReasonSheet extends StatefulWidget {
  const _BannerReasonSheet();

  @override
  State<_BannerReasonSheet> createState() => _BannerReasonSheetState();
}

class _BannerReasonSheetState extends State<_BannerReasonSheet> {
  static const _reasons = [
    'Image choquante ou interdite',
    'Numéro ou paiement en dehors de BurkiBuy',
    'Image copiée d’une autre marque',
  ];
  String? _value;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Retirer la bannière ?', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          const Text(
            'Elle disparaît tout de suite. Le vendeur reçoit le motif et peut en ajouter une autre.',
            style: TextStyle(color: MmColors.inkMuted),
          ),
          RadioGroup<String>(
            groupValue: _value,
            onChanged: (v) => setState(() => _value = v),
            child: Column(
              children: [
                for (final r in [..._reasons, ''])
                  RadioListTile<String>(
                    key: ValueKey('banner-reason-${r.isEmpty ? 'other' : _reasons.indexOf(r)}'),
                    value: r,
                    contentPadding: EdgeInsets.zero,
                    activeColor: MmColors.primary,
                    title: Text(r.isEmpty ? 'Autre motif' : r),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          MmButton(
            key: const ValueKey('banner-remove-confirm'),
            label: _value == '' ? 'Écrire le motif' : 'Retirer et prévenir le vendeur',
            variant: MmButtonVariant.danger,
            onPressed: _value == null ? null : () => Navigator.pop(context, _value),
          ),
        ],
      ),
    ),
  );
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.title, required this.message, required this.confirm, required this.hint});

  final String title;
  final String message;
  final String confirm;
  final String hint;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('reason'),
            controller: _reason,
            autofocus: true,
            minLines: 5,
            maxLines: 8,
            maxLength: 300,
            decoration: InputDecoration(hintText: widget.hint),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      TextButton(
        key: const ValueKey('reason-confirm'),
        style: TextButton.styleFrom(foregroundColor: MmPillKind.bad.foreground),
        onPressed: _reason.text.trim().isEmpty ? null : () => Navigator.pop(context, _reason.text.trim()),
        child: Text(widget.confirm),
      ),
    ],
  );
}
