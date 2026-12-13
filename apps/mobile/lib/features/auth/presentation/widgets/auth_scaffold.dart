import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_logo.dart';
import '../../../../design_system/tokens.g.dart';

/// Mise en page commune des écrans d'authentification (planches 02, 11, 13) :
/// retour, logo, titre, sous-titre, contenu défilant.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.showLogo = true,
    this.header,
    this.onBack,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;
  final bool showLogo;
  final Widget? header;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final canPop = onBack != null || context.canPop();
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: canPop
            ? IconButton(
                tooltip: 'Retour',
                icon: const Icon(Icons.arrow_back),
                onPressed: onBack ?? () => context.pop(),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(MmSpace.s6, 0, MmSpace.s6, MmSpace.s6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showLogo) ...[const Center(child: MmLogo(height: 44)), const SizedBox(height: MmSpace.s6)],
              ?header,
              Text(title, textAlign: TextAlign.center, style: text.headlineMedium),
              if (subtitle != null) ...[
                const SizedBox(height: MmSpace.s2),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: text.bodyMedium?.copyWith(color: MmColors.inkMuted),
                ),
              ],
              const SizedBox(height: MmSpace.s6),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}
