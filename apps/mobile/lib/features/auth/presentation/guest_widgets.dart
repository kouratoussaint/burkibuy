import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/checkout_page.dart' show myOrdersProvider;
import '../../orders/presentation/order_detail_page.dart';

/// Avantages d'un compte (maquettes V4 « Commande reçue » et « Compte invité »).
const accountBenefits = <(IconData, String)>[
  (Icons.inventory_2_outlined, 'Vos commandes sur tous vos téléphones'),
  (Icons.favorite_border, 'Favoris et alertes de prix'),
  (Icons.star_outline_rounded, 'Noter vos articles'),
  (Icons.assignment_return_outlined, 'Retours et échanges'),
];

/// Fonctions réservées aux comptes (choix de la boutique, 16/12/2026) : avis, retours et échanges, favoris et
/// alertes. Renvoie true si l'action peut continuer ; sinon propose de créer un compte ou de se connecter.
Future<bool> requireAccount(BuildContext context, WidgetRef ref, String reason) async {
  if (!ref.read(isGuestProvider)) return true;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: MmColors.tile,
    builder: (_) => AccountRequiredSheet(reason: reason),
  );
  return false;
}

class AccountRequiredSheet extends StatelessWidget {
  const AccountRequiredSheet({super.key, required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: MmColors.iconTint, shape: BoxShape.circle),
            child: const Icon(Icons.person_outline, color: MmColors.primary, size: 28),
          ),
          const SizedBox(height: 12),
          Text(
            reason,
            textAlign: TextAlign.center,
            style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 17),
          ),
          const SizedBox(height: 4),
          const Text(
            'Un compte se crée en une étape ; vos commandes passées sans compte y sont gardées.',
            textAlign: TextAlign.center,
            style: TextStyle(color: MmColors.inkMuted),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('guest-sign-up'),
            style: FilledButton.styleFrom(
              backgroundColor: MmColors.primary,
              foregroundColor: MmColors.onPrimary,
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () {
              Navigator.of(context).pop();
              context.push(Routes.signUp);
            },
            child: const Text('Créer un compte', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: MmColors.ink, minimumSize: const Size.fromHeight(48)),
            onPressed: () {
              Navigator.of(context).pop();
              context.push(Routes.signIn);
            },
            child: const Text('J’ai déjà un compte'),
          ),
        ],
      ),
    ),
  );
}

/// En-tête de l'onglet Compte pour un invité (maquette V4-Compte-invite).
class GuestAccountHeader extends StatelessWidget {
  const GuestAccountHeader({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: MmColors.navDark, borderRadius: BorderRadius.circular(16)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Row(
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: Color(0x26FFFFFF),
              child: Icon(Icons.person, color: Colors.white),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bienvenue',
                    style: TextStyle(
                      color: Colors.white,
                      fontFamily: MmFonts.heading,
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                  Text('Vous commandez sans compte', style: TextStyle(color: Color(0xFFD1D5DB), fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('guest-create-account'),
                style: FilledButton.styleFrom(
                  backgroundColor: MmColors.primary,
                  foregroundColor: MmColors.onPrimary,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: () => context.push(Routes.signUp),
                icon: const Icon(Icons.person_add_alt, size: 18),
                label: const FittedBox(child: Text('Créer un compte', maxLines: 1)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('guest-sign-in'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0x1FFFFFFF),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: () => context.push(Routes.signIn),
                icon: const Icon(Icons.login, size: 18),
                label: const FittedBox(child: Text('Se connecter', maxLines: 1)),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Fonctions verrouillées pour un invité, affichées dans l'onglet Compte.
class GuestLockedFeatures extends StatelessWidget {
  const GuestLockedFeatures({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
    decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(16)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Avec un compte',
          style: TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600),
        ),
        for (final (icon, title) in const [
          (Icons.favorite_border, 'Favoris et alertes'),
          (Icons.star_outline_rounded, 'Mes avis'),
          (Icons.assignment_return_outlined, 'Retours et échanges'),
        ])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: MmColors.background, borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, size: 18, color: MmColors.inkMuted),
            ),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Avec un compte'),
            trailing: const Icon(Icons.lock_outline, size: 18, color: MmColors.inkMuted),
            onTap: () => context.push(Routes.signUp),
          ),
      ],
    ),
  );
}

/// « Retrouver ma commande » (maquette V4-Retrouver) : numéro de commande + numéro WhatsApp ; la commande rejoint
/// la session du téléphone.
class FindOrderPage extends ConsumerStatefulWidget {
  const FindOrderPage({super.key});

  static const route = Routes.findOrder;

  @override
  ConsumerState<FindOrderPage> createState() => _FindOrderPageState();
}

class _FindOrderPageState extends ConsumerState<FindOrderPage> {
  final _number = TextEditingController();
  final _phone = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _number.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = ref.read(supabaseClientProvider);
      // Visiteur : la session invitée est ouverte pour recevoir la commande retrouvée.
      if (client.auth.currentSession == null) await client.auth.signInAnonymously();
      final r = await client.rpc<Map<String, dynamic>>(
        'find_guest_order',
        params: {'p_number': _number.text.trim(), 'p_phone': _phone.text},
      );
      final id = r['order_id'] as String?;
      if (id == null) {
        setState(
          () => _error = switch (r['error']) {
            'account' => 'Cette commande est liée à un compte : connectez-vous pour la suivre.',
            'invalid' => 'Indiquez le numéro de commande et le numéro WhatsApp utilisés.',
            _ => 'Aucune commande ne correspond à ce numéro et à ce WhatsApp.',
          },
        );
        return;
      }
      ref.invalidate(myOrdersProvider);
      if (mounted) context.pushReplacement(OrderDetailPage.routeFor(id));
    } catch (e) {
      final msg = e.toString();
      setState(
        () => _error = msg.contains('Trop d')
            ? 'Trop d’essais. Réessayez dans une heure ou écrivez-nous sur WhatsApp.'
            : 'Recherche impossible. Vérifiez votre connexion.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MmColors.surfaceMuted,
    appBar: AppBar(title: const Text('Retrouver ma commande')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 8),
        const Center(
          child: CircleAvatar(
            radius: 32,
            backgroundColor: MmColors.iconTint,
            child: Icon(Icons.search, color: MmColors.primary, size: 30),
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Sur un autre téléphone, ou après avoir réinstallé l’application.',
          textAlign: TextAlign.center,
          style: TextStyle(color: MmColors.inkMuted),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[MmBanner(kind: MmBannerKind.error, message: _error!), const SizedBox(height: 10)],
              MmTextField(
                key: const ValueKey('find-number'),
                label: 'Numéro de commande',
                hint: 'BB-000136',
                controller: _number,
                icon: Icons.receipt_long_outlined,
              ),
              const SizedBox(height: 4),
              const Text(
                'Affiché à la fin de votre commande et sur votre reçu',
                style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
              ),
              const SizedBox(height: 10),
              MmTextField(
                key: const ValueKey('find-phone'),
                label: 'Numéro WhatsApp utilisé',
                hint: '+226 70 12 34 56',
                controller: _phone,
                icon: Icons.chat_outlined,
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                key: const ValueKey('find-submit'),
                style: FilledButton.styleFrom(
                  backgroundColor: MmColors.primary,
                  foregroundColor: MmColors.onPrimary,
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: _busy ? null : _find,
                icon: const Icon(Icons.search),
                label: const Text('Retrouver', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'La commande s’ajoute à ce téléphone. Pour la garder partout, créez un compte.',
          style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
        ),
      ],
    ),
  );
}

/// Carte « Créez votre compte » de l'écran « Commande reçue » d'un invité (maquette V4-Invite-Confirmation).
class GuestAccountOffer extends ConsumerStatefulWidget {
  const GuestAccountOffer({super.key});

  @override
  ConsumerState<GuestAccountOffer> createState() => _GuestAccountOfferState();
}

class _GuestAccountOfferState extends ConsumerState<GuestAccountOffer> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidden = false;
  String? _sentTo;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final email = _email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email) || _password.text.length < 8) {
      setState(() => _error = 'Indiquez un e-mail valide et un mot de passe de 8 caractères au moins.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).signUp(email: email, password: _password.text);
      setState(() => _sentTo = email);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_hidden || !ref.watch(isGuestProvider)) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('guest-account-offer'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MmColors.tile,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: MmColors.primary, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: MmColors.iconTint,
                child: Icon(Icons.person_outline, color: MmColors.primary),
              ),
              SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Créez votre compte',
                      style: TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 16),
                    ),
                    Text(
                      'Une étape, votre commande y est rattachée.',
                      style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final (icon, label) in accountBenefits)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Icon(icon, size: 16, color: MmColors.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
                ],
              ),
            ),
          if (_sentTo != null) ...[
            const SizedBox(height: 10),
            MmBanner(
              kind: MmBannerKind.success,
              message: 'Lien envoyé à $_sentTo : ouvrez-le sur ce téléphone pour activer votre compte.',
            ),
          ] else ...[
            if (_error != null) ...[const SizedBox(height: 10), MmBanner(kind: MmBannerKind.error, message: _error!)],
            const SizedBox(height: 10),
            MmTextField(
              key: const ValueKey('offer-email'),
              label: 'E-mail',
              controller: _email,
              keyboardType: TextInputType.emailAddress,
            ),
            const SizedBox(height: 8),
            MmTextField(
              key: const ValueKey('offer-password'),
              label: 'Mot de passe',
              hint: '8 caractères au moins',
              controller: _password,
              obscure: true,
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('offer-create'),
              style: FilledButton.styleFrom(
                backgroundColor: MmColors.primary,
                foregroundColor: MmColors.onPrimary,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _busy ? null : _create,
              child: const Text('Créer mon compte', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            TextButton(
              onPressed: () => setState(() => _hidden = true),
              style: TextButton.styleFrom(foregroundColor: MmColors.inkMuted),
              child: const Text('Plus tard'),
            ),
          ],
        ],
      ),
    );
  }
}
