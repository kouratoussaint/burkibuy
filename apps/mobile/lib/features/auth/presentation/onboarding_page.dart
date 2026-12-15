import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/router/app_router.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/tokens.g.dart';
import 'splash_page.dart';

class _Slide {
  const _Slide(this.title, this.text, this.icon);
  final String title;
  final String text;
  final IconData icon;
}

/// Écran 2 — Présentation : 3 écrans, boutons Suivant / Commencer, option Passer.
/// Les visuels photo des maquettes seront intégrés quand les images officielles
/// seront fournies ; une illustration neutre les remplace en attendant.
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  // Textes adaptés à la boutique (D20 ; demandé le 15/12/2026).
  static const _slides = [
    _Slide('Découvrez\nnos créations', 'T-shirts et accessoires MON MOOD., en photos réelles.', Icons.checkroom),
    _Slide(
      'Commandez en\ntoute simplicité',
      'Ajoutez au panier, choisissez la livraison ou le retrait, payez à la réception.',
      Icons.shopping_cart_outlined,
    ),
    _Slide('Exprimez\nvotre style', 'Nouveautés, meilleures ventes et promotions de la boutique.', Icons.auto_awesome),
  ];

  final _controller = PageController();
  int _index = 0;

  Future<void> _finish() async {
    (await SharedPreferences.getInstance()).setBool(onboardingSeenKey, true);
    if (mounted) context.go(Routes.signUp);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final last = _index == _slides.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _finish,
                child: const Text(
                  'Passer',
                  style: TextStyle(color: MmColors.primary, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _slides.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (_, i) {
                  final s = _slides[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: MmSpace.s6),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 200,
                          height: 200,
                          decoration: BoxDecoration(
                            color: MmColors.primary.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(s.icon, size: 96, color: MmColors.primary),
                        ),
                        const SizedBox(height: MmSpace.s8),
                        Text(s.title, textAlign: TextAlign.center, style: text.headlineMedium),
                        const SizedBox(height: MmSpace.s3),
                        Text(
                          s.text,
                          textAlign: TextAlign.center,
                          style: text.bodyLarge?.copyWith(color: MmColors.inkMuted),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _slides.length; i++)
                  AnimatedContainer(
                    duration: MmMotion.micro,
                    margin: const EdgeInsets.symmetric(horizontal: MmSpace.s1),
                    width: i == _index ? 10 : 8,
                    height: i == _index ? 10 : 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == _index ? MmColors.primary : MmColors.border,
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(MmSpace.s6),
              child: MmButton(
                label: last ? 'Commencer' : 'Suivant',
                icon: Icons.arrow_forward,
                onPressed: last
                    ? _finish
                    : () => _controller.nextPage(duration: MmMotion.transition, curve: Curves.easeOut),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
