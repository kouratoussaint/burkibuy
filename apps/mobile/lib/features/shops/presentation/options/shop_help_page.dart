import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_tabs.dart';
import '../../../../design_system/components/mm_tone.dart';
import '../../../../design_system/tokens.g.dart';
import '../../shop_options.dart';
import '../../shops.dart';
import '../shop_widgets.dart' show writeToBurkiBuy;
import 'option_parts.dart';

/// Aide aux vendeurs (maquette L4-16) ; les textes se règlent dans la console.
class ShopHelpPage extends ConsumerStatefulWidget {
  const ShopHelpPage({super.key});

  static const route = '/ma-boutique/aide';

  @override
  ConsumerState<ShopHelpPage> createState() => _ShopHelpPageState();
}

class _ShopHelpPageState extends ConsumerState<ShopHelpPage> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    bool match(({String q, String a}) h) => q.isEmpty || '${h.q} ${h.a}'.toLowerCase().contains(q);
    final name = ref.watch(myShopProvider).value?.name;
    return Scaffold(
      appBar: AppBar(title: const Text('Aide aux vendeurs')),
      body: OptionBody(
        value: ref.watch(sellerHelpProvider),
        retry: () => ref.invalidate(sellerHelpProvider),
        builder: (h) {
          final guides = h.guides.where(match).toList(), faq = h.faq.where(match).toList();
          return Column(
            children: [
              Container(
                color: MmColors.tile,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: TextField(
                  key: const ValueKey('help-search'),
                  decoration: const InputDecoration(hintText: 'Votre question', prefixIcon: Icon(Icons.search)),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
              Expanded(
                child: MmTabList(
                  children: [
                    if (guides.isNotEmpty)
                      MmPanel(
                        title: 'Bien démarrer',
                        children: [
                          for (final g in guides)
                            OptionRow(
                              icon: Icons.menu_book_outlined,
                              tone: MmTone.ok,
                              label: g.q,
                              onTap: () => showOptionSheet<void>(
                                context,
                                g.q,
                                (_) => Text(g.a, style: const TextStyle(fontSize: 15.5, height: 1.5)),
                              ),
                            ),
                        ],
                      ),
                    if (faq.isNotEmpty)
                      MmPanel(
                        title: 'Questions fréquentes',
                        children: [
                          for (final f in faq)
                            ExpansionTile(
                              key: PageStorageKey('faq-${f.q}'),
                              tilePadding: EdgeInsets.zero,
                              childrenPadding: const EdgeInsets.only(bottom: 14),
                              expandedCrossAxisAlignment: CrossAxisAlignment.start,
                              shape: const Border(top: BorderSide(color: MmColors.border)),
                              collapsedShape: const Border(top: BorderSide(color: MmColors.border)),
                              title: Text(f.q, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                              children: [Text(f.a)],
                            ),
                        ],
                      ),
                    if (guides.isEmpty && faq.isEmpty) const Text('Rien trouvé. Écrivez-nous, nous vous répondons.'),
                  ],
                ),
              ),
              BottomAction(
                key: const ValueKey('help-write'),
                label: 'Écrire à BurkiBuy',
                icon: Icons.chat_outlined,
                onPressed: () => writeToBurkiBuy(
                  context,
                  ref,
                  'Bonjour BurkiBuy, je suis vendeur${name == null ? '' : ' de la boutique « $name »'}. ',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
