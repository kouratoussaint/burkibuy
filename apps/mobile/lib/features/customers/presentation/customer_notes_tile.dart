import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../orders/presentation/admin/console_v3_widgets.dart' show InitialsAvatar;
import '../data/customer_notes_repository.dart';

const _amber = Color(0xFF92400E);

String noteDate(DateTime d) {
  final l = d.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)} · ${two(l.hour)}:${two(l.minute)}';
}

/// Feuille « Note sur … » (maquette P2A-M-Note) : ajout ou modification, 500 caractères.
Future<bool> showCustomerNoteSheet(
  BuildContext context,
  WidgetRef ref, {
  required String userId,
  required String customerName,
  CustomerNote? note,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _NoteSheet(userId: userId, name: customerName, note: note),
  );
  if (saved ?? false) {
    ref.invalidate(customerNotesProvider(userId));
    return true;
  }
  return false;
}

class _NoteSheet extends ConsumerStatefulWidget {
  const _NoteSheet({required this.userId, required this.name, this.note});

  final String userId;
  final String name;
  final CustomerNote? note;

  @override
  ConsumerState<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends ConsumerState<_NoteSheet> {
  late final _ctrl = TextEditingController(text: widget.note?.body ?? '');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(customerNotesRepositoryProvider).save(widget.userId, _ctrl.text, id: widget.note?.id);
      if (mounted) Navigator.pop(context, true);
    } on CatalogFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 0, 16, 18 + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Note sur ${widget.name}',
          style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        const Row(
          children: [
            Icon(Icons.lock_outline, size: 13, color: _amber),
            SizedBox(width: 6),
            Expanded(
              child: Text(
                'Visible de l’équipe seulement, jamais par le client',
                style: TextStyle(fontSize: 12.5, color: _amber),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('customer-note-field'),
          controller: _ctrl,
          autofocus: true,
          minLines: 4,
          maxLines: 8,
          maxLength: 500,
          decoration: const InputDecoration(
            hintText: 'Préférence, incident, arrangement…',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
        const SizedBox(height: 8),
        MmButton(
          key: const ValueKey('customer-note-save'),
          label: 'Enregistrer la note',
          icon: Icons.check,
          loading: _busy,
          onPressed: _ctrl.text.trim().isEmpty || _busy ? null : _save,
        ),
      ],
    ),
  );
}

/// Fiche client › Notes de l'équipe (P2-A, C14 ; maquette P2A-M-Client).
class CustomerNotesTile extends ConsumerWidget {
  const CustomerNotesTile({super.key, required this.userId, required this.customerName});

  final String userId;
  final String customerName;

  Future<void> _delete(BuildContext context, WidgetRef ref, CustomerNote n) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer la note ?'),
        content: Text('« ${n.body} »', maxLines: 4, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(customerNotesRepositoryProvider).delete(n.id);
      ref.invalidate(customerNotesProvider(userId));
      if (context.mounted) MmToast.show(context, 'Note supprimée.', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notes = ref.watch(customerNotesProvider(userId)).value;
    if (notes == null || (notes.items.isEmpty && !notes.canAdd)) return const SizedBox.shrink();
    return MmTile(
      key: const ValueKey('customer-notes'),
      title: 'Notes de l’équipe',
      icon: Icons.sticky_note_2_outlined,
      trailing: notes.canAdd
          ? TextButton(
              key: const ValueKey('customer-note-add'),
              onPressed: () => showCustomerNoteSheet(context, ref, userId: userId, customerName: customerName),
              child: const Text(
                '+ Ajouter',
                style: TextStyle(color: MmColors.discount, fontWeight: FontWeight.w700),
              ),
            )
          : null,
      children: [
        const Row(
          children: [
            Icon(Icons.lock_outline, size: 13, color: _amber),
            SizedBox(width: 6),
            Text('Visible de l’équipe seulement', style: TextStyle(fontSize: 12, color: _amber)),
          ],
        ),
        if (notes.items.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Aucune note pour le moment.', style: TextStyle(fontSize: 13, color: MmColors.inkMuted)),
          ),
        for (final n in notes.items)
          Container(
            key: ValueKey('customer-note-${n.id}'),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: MmColors.background)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InitialsAvatar(name: n.author, size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: n.author,
                              style: const TextStyle(fontWeight: FontWeight.w700, color: MmColors.ink),
                            ),
                            TextSpan(text: ' · ${n.role == null ? '' : '${n.role} · '}${noteDate(n.createdAt)}'),
                          ],
                        ),
                        style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                      ),
                      const SizedBox(height: 2),
                      Text(n.body, style: const TextStyle(fontSize: 14, height: 1.45)),
                    ],
                  ),
                ),
                if (n.canEdit)
                  PopupMenuButton<String>(
                    key: ValueKey('customer-note-menu-${n.id}'),
                    icon: const Icon(Icons.more_vert, size: 18, color: MmColors.inkMuted),
                    onSelected: (v) => v == 'edit'
                        ? showCustomerNoteSheet(context, ref, userId: userId, customerName: customerName, note: n)
                        : _delete(context, ref, n),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Modifier')),
                      PopupMenuItem(value: 'delete', child: Text('Supprimer')),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
