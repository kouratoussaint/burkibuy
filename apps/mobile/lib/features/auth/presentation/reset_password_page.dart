import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/tokens.g.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/password_physics.dart';
import '../data/auth_repository.dart';
import '../domain/auth_validators.dart';
import 'widgets/auth_scaffold.dart';

/// Nouveau mot de passe, ouvert depuis le lien de réinitialisation reçu par e-mail.
/// Cet écran n'existe pas dans les maquettes : il réutilise strictement les
/// composants validés et reste soumis à validation visuelle.
class ResetPasswordPage extends ConsumerStatefulWidget {
  const ResetPasswordPage({super.key});

  @override
  ConsumerState<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends ConsumerState<ResetPasswordPage> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _physics = PasswordPhysicsController();
  final _confirm = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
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
    setState(() => _loading = true);
    final password = _password.text;
    try {
      final check = _physics.succeed();
      await ref.read(authRepositoryProvider).updatePassword(password);
      await check;
      if (mounted) {
        MmToast.show(context, 'Mot de passe modifié.', kind: MmBannerKind.success);
        context.go(Routes.home);
      }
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
    return Form(
      key: _form,
      child: AuthScaffold(
        title: 'Nouveau mot de passe',
        subtitle: 'Choisissez un nouveau mot de passe pour votre compte.',
        showLogo: false,
        children: [
          PasswordPhysics(
            controller: _password,
            physics: _physics,
            strength: (p) => passwordRules.where((r) => r.test(p)).length,
            max: passwordRules.length,
            child: MmTextField(
              label: 'Nouveau mot de passe',
              icon: Icons.lock_outline,
              controller: _password,
              obscure: true,
              autofillHints: const [AutofillHints.newPassword],
            ),
          ),
          const SizedBox(height: MmSpace.s3),
          MmTextField(
            label: 'Confirmer le mot de passe',
            icon: Icons.lock_outline,
            controller: _confirm,
            obscure: true,
            validator: confirmPasswordValidator(() => _password.text),
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: MmSpace.s3),
            MmBanner(kind: MmBannerKind.error, message: _error!),
          ],
          const SizedBox(height: MmSpace.s6),
          MmButton(label: 'Enregistrer', loading: _loading, onPressed: _submit),
        ],
      ),
    );
  }
}
