import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/tokens.g.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/loyalty_repository.dart';
import 'my_points_page.dart';
import 'staff_loyalty_picker.dart' show minPointsOf;

/// Accueil : « Vous avez N points » (lot FI-2, maquette FI2-M-Accueil), seulement quand le solde permet déjà une
/// réduction et que le client a un compte. Un toucher ouvre « Mes points ».
class HomePointsBanner extends ConsumerWidget {
  const HomePointsBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(myLoyaltyProvider).value;
    if (s == null || !s.enabled || !s.canSpend || s.balance < minPointsOf(s.config)) return const SizedBox.shrink();
    final c = s.config;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: Material(
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('home-points'),
          onTap: () => context.push(MyPointsPage.route),
          child: Ink(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: const BoxDecoration(gradient: LinearGradient(colors: [MmColors.navDark, Color(0xFF374151)])),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: MmColors.primary.withValues(alpha: .18), shape: BoxShape.circle),
                  child: const Icon(Icons.star_border, color: MmColors.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Vous avez ${s.balance} points',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                      Text.rich(
                        TextSpan(
                          children: [
                            if (c.valueMode) ...[
                              const TextSpan(text: '= '),
                              TextSpan(
                                text: fcfa(s.balance * c.pointValue),
                                style: const TextStyle(color: MmColors.primary, fontWeight: FontWeight.w700),
                              ),
                              const TextSpan(text: ' à utiliser à votre prochaine commande'),
                            ] else
                              const TextSpan(text: 'Une réduction vous attend à votre prochaine commande'),
                          ],
                        ),
                        style: const TextStyle(color: Color(0xFFE5E7EB), fontSize: 13),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
