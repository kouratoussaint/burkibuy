import 'dart:async';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/tokens.g.dart';
import '../../../design_system/components/mm_toast.dart';
import '../data/auth_repository.dart';
import 'widgets/auth_scaffold.dart';

/// Écran 4 — Vérification e-mail : confirmation d'envoi, ouverture de la boîte
/// mail, renvoi du lien avec compte à rebours, changement d'adresse.
class VerifyEmailPage extends ConsumerStatefulWidget {
  const VerifyEmailPage({super.key, required this.email, this.cooldown = const Duration(seconds: 60)});

  final String email;
  final Duration cooldown;

  @override
  ConsumerState<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends ConsumerState<VerifyEmailPage> {
  Timer? _timer;
  late int _remaining = widget.cooldown.inSeconds;
  bool _sending = false;
  ({MmBannerKind kind, String message})? _feedback = (
    kind: MmBannerKind.success,
    message: 'Compte créé avec succès ! Un lien de vérification a été envoyé à votre e-mail.',
  );

  @override
  void initState() {
    super.initState();
    _startCooldown();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _remaining = widget.cooldown.inSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _remaining--);
      if (_remaining <= 0) t.cancel();
    });
  }

  Future<void> _resend() async {
    setState(() => _sending = true);
    try {
      await ref.read(authRepositoryProvider).resendVerification(widget.email);
      setState(() => _feedback = (kind: MmBannerKind.info, message: 'Un nouveau lien vient d\'être envoyé.'));
      _startCooldown();
    } on AuthFailure catch (e) {
      setState(() => _feedback = (kind: MmBannerKind.error, message: e.message));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _openMailbox() async {
    try {
      await const AndroidIntent(
        action: 'android.intent.action.MAIN',
        category: 'android.intent.category.APP_EMAIL',
        flags: [0x10000000], // FLAG_ACTIVITY_NEW_TASK
      ).launch();
    } catch (_) {
      if (mounted) {
        MmToast.show(context, 'Aucune application de messagerie trouvée sur ce téléphone.', kind: MmBannerKind.warning);
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final canResend = _remaining <= 0 && !_sending;
    return AuthScaffold(
      title: 'Vérifiez votre e-mail',
      onBack: () => context.go(Routes.signIn),
      header: Padding(
        padding: const EdgeInsets.only(bottom: MmSpace.s6),
        child: Center(
          child: Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(color: MmColors.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
            child: const Icon(Icons.mark_email_read_outlined, size: 56, color: MmColors.primary),
          ),
        ),
      ),
      children: [
        Text.rich(
          TextSpan(
            style: text.bodyLarge,
            children: [
              const TextSpan(text: 'Nous avons envoyé un lien de vérification à\n'),
              TextSpan(
                text: widget.email,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: MmSpace.s4),
        const MmBanner(
          kind: MmBannerKind.info,
          message: 'Consultez votre boîte mail et cliquez sur le lien pour activer votre compte.',
        ),
        if (_feedback != null) ...[
          const SizedBox(height: MmSpace.s3),
          MmBanner(kind: _feedback!.kind, message: _feedback!.message),
        ],
        const SizedBox(height: MmSpace.s6),
        MmButton(label: 'Ouvrir ma boîte mail', icon: Icons.mail_outline, onPressed: _openMailbox),
        const SizedBox(height: MmSpace.s3),
        MmButton(
          label: canResend ? 'Renvoyer le lien' : 'Renvoyer le lien ($_remaining s)',
          variant: MmButtonVariant.secondary,
          icon: Icons.refresh,
          loading: _sending,
          onPressed: canResend ? _resend : null,
        ),
        const SizedBox(height: MmSpace.s3),
        TextButton(
          onPressed: () => context.go(Uri(path: Routes.signUp, queryParameters: {'email': widget.email}).toString()),
          child: const Text(
            'Modifier l\'adresse e-mail',
            style: TextStyle(color: MmColors.primary, fontWeight: FontWeight.w600),
          ),
        ),
        TextButton(
          onPressed: () => context.go(Routes.signIn),
          child: const Text('J\'ai vérifié mon e-mail, me connecter', style: TextStyle(color: MmColors.ink)),
        ),
      ],
    );
  }
}
