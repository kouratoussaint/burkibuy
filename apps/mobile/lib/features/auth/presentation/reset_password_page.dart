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
      _done();
    } on AuthFailure catch (e) {
      _physics.reset();
      _password.text = password;
      if (e.reauthRequired) {
        await _withCode(password);
      } else {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _done() {
    if (!mounted) return;
    MmToast.show(context, 'Mot de passe modifié.', kind: MmBannerKind.success);
    context.go(Routes.home);
  }

  /// Lot S1 (F3) : session de plus de 24 h → code de vérification envoyé par e-mail, saisi ici.
  Future<void> _withCode(String password) async {
    final repo = ref.read(authRepositoryProvider);
    try {
      await repo.sendReauthCode();
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
      return;
    }
    String? error;
    while (true) {
      if (!mounted) return;
      final code = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _CodeDialog(error: error, onResend: repo.sendReauthCode),
      );
      if (code == null) return;
      try {
        await repo.updatePassword(password, code: code);
        _done();
        return;
      } on AuthFailure catch (e) {
        if (!e.reauthRequired) {
          if (mounted) setState(() => _error = e.message);
          return;
        }
        error = e.message;
      }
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

/// Saisie du code de vérification envoyé par e-mail (lot S1, F3).
class _CodeDialog extends StatefulWidget {
  const _CodeDialog({required this.onResend, this.error});
  final Future<void> Function() onResend;
  final String? error;

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _code = TextEditingController();
  bool _sent = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Code de vérification'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Pour votre sécurité, un code vient d\'être envoyé à votre adresse e-mail. Saisissez-le pour enregistrer '
            'le nouveau mot de passe.',
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('reauth-code'),
            controller: _code,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 10,
            decoration: InputDecoration(labelText: 'Code reçu par e-mail', errorText: widget.error),
            onSubmitted: (v) => v.trim().isEmpty ? null : Navigator.pop(context, v.trim()),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('reauth-resend'),
              onPressed: _sent
                  ? null
                  : () async {
                      setState(() => _sent = true);
                      try {
                        await widget.onResend();
                      } catch (_) {}
                    },
              child: Text(_sent ? 'Nouveau code envoyé' : 'Renvoyer le code'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          key: const ValueKey('reauth-confirm'),
          style: FilledButton.styleFrom(backgroundColor: MmColors.primary, foregroundColor: MmColors.onPrimary),
          onPressed: () {
            final v = _code.text.trim();
            if (v.isNotEmpty) Navigator.pop(context, v);
          },
          child: const Text('Valider'),
        ),
      ],
    );
  }
}
