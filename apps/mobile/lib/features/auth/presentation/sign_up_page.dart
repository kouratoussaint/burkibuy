import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/password_physics.dart';

import '../../legal/legal_document.dart';
import '../../legal/legal_page.dart';
import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/tokens.g.dart';
import '../data/auth_repository.dart';
import '../domain/auth_validators.dart';
import 'widgets/auth_scaffold.dart';

/// Écran 3 — Inscription : e-mail, mot de passe et confirmation, règles du mot
/// de passe en temps réel, acceptation des CGU (planches 02, 11, 13).
class SignUpPage extends ConsumerStatefulWidget {
  const SignUpPage({super.key, this.initialEmail});

  final String? initialEmail;

  @override
  ConsumerState<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends ConsumerState<SignUpPage> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _password = TextEditingController();
  final _physics = PasswordPhysicsController();
  final _confirm = TextEditingController();
  bool _accepted = false;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    // Mot de passe trop faible : la ligne bascule et les points tombent, le champ se vide (D109).
    final weak = validatePassword(_password.text);
    if (weak != null) {
      setState(() => _error = weak);
      _confirm.clear();
      await _physics.fail();
      return;
    }
    if (!(_form.currentState?.validate() ?? false)) return;
    if (!_accepted) {
      setState(() => _error = 'Acceptez les Conditions d\'utilisation et la Politique de confidentialité.');
      return;
    }
    setState(() => _loading = true);
    final password = _password.text;
    try {
      final check = _physics.succeed();
      await ref.read(authRepositoryProvider).signUp(email: _email.text, password: password);
      await check;
      if (mounted) context.go(Uri(path: Routes.verifyEmail, queryParameters: {'email': _email.text.trim()}).toString());
    } on AuthFailure catch (e) {
      _physics.reset();
      _password.text = password;
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final emailValid = validateEmail(_email.text) == null;
    return AutofillGroup(
      child: Form(
        key: _form,
        child: AuthScaffold(
          title: 'Créer un compte',
          subtitle: 'Commencez votre expérience créative avec Mon Mood.',
          onBack: () => context.go(ref.read(isGuestProvider) ? Routes.home : Routes.signIn),
          children: [
            MmTextField(
              label: 'Adresse e-mail',
              icon: Icons.mail_outline,
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              validator: validateEmail,
              showValid: emailValid,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: MmSpace.s3),
            PasswordPhysics(
              controller: _password,
              physics: _physics,
              strength: (p) => passwordRules.where((r) => r.test(p)).length,
              max: passwordRules.length,
              child: MmTextField(
                label: 'Mot de passe',
                icon: Icons.lock_outline,
                controller: _password,
                obscure: true,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.newPassword],
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: MmSpace.s3),
            MmTextField(
              label: 'Confirmer le mot de passe',
              icon: Icons.lock_outline,
              controller: _confirm,
              obscure: true,
              textInputAction: TextInputAction.done,
              validator: confirmPasswordValidator(() => _password.text),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: MmSpace.s3),
            _PasswordChecklist(password: _password.text),
            const SizedBox(height: MmSpace.s3),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: _accepted,
                  onChanged: (v) => setState(() => _accepted = v ?? false),
                  semanticLabel: 'J\'accepte les Conditions d\'utilisation et la Politique de confidentialité',
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: MmSpace.s3),
                    child: Text.rich(
                      TextSpan(
                        style: text.bodyMedium,
                        children: [
                          const TextSpan(text: 'J\'accepte les '),
                          _link('Conditions d\'utilisation', LegalIds.terms),
                          const TextSpan(text: ' et la '),
                          _link('Politique de confidentialité', LegalIds.privacy),
                          const TextSpan(text: '.'),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: MmSpace.s3),
              MmBanner(kind: MmBannerKind.error, message: _error!),
            ],
            const SizedBox(height: MmSpace.s4),
            MmButton(label: 'S\'inscrire', loading: _loading, onPressed: _submit),
            const SizedBox(height: MmSpace.s4),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Vous avez déjà un compte ? ', style: text.bodyMedium),
                GestureDetector(
                  onTap: () => context.go(Routes.signIn),
                  child: Text(
                    'Se connecter',
                    style: text.bodyMedium?.copyWith(color: MmColors.primary, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Textes juridiques (lot 9.3), lisibles avant de créer le compte.
  TextSpan _link(String label, String id) => TextSpan(
    text: label,
    style: const TextStyle(color: MmColors.primary, decoration: TextDecoration.underline),
    recognizer: TapGestureRecognizer()..onTap = () => context.push(LegalPage.routeFor(id)),
  );
}

/// Liste de contrôle des règles du mot de passe (D8), mise à jour en temps réel.
class _PasswordChecklist extends StatelessWidget {
  const _PasswordChecklist({required this.password});
  final String password;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(MmSpace.s3),
      decoration: BoxDecoration(
        color: MmColors.border.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(MmRadius.md),
      ),
      child: Column(
        children: [
          for (final rule in passwordRules)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  AnimatedSwitcher(
                    duration: MmMotion.micro,
                    child: Icon(
                      rule.test(password) ? Icons.check_circle : Icons.radio_button_unchecked,
                      key: ValueKey(rule.test(password)),
                      size: 18,
                      color: rule.test(password) ? MmColors.success : MmColors.disabled,
                    ),
                  ),
                  const SizedBox(width: MmSpace.s2),
                  Expanded(
                    child: Text(
                      rule.label,
                      style: text.bodySmall?.copyWith(color: rule.test(password) ? MmColors.ink : MmColors.inkMuted),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
