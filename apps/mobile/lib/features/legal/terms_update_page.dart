import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_button.dart';
import '../../design_system/components/mm_tile.dart';
import '../../design_system/tokens.g.dart';
import '../auth/data/auth_repository.dart';
import '../../core/supabase/providers.dart';
import '../profile/data/profile_repository.dart';
import '../profile/presentation/profile_providers.dart';
import '../profile/presentation/widgets/sign_out.dart' show confirmSignOut;
import 'legal_document.dart';
import 'legal_page.dart';
import '../../core/push/push_service.dart';

/// Nouvelle version des CGU et de la politique de confidentialité : acceptation exigée pour continuer (lot 9.3).
class TermsUpdatePage extends ConsumerStatefulWidget {
  const TermsUpdatePage({required this.version, required this.signInRoute, super.key});

  final String version;
  final String signInRoute;

  static const route = '/conditions';

  @override
  ConsumerState<TermsUpdatePage> createState() => _TermsUpdatePageState();
}

class _TermsUpdatePageState extends ConsumerState<TermsUpdatePage> {
  bool _busy = false;
  String? _error;

  Future<void> _accept() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(profileRepositoryProvider).acceptTerms(widget.version);
      ref.invalidate(profileProvider);
      if (mounted) context.pop();
    } on ProfileFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(automaticallyImplyLeading: false, title: const Text('Conditions mises à jour')),
        body: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            MmTile(
              children: [
                Text(
                  'Nos conditions ont été mises à jour le ${legalVersionDate(widget.version)}.',
                  style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Text(
                  'Pour continuer à utiliser BurkiBuy, lisez et acceptez les conditions générales d’utilisation et '
                  'de vente et la politique de confidentialité.',
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.gavel_outlined),
                  title: const Text('Conditions générales'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(LegalPage.routeFor(LegalIds.terms)),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: const Text('Politique de confidentialité'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(LegalPage.routeFor(LegalIds.privacy)),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: MmSpace.s3),
              MmBanner(kind: MmBannerKind.error, message: _error!),
            ],
            const SizedBox(height: MmSpace.s4),
            MmButton(label: 'J’accepte', loading: _busy, onPressed: _busy ? null : _accept),
            const SizedBox(height: MmSpace.s2),
            Center(
              child: TextButton(
                onPressed: () async {
                  if (!await confirmSignOut(context)) return;
                  try {
                    await ref.read(pushServiceProvider).beforeSignOut();
                    await ref.read(authRepositoryProvider).signOut();
                  } on AuthFailure catch (_) {}
                  if (context.mounted) context.go(widget.signInRoute);
                },
                child: const Text('Me déconnecter'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
