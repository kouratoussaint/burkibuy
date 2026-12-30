import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_tone.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../shop_options.dart';
import '../../shops.dart';

/// Ligne d'un menu : icône teintée, titre, valeur du moment, flèche (maquettes L4-1 et L4-5).
class OptionRow extends StatelessWidget {
  const OptionRow({
    super.key,
    required this.icon,
    required this.tone,
    required this.label,
    required this.onTap,
    this.value,
    this.badge = 0,
    this.divider = true,
  });

  final IconData icon;
  final MmTone tone;
  final String label;
  final String? value;

  /// Nombre à traiter, en jaune.
  final int badge;
  final VoidCallback onTap;
  final bool divider;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: divider ? const Border(top: BorderSide(color: MmColors.border)) : null,
      ),
      child: Row(
        children: [
          MmToneIcon(icon, tone: tone),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (value != null)
                  Text(
                    value!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                  ),
              ],
            ),
          ),
          if (badge > 0) ...[
            const SizedBox(width: 8),
            Container(
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              padding: const EdgeInsets.symmetric(horizontal: 7),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: MmColors.brandYellow, borderRadius: BorderRadius.circular(12)),
              child: Text('$badge', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ),
          ],
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right, size: 20, color: MmColors.inkMuted),
        ],
      ),
    ),
  );
}

/// Ligne d'un réglage avec sa commande à droite.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
    this.divider = true,
  });

  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool divider;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: divider ? const Border(top: BorderSide(color: MmColors.border)) : null,
    ),
    child: SwitchListTile(
      contentPadding: EdgeInsets.zero,
      activeTrackColor: MmColors.primary,
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
      subtitle: hint == null ? null : Text(hint!, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
      value: value,
      onChanged: onChanged,
    ),
  );
}

/// Bouton principal posé en bas de la page.
class BottomAction extends StatelessWidget {
  const BottomAction({super.key, required this.label, required this.onPressed, this.icon, this.loading = false});

  final String label;
  final IconData? icon;
  final bool loading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: const BoxDecoration(
        color: MmColors.tile,
        border: Border(top: BorderSide(color: MmColors.border)),
      ),
      child: MmButton(label: label, icon: icon, loading: loading, onPressed: onPressed),
    ),
  );
}

/// Attente, erreur ou contenu d'une page.
class OptionBody<T> extends StatelessWidget {
  const OptionBody({super.key, required this.value, required this.retry, required this.builder});

  final AsyncValue<T> value;
  final VoidCallback retry;
  final Widget Function(T) builder;

  @override
  Widget build(BuildContext context) => switch (value) {
    AsyncValue(value: final v?) => builder(v),
    AsyncError(:final error) => MmErrorState(
      message: mmErrorMessage(error, 'Chargement impossible.'),
      offline: mmIsOffline(error),
      onRetry: retry,
    ),
    _ => const MmListSkeleton(rows: 4, thumbnail: false),
  };
}

/// Lance une action, relit la boutique, dit ce qui a été fait ; vrai si tout s'est bien passé.
Future<bool> runOption(BuildContext context, WidgetRef ref, Future<void> Function() action, String done) async {
  try {
    await action();
    ref
      ..invalidate(shopOptionsProvider)
      ..invalidate(myShopProvider);
    if (context.mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    return true;
  } catch (e) {
    if (context.mounted) MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
    return false;
  }
}

/// Feuille du bas, toujours au-dessus du clavier.
Future<T?> showOptionSheet<T>(BuildContext context, String title, WidgetBuilder builder) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: MmColors.tile,
  builder: (c) => Padding(
    padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(c).bottom),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(tooltip: 'Fermer', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(c)),
            ],
          ),
          const SizedBox(height: 6),
          builder(c),
        ],
      ),
    ),
  ),
);

Future<bool> confirmOption(BuildContext context, String title, String text, String confirm) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Retour')),
          FilledButton(
            key: const ValueKey('option-confirm'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(confirm),
          ),
        ],
      ),
    ) ??
    false;
