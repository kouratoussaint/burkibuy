import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/tokens.g.dart';
import '../data/auth_repository.dart';
import '../domain/auth_validators.dart';
import 'widgets/auth_scaffold.dart';

/// Écran 6 — Mot de passe oublié : saisie de l'e-mail, envoi du lien,
/// message de confirmation, retour à la connexion.
class ForgotPasswordPage extends ConsumerStatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  ConsumerState<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends ConsumerState<ForgotPasswordPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _loading = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _loading = true);
    try {
      await ref.read(authRepositoryProvider).sendPasswordReset(_email.text);
      setState(() => _sent = true);
    } on AuthFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: AuthScaffold(
        title: 'Mot de passe oublié ?',
        subtitle: 'Saisissez votre adresse e-mail. Nous vous enverrons un lien pour réinitialiser votre mot de passe.',
        showLogo: false,
        children: [
          MmTextField(
            label: 'Adresse e-mail',
            icon: Icons.mail_outline,
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.email],
            validator: validateEmail,
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: MmSpace.s6),
          MmButton(label: 'Envoyer le lien', loading: _loading, onPressed: _submit),
          const SizedBox(height: MmSpace.s4),
          AnimatedSwitcher(
            duration: MmMotion.success,
            child: _sent
                ? const MmBanner(
                    key: ValueKey('sent'),
                    kind: MmBannerKind.success,
                    title: 'Lien envoyé !',
                    message: 'Consultez votre boîte mail pour réinitialiser votre mot de passe.',
                  )
                : _error != null
                    ? MmBanner(key: const ValueKey('error'), kind: MmBannerKind.error, message: _error!)
                    : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}
