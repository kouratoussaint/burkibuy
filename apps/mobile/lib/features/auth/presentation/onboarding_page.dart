import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/rules/app_guide.dart';
import '../../../design_system/tokens.g.dart';
import '../../home/presentation/home_shell_page.dart' show homeTabRequestProvider;
import 'widgets/stall_art.dart';

/// Guide de démarrage (maquettes DG-2 et DG-3) : la commande pas à pas, la protection de l'acheteur, puis les bulles
/// sur l'accueil. « Passer » mène à l'accueil. Revu depuis Compte ([replay]) : « Passer » revient à Compte.
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key, this.replay = false});

  final bool replay;

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _controller = PageController();
  int _index = 0;

  /// Textes gardés pendant toute la lecture, même si ceux de la console arrivent après.
  late final AppGuide _guide = ref.read(appGuideProvider).value ?? const AppGuide();
  late final _pages = [if (_guide.order.on) _OrderPage(_guide), if (_guide.protection.on) _ProtectionPage(_guide)];

  @override
  void initState() {
    super.initState();
    GuideMemory.save(_guide.version);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _skip() => widget.replay && context.canPop() ? context.pop() : context.go(Routes.home);

  void _next() {
    if (_index < _pages.length - 1) {
      _controller.nextPage(duration: MmMotion.transition, curve: Curves.easeOut);
      return;
    }
    // Revu depuis Compte : les bulles sont sur l'accueil.
    if (widget.replay) ref.read(homeTabRequestProvider.notifier).open(0);
    if (_guide.bubbles.on) ref.read(homeBubblesProvider.notifier).start();
    context.go(Routes.home);
  }

  @override
  Widget build(BuildContext context) {
    final steps = _pages.length + (_guide.bubbles.on ? 1 : 0);
    final last = _index == steps - 1;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: MmColors.surface,
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: PageView(
                  controller: _controller,
                  onPageChanged: (i) => setState(() => _index = i),
                  children: _pages,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                child: Row(
                  children: [
                    Semantics(
                      label: 'Étape ${_index + 1} sur $steps',
                      child: Row(
                        spacing: 7,
                        children: [
                          for (var i = 0; i < steps; i++)
                            AnimatedContainer(
                              duration: MmMotion.micro,
                              width: i == _index ? 26 : 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: i == _index ? MmColors.primary : const Color(0xFFC9CDD3),
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Row(
                          children: [
                            if (!last)
                              TextButton(
                                key: const ValueKey('guide-skip'),
                                style: TextButton.styleFrom(
                                  foregroundColor: MmColors.inkMuted,
                                  minimumSize: const Size(48, 48),
                                ),
                                onPressed: _skip,
                                child: const Text(
                                  'Passer',
                                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                                ),
                              ),
                            const SizedBox(width: 8),
                            FilledButton(
                              key: const ValueKey('guide-next'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(110, 52),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: _next,
                              child: Text(
                                last ? 'C’est parti' : 'Suivant',
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Page du guide : auvent, titre et dessin sur fond jaune, puis le contenu, qui défile si le texte est grand.
class _GuidePage extends StatelessWidget {
  const _GuidePage({required this.title, required this.art, required this.artWidth, required this.children});

  final String title;
  final String art;
  final double artWidth;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rail = MediaQuery.paddingOf(context).top;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        ColoredBox(
          color: MmColors.highlight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StallAwning(height: 74, rail: rail),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontFamily: MmFonts.heading,
                            fontSize: 24,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: stallDark,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Image.asset('$guideArt/$art.webp', width: artWidth, excludeFromSemantics: true),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ],
    );
  }
}

const _titleStyle = TextStyle(fontFamily: MmFonts.heading, fontSize: 16.5, fontWeight: FontWeight.w600);
const _textStyle = TextStyle(fontSize: 15, height: 1.4, color: MmColors.inkMuted);

class _OrderPage extends StatelessWidget {
  const _OrderPage(this.guide);

  final AppGuide guide;

  @override
  Widget build(BuildContext context) {
    final items = guide.order.items;
    return _GuidePage(
      title: guide.fill(guide.order.title),
      art: 'moto',
      artWidth: 160,
      children: [
        for (final (i, s) in items.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: MmColors.primary,
                      child: Text(
                        '${i + 1}',
                        style: const TextStyle(
                          fontFamily: MmFonts.heading,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: MmColors.highlight,
                        ),
                      ),
                    ),
                    if (i < items.length - 1)
                      const Expanded(
                        child: SizedBox(width: 4, child: CustomPaint(painter: _DotsPainter())),
                      ),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(guide.fill(s.title), style: _titleStyle),
                        Text(guide.fill(s.text), style: _textStyle),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DotsPainter extends CustomPainter {
  const _DotsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    for (var y = 5.0; y < size.height - 2; y += 9) {
      canvas.drawCircle(Offset(size.width / 2, y), 2, Paint()..color = MmColors.primary);
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => false;
}

class _ProtectionPage extends StatelessWidget {
  const _ProtectionPage(this.guide);

  final AppGuide guide;

  static const _icons = [Icons.savings_outlined, Icons.assignment_return_outlined, Icons.balance_rounded];

  @override
  Widget build(BuildContext context) {
    final p = guide.protection;
    return _GuidePage(
      title: guide.fill(p.title),
      art: 'bouclier',
      artWidth: 104,
      children: [
        for (final (i, s) in p.items.indexed)
          // Retours fermés dans la console : le guide n'en promet pas.
          if (i != 1 || guide.returns)
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(14)),
                    child: Icon(_icons[i], color: MmColors.primary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(guide.fill(s.title), style: _titleStyle),
                        Text(guide.fill(s.text), style: _textStyle),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        Container(
          key: const ValueKey('guide-warning'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFFFEE2E2), borderRadius: BorderRadius.circular(16)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.warning_amber_rounded, color: Color(0xFFB91C1C)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      guide.fill(p.warningTitle),
                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: Color(0xFF7F1D1D)),
                    ),
                    Text(
                      guide.fill(p.warning),
                      style: const TextStyle(fontSize: 14.5, height: 1.4, color: Color(0xFF7F1D1D)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
