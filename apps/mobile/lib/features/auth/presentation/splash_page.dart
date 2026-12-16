import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_logo.dart';
import '../../../design_system/tokens.g.dart';

const onboardingSeenKey = 'mm_onboarding_seen';

/// Écran 1 — Splash : logo et signature, chargement 1 à 2 s, vérifie la session
/// et redirige (planche 13).
class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({super.key, this.minDuration = const Duration(milliseconds: 1200)});

  final Duration minDuration;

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
    await Future<void>.delayed(widget.minDuration);
    final seen = (await prefs).getBool(onboardingSeenKey) ?? false;
    if (!mounted) return;
    final auth = ref.read(authRepositoryProvider);
    if (auth.currentSession == null) {
      // Sans compte : session invitée pour visiter, remplir le panier et commander (16/12/2026).
      try {
        await auth.signInAsGuest();
      } catch (_) {
        // Hors connexion ou service indisponible : l'écran de connexion explique et permet de réessayer.
        if (mounted) context.go(Routes.signIn);
        return;
      }
    }
    if (!mounted) return;
    context.go(seen ? Routes.home : Routes.onboarding);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: MmColors.ink,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const MmLogo(height: 150, onDark: true),
              const SizedBox(height: MmSpace.s6),
              Text(
                'Crée ton style.\nAffiche ton mood.',
                textAlign: TextAlign.center,
                style: text.headlineSmall?.copyWith(color: MmColors.surface, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: MmSpace.s12),
              const SizedBox.square(
                dimension: 28,
                child: CircularProgressIndicator(strokeWidth: 3, color: MmColors.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
