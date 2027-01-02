import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/router/app_router.dart';
import '../../../core/router/open_link.dart';
import '../../../core/rules/app_guide.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_logo.dart';
import '../../../design_system/tokens.g.dart';
import '../../admin/domain/opening_page.dart';
import 'widgets/stall_art.dart';

/// Démarrage « L'étal » (maquette DG-1, 31/12/2026) : l'auvent descend, le logo est suspendu, les articles sont posés.
/// Pendant ce temps, la session est vérifiée ; puis le guide la première fois, sinon l'accueil.
class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({
    super.key,
    this.minDuration = const Duration(milliseconds: 1200),
    this.guideWait = const Duration(milliseconds: 1200),
  });

  final Duration minDuration;

  /// Attente de plus, pour une première ouverture, des textes réglés dans la console.
  final Duration guideWait;

  @override
  ConsumerState<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends ConsumerState<SplashPage> {
  @override
  void initState() {
    super.initState();
    _route();
  }

  Future<void> _route() async {
    final prefs = SharedPreferences.getInstance();
    final loading = ref.read(appGuideProvider.future).then<AppGuide?>((g) => g, onError: (_) => null);
    await Future<void>.delayed(widget.minDuration);
    final saved = await prefs;
    final seen = GuideMemory.seen(saved);
    // Déjà vu : on n'attend pas le réseau, un guide à remontrer attendra l'ouverture suivante s'il n'est pas arrivé.
    final guide =
        ref.read(appGuideProvider).value ??
        (seen == 0
            ? await loading.timeout(widget.guideWait, onTimeout: () => null) ?? const AppGuide()
            : const AppGuide(version: 0));
    if (!mounted) return;
    // Notification touchée, application fermée : son écran, posé sur l'accueil. Le guide attendra l'ouverture suivante.
    final link = ref.read(pendingLinkProvider.notifier).take();
    if (link != null) {
      final router = GoRouter.of(context)..go(Routes.home);
      await ref.read(linkOpenerProvider)(router, link);
      return;
    }
    // Sans compte : on visite la boutique sans session ; la session invitée ne naît qu'au premier panier
    // (16/12/2026). Aucun compte n'est créé sans demande de la personne.
    if (seen < guide.version && !guide.isEmpty) {
      if (guide.order.on || guide.protection.on) return context.go(Routes.onboarding);
      unawaited(GuideMemory.save(guide.version));
      ref.read(homeBubblesProvider.notifier).start();
      return context.go(Routes.home);
    }
    final opening = OpeningMemory.routesFor(saved, ref.read(currentUserIdProvider));
    final router = GoRouter.of(context)..go(Routes.home);
    // Équipe : page d'ouverture choisie dans « Mes réglages », posée sur l'accueil (Retour y ramène).
    for (final route in opening) {
      router.push(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: MmColors.highlight,
        body: LayoutBuilder(
          builder: (context, box) {
            final rail = MediaQuery.paddingOf(context).top;
            final awning = box.maxHeight * .17;
            final sign = (box.maxWidth * .54).clamp(160.0, 260.0);
            return TweenAnimationBuilder<double>(
              tween: Tween(begin: still ? 1 : 0, end: 1),
              duration: const Duration(milliseconds: 650),
              curve: Curves.easeOutCubic,
              builder: (_, t, _) => Stack(
                children: [
                  Positioned(left: 0, right: 0, bottom: 0, child: StallCounter(height: box.maxHeight * .17)),
                  // Logo suspendu à l'auvent par deux cordes.
                  Positioned(
                    left: 0,
                    right: 0,
                    top: rail + awning * .7 - (1 - t) * 60,
                    child: Column(
                      children: [
                        SizedBox(
                          width: sign * .62,
                          height: box.maxHeight * .12,
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              VerticalDivider(width: 3, thickness: 3, color: stallDark),
                              VerticalDivider(width: 3, thickness: 3, color: stallDark),
                            ],
                          ),
                        ),
                        Container(
                          width: sign,
                          padding: EdgeInsets.symmetric(horizontal: sign * .1, vertical: sign * .07),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: const [BoxShadow(color: Color(0x2E14361A), offset: Offset(0, 6))],
                          ),
                          child: MmLogo(height: sign * .54),
                        ),
                        const SizedBox(height: 28),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 32),
                          child: Text(
                            'Achetez et vendez en toute sérénité.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: MmFonts.heading,
                              fontSize: 24,
                              height: 1.25,
                              fontWeight: FontWeight.w700,
                              color: stallDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: -(1 - t) * awning,
                    child: StallAwning(height: awning, rail: rail),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
