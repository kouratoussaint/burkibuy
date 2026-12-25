import '../../design_system/components/mm_rich_text.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import 'returns.dart';

/// Console · Questions fréquentes du centre d'aide (lot 10.7).
class AdminFaqPage extends ConsumerStatefulWidget {
  const AdminFaqPage({super.key});

  static const route = '/admin/faq';

  @override
  ConsumerState<AdminFaqPage> createState() => _AdminFaqPageState();
}

class _AdminFaqPageState extends ConsumerState<AdminFaqPage> {
  List<({TextEditingController q, TextEditingController a})>? _rows;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final r in _rows ?? const <({TextEditingController q, TextEditingController a})>[]) {
      r.q.dispose();
      r.a.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final entries = [
      for (final r in _rows!)
        if (r.q.text.trim().isNotEmpty && r.a.text.trim().isNotEmpty) (q: r.q.text.trim(), a: r.a.text.trim()),
    ];
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(returnsRepositoryProvider).saveFaq(entries);
      ref.invalidate(faqProvider);
      if (mounted) MmToast.show(context, 'Questions enregistrées.', kind: MmBannerKind.success);
    } catch (e) {
      setState(() => _error = mmErrorMessage(e, 'Enregistrement impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('settings.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Questions fréquentes')),
        body: const MmEmptyState(icon: Icons.lock_outline, title: 'Accès réservé'),
      );
    }
    final faq = ref.watch(faqProvider).value;
    if (faq != null && _rows == null) {
      _rows = [for (final e in faq) (q: TextEditingController(text: e.q), a: TextEditingController(text: e.a))];
    }
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Questions fréquentes')),
      body: _rows == null
          ? const MmListSkeleton(rows: 3, thumbnail: false)
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                for (var i = 0; i < _rows!.length; i++)
                  Card(
                    color: MmColors.tile,
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        spacing: 8,
                        children: [
                          TextField(
                            controller: _rows![i].q,
                            decoration: InputDecoration(
                              labelText: 'Question ${i + 1}',
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                tooltip: 'Supprimer',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => setState(() => _rows!.removeAt(i)),
                              ),
                            ),
                          ),
                          MmRichTextField(controller: _rows![i].a, label: 'Réponse', maxLength: 1500, minLines: 2),
                        ],
                      ),
                    ),
                  ),
                TextButton.icon(
                  onPressed: () => setState(() => _rows!.add((q: TextEditingController(), a: TextEditingController()))),
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter une question'),
                ),
                if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: MmColors.primary,
                    foregroundColor: MmColors.onPrimary,
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: _busy ? null : _save,
                  child: const Text('Enregistrer', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
    );
  }
}
