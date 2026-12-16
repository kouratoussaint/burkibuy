import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/tokens.g.dart';
import '../data/auth_repository.dart';
import '../domain/auth_validators.dart';
import 'widgets/auth_scaffold.dart';

/// Écran 5 — Connexion : e-mail, mot de passe (affichage/masquage),
/// lien « Mot de passe oublié ? », message d'erreur en cas d'échec.
/// La session est conservée par défaut (proposition C5), sans case « Se souvenir de moi ».
class SignInPage extends ConsumerStatefulWidget {
  const SignInPage({super.key});

  @override
  ConsumerState<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends ConsumerState<SignInPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _loading = true);
    try {
      await ref.read(authRepositoryProvider).signIn(email: _email.text, password: _password.text);
      if (mounted) context.go(Routes.home);
    } on AuthFailure catch (e) {
      if (e.emailNotConfirmed && mounted) {
        context.go(Uri(path: Routes.verifyEmail, queryParameters: {'email': _email.text.trim()}).toString());
        return;
      }
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AutofillGroup(
      child: Form(
        key: _form,
        child: AuthScaffold(
          title: 'Se connecter',
          children: [
            MmTextField(
              label: 'Adresse e-mail',
              icon: Icons.mail_outline,
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              validator: validateEmail,
            ),
            const SizedBox(height: MmSpace.s3),
            MmTextField(
              label: 'Mot de passe',
              icon: Icons.lock_outline,
              controller: _password,
              obscure: true,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              validator: validateLoginPassword,
              onSubmitted: (_) => _submit(),
            ),
            if (_error != null) ...[
              const SizedBox(height: MmSpace.s3),
              MmBanner(kind: MmBannerKind.error, message: _error!),
            ],
            const SizedBox(height: MmSpace.s6),
            MmButton(label: 'Se connecter', loading: _loading, onPressed: _submit),
            const SizedBox(height: MmSpace.s3),
            TextButton(
              onPressed: () => context.push(Routes.forgotPassword),
              child: const Text(
                'Mot de passe oublié ?',
                style: TextStyle(color: MmColors.primary, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: MmSpace.s4),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Pas encore de compte ? ', style: text.bodyMedium),
                GestureDetector(
                  onTap: () => context.go(Routes.signUp),
                  child: Text(
                    'Créer un compte',
                    style: text.bodyMedium?.copyWith(color: MmColors.primary, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            // Sans compte : retour à la boutique (commande possible sans compte, 16/12/2026).
            if (ref.watch(isGuestProvider)) ...[
              const SizedBox(height: MmSpace.s2),
              TextButton(
                key: const ValueKey('continue-as-guest'),
                onPressed: () => context.go(Routes.home),
                child: const Text('Continuer sans compte'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
