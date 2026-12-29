import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/components/mm_tone.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';

/// Page introuvable (lot C1, maquette C1-8) : en français, avec un chemin vers l'accueil ; jamais l'écran du routeur.
class NotFoundPage extends StatelessWidget {
  const NotFoundPage({super.key, required this.location});

  /// Adresse demandée : une adresse de la console ramène à l'accueil de la console.
  final String location;

  @override
  Widget build(BuildContext context) {
    final console = location.startsWith('/admin');
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('BurkiBuy')),
      body: Center(
        child: SingleChildScrollView(
          child: MmEmptyState(
            icon: Icons.search_rounded,
            iconBackground: MmTone.info.background,
            iconColor: MmTone.info.foreground,
            title: 'Cette page n\'existe plus',
            message: 'Le lien vient peut-être d\'une ancienne notification.',
            actionLabel: console ? 'Aller à l\'accueil de la console' : 'Aller à l\'accueil',
            actionIcon: MmIcons.home,
            onAction: () => context.go(console ? '/admin' : '/accueil'),
          ),
        ),
      ),
    );
  }
}
