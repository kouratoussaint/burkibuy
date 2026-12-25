import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/contact.dart' show developedBy;
import '../../../core/format/date_time.dart';
import '../../../core/feedback/feedback.dart';
import '../../../core/features.dart';
import '../../../core/push/push_service.dart';
import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_image_viewer.dart';
import '../../../design_system/components/mm_setting_row.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../admin/data/console_settings.dart';
import '../../catalog/presentation/shop/product_page.dart' show FavoritesPage;
import '../../catalog/presentation/shop/shop_providers.dart';
import '../../legal/legal_page.dart';
import '../../loyalty/data/loyalty_repository.dart';
import '../../loyalty/presentation/my_points_page.dart';
import '../../notifications/presentation/notification_preferences_page.dart';
import '../../orders/data/orders_repository.dart' show OrderSummary;
import '../../orders/presentation/checkout_page.dart' show myOrdersProvider;
import '../../orders/presentation/my_orders_section.dart';
import '../../orders/presentation/order_detail_page.dart'
    show OrderDetailPage, externalLinkLauncherProvider, supportWhatsappProvider;
import '../../personalization/presentation/my_creations_page.dart';
import '../../returns/returns.dart';
import '../../returns/returns_widgets.dart' show HelpCenterPage;
import '../../shops/presentation/sell_card.dart';
import '../team_invitation.dart';
import 'credits_page.dart';
import 'delete_account_page.dart';
import 'profile_providers.dart';

/// Onglet de la barre du bas qui montre les commandes (accueil, boutique, [créer], panier, commandes, compte).
const homeOrdersTab = 4;

/// Version affichée en bas de « Mon compte ».
const appVersionLabel = 'BurkiBuy · version 1.0';

/// Retours en cours du client (demande envoyée ou acceptée), sur toutes ses commandes.
final myOpenReturnsProvider = FutureProvider.autoDispose<List<ReturnRequest>>((ref) async {
  final client = ref.watch(supabaseClientProvider);
  final uid = client.auth.currentUser?.id;
  if (uid == null) return const [];
  final rows = await client
      .from('return_requests')
      .select('*, orders!inner(number, owner_id)')
      .eq('orders.owner_id', uid)
      .order('created_at', ascending: false);
  return [for (final r in rows) ReturnRequest.fromJson(r)];
});

/// « Mon compte », variante A « Marché » validée le 17/12/2026 (suite de V2-Compte, D109) : en-tête orange avec
/// compteurs, espace équipe, commandes par étape, trois groupes, déconnexion en bas ; réglages derrière la roue.
class AccountTab extends ConsumerWidget {
  const AccountTab({super.key, this.onOpenOrders});

  /// Ouvre l'onglet Commandes (l'étape est demandée par [orderStageRequestProvider]).
  final VoidCallback? onOpenOrders;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final email = ref.watch(currentUserEmailProvider);
    final isStaff = ref.watch(myPermissionsProvider).value?.isNotEmpty ?? false;
    final profile = ref.watch(profileProvider).value;
    final avatarUrl = ref.watch(myAvatarUrlProvider).value;
    final orders = ref.watch(myOrdersProvider).value ?? const <OrderSummary>[];
    final favorites = ref.watch(favoritesProvider).value?.length ?? 0;
    final loyalty = ref.watch(myLoyaltyProvider).value;
    final addresses = ref.watch(addressesProvider).value?.length;
    final returns = ref.watch(myOpenReturnsProvider).value ?? const <ReturnRequest>[];
    final openReturns = returns.where((r) => r.status == 'pending' || r.status == 'accepted').length;
    final loyalMin = ref.watch(consoleSettingsProvider).value?.loyalMin ?? 2;
    final kept = orders.where((o) => o.status != 'cancelled').length;
    final name = [profile?.lastName, profile?.firstName].whereType<String>().join(' ').trim();
    final initials = name.isEmpty
        ? '?'
        : name.split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0].toUpperCase()).join();
    final points = loyalty != null && loyalty.enabled;

    void openStage(String stage) {
      ref.read(orderStageRequestProvider.notifier).open(stage);
      onOpenOrders?.call();
    }

    int count(bool Function(OrderSummary) test) => orders.where(test).length;
    final stages = [
      (Icons.account_balance_wallet_outlined, 'À payer', count(orderToPay), 'topay'),
      (
        Icons.inventory_2_outlined,
        'En préparation',
        count((o) => orderStages.firstWhere((s) => s.$1 == 'ongoing').$3!.contains(o.status)),
        'ongoing',
      ),
      (
        Icons.local_shipping_outlined,
        'En livraison',
        count((o) => orderStages.firstWhere((s) => s.$1 == 'delivery').$3!.contains(o.status)),
        'delivery',
      ),
      (Icons.star_border, 'À noter', count(orderToReview), 'review'),
    ];

    return ColoredBox(
      color: MmColors.surfaceMuted,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          // En-tête vert : identité, statut, réglages, compteurs.
          Container(
            color: MmColors.primary,
            padding: EdgeInsets.fromLTRB(14, MediaQuery.paddingOf(context).top + 12, 14, 18),
            child: Column(
              children: [
                Row(
                  children: [
                    // Photo de profil (correction du 19/12/2026) : un toucher l'affiche en grand ; le crayon ouvre
                    // la modification. Sans photo, les initiales, et un toucher ouvre la modification.
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Semantics(
                          button: true,
                          label: avatarUrl == null ? 'Ajouter une photo de profil' : 'Agrandir la photo de profil',
                          child: InkWell(
                            key: const ValueKey('account-avatar'),
                            customBorder: const CircleBorder(),
                            onTap: () => avatarUrl == null
                                ? context.push(Routes.completeProfile)
                                : showMmImageViewer(context, url: avatarUrl, title: 'Photo de profil'),
                            child: Container(
                              width: 60,
                              height: 60,
                              alignment: Alignment.center,
                              clipBehavior: Clip.antiAlias,
                              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                              child: avatarUrl == null
                                  ? Text(
                                      initials,
                                      style: const TextStyle(
                                        fontFamily: MmFonts.heading,
                                        fontSize: 22,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    )
                                  : Image.network(
                                      avatarUrl,
                                      key: const ValueKey('account-avatar-image'),
                                      width: 60,
                                      height: 60,
                                      fit: BoxFit.cover,
                                      cacheWidth: 180,
                                      errorBuilder: (_, _, _) => Text(
                                        initials,
                                        style: const TextStyle(
                                          fontFamily: MmFonts.heading,
                                          fontSize: 22,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: -4,
                          bottom: -4,
                          child: Semantics(
                            button: true,
                            label: 'Modifier mon profil et ma photo',
                            child: InkWell(
                              key: const ValueKey('account-avatar-edit'),
                              customBorder: const CircleBorder(),
                              onTap: () => context.push(Routes.completeProfile),
                              child: Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: MmColors.ink,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2),
                                ),
                                child: const Icon(Icons.edit, size: 12, color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name.isEmpty ? 'Mon profil' : name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: MmFonts.heading,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: MmColors.onPrimary,
                            ),
                          ),
                          Text(
                            profile?.whatsapp == null ? email : _phone(profile!.whatsapp!),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, color: MmColors.onPrimary),
                          ),
                          if (kept >= loyalMin)
                            Container(
                              key: const ValueKey('account-loyal'),
                              margin: const EdgeInsets.only(top: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: MmColors.brandYellow,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.star, size: 12, color: MmColors.ink),
                                  SizedBox(width: 4),
                                  Text(
                                    'Client fidèle',
                                    style: TextStyle(color: MmColors.ink, fontSize: 11, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('account-settings'),
                      tooltip: 'Réglages',
                      style: IconButton.styleFrom(backgroundColor: Colors.white),
                      icon: const Icon(Icons.settings_outlined, color: MmColors.ink),
                      onPressed: () => context.push(AccountSettingsPage.route),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  spacing: 8,
                  children: [
                    if (points)
                      _Counter(
                        key: const ValueKey('counter-points'),
                        value: _n(loyalty.balance),
                        label: 'Points · ${_n(loyalty.balance * loyalty.config.pointValue)} F',
                        onTap: () => context.push(MyPointsPage.route),
                      )
                    else
                      _Counter(
                        value: addresses == null ? '–' : '$addresses',
                        label: 'Adresses',
                        onTap: () => context.push(Routes.addresses),
                      ),
                    _Counter(
                      key: const ValueKey('counter-favorites'),
                      value: '$favorites',
                      label: 'Favoris',
                      onTap: () => context.push(FavoritesPage.route),
                    ),
                    _Counter(
                      key: const ValueKey('counter-orders'),
                      value: '${orders.length}',
                      label: 'Commandes',
                      onTap: () => openStage('all'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (isStaff)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
              child: Material(
                color: MmColors.ink,
                borderRadius: BorderRadius.circular(14),
                child: ListTile(
                  key: const ValueKey('account-staff'),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: const Icon(Icons.admin_panel_settings_outlined, color: MmColors.highlight),
                  title: const Text(
                    'Espace équipe',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text('Console BurkiBuy', style: TextStyle(color: Color(0xFFD1D5DB))),
                  trailing: const Icon(Icons.chevron_right, color: Colors.white),
                  onTap: () => context.push(Routes.admin),
                ),
              ),
            ),
          TeamInvitationCard(onAccepted: () => ref.invalidate(myPermissionsProvider)),
          const SellCard(),
          // Mes commandes par étape.
          _Card(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(left: 4),
                        child: Text(
                          'Mes commandes',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => openStage('all'),
                      style: TextButton.styleFrom(foregroundColor: MmColors.inkMuted),
                      child: const Text('Tout voir ›', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                    ),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (icon, label, n, stage) in stages)
                      _Stage(
                        key: ValueKey('stage-shortcut-$stage'),
                        icon: icon,
                        label: label,
                        count: n,
                        onTap: () => openStage(stage),
                      ),
                    _Stage(
                      key: const ValueKey('stage-shortcut-returns'),
                      icon: Icons.assignment_return_outlined,
                      label: 'Retours',
                      count: openReturns,
                      onTap: () => context.push(MyReturnsPage.route),
                    ),
                  ],
                ),
              ],
            ),
          ),
          _Group(
            title: 'Mes achats',
            rows: [
              _Row(
                Icons.favorite_border,
                'Favoris et alertes de prix',
                value: '$favorites',
                onTap: () => context.push(FavoritesPage.route),
              ),
              if (points)
                _Row(
                  Icons.stars_outlined,
                  'Mes points',
                  value: _n(loyalty.balance),
                  onTap: () => context.push(MyPointsPage.route),
                ),
              _Row(
                Icons.assignment_return_outlined,
                'Retours et échanges',
                value: openReturns == 0 ? null : '$openReturns en cours',
                onTap: () => context.push(MyReturnsPage.route),
              ),
              if (personalizationEnabled(ref))
                _Row(Icons.brush_outlined, 'Mes créations', onTap: () => context.push(MyCreationsPage.route)),
            ],
          ),
          _Group(
            title: 'Mon profil',
            rows: [
              _Row(
                Icons.badge_outlined,
                'Mes informations',
                warn: profile != null && !profile.isComplete ? 'À compléter' : null,
                onTap: () => context.push(Routes.completeProfile),
              ),
              _Row(
                Icons.location_on_outlined,
                'Mes adresses',
                value: addresses == null ? null : '$addresses',
                onTap: () => context.push(Routes.addresses),
              ),
              _Row(
                Icons.notifications_none_rounded,
                'Notifications',
                value: 'Push, e-mail',
                onTap: () => context.push(NotificationPreferencesPage.route),
              ),
            ],
          ),
          _Group(
            title: 'Aide',
            rows: [
              _Row(Icons.help_outline, 'Centre d’aide et FAQ', onTap: () => context.push(HelpCenterPage.route)),
              if (ref.watch(supportWhatsappProvider).value case final wa?)
                _Row(
                  Icons.chat_outlined,
                  'Écrire à la boutique',
                  value: 'WhatsApp',
                  onTap: () => ref.read(externalLinkLauncherProvider)(Uri.https('wa.me', '/${wa.replaceAll('+', '')}')),
                ),
              _Row(
                Icons.policy_outlined,
                'Conditions et confidentialité',
                onTap: () => context.push(LegalIndexPage.route),
              ),
            ],
          ),
          _Card(
            child: ListTile(
              key: const ValueKey('account-sign-out'),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              leading: const Icon(Icons.logout, color: Color(0xFFB91C1C)),
              title: const Text('Se déconnecter', style: TextStyle(color: Color(0xFFB91C1C))),
              onTap: () => signOutAndGoHome(context, ref),
            ),
          ),
          const SizedBox(height: 14),
          const Center(
            child: Text(appVersionLabel, style: TextStyle(fontSize: 12, color: MmColors.inkMuted)),
          ),
          Center(
            child: TextButton(
              key: const ValueKey('delete-account'),
              style: TextButton.styleFrom(foregroundColor: MmColors.inkMuted),
              onPressed: () => context.push(DeleteAccountPage.route),
              child: const Text('Supprimer mon compte', style: TextStyle(decoration: TextDecoration.underline)),
            ),
          ),
          const SizedBox(height: 18),
        ],
      ),
    );
  }
}

/// « +22670000001 » → « +226 70 00 00 01 ».
String _phone(String p) {
  final m = RegExp(r'^\+226(\d{2})(\d{2})(\d{2})(\d{2})$').firstMatch(p);
  return m == null ? p : '+226 ${m[1]} ${m[2]} ${m[3]} ${m[4]}';
}

String _n(num v) => v.toInt().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '\u202f');

Future<void> signOutAndGoHome(BuildContext context, WidgetRef ref) async {
  await ref.read(pushServiceProvider).beforeSignOut();
  await ref.read(authRepositoryProvider).signOut();
  // Retour à la boutique, en visiteur.
  if (context.mounted) context.go(Routes.home);
}

/// Tuile blanche de « Mon compte » (Material : les lignes gardent leur effet au toucher).
class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = EdgeInsets.zero});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
    child: Material(
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class _Counter extends StatelessWidget {
  const _Counter({super.key, required this.value, required this.label, required this.onTap});

  final String value;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Material(
      color: Colors.white.withValues(alpha: .88),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Column(
            children: [
              Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Stage extends StatelessWidget {
  const _Stage({super.key, required this.icon, required this.label, required this.count, required this.onTap});

  final IconData icon;
  final String label;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            Badge(
              isLabelVisible: count > 0,
              label: Text('$count'),
              backgroundColor: MmColors.brandYellow,
              textColor: MmColors.ink,
              child: Icon(icon, size: 26, color: MmColors.ink),
            ),
            const SizedBox(height: 6),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, height: 1.2)),
          ],
        ),
      ),
    ),
  );
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.rows});

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => _Card(
    padding: const EdgeInsets.only(top: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
          child: Text(
            title.toUpperCase(),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: .6,
              color: MmColors.inkMuted,
            ),
          ),
        ),
        ...rows,
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row(this.icon, this.label, {required this.onTap, this.value, this.warn});

  final IconData icon;
  final String label;
  final String? value;
  final String? warn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
    leading: Icon(icon, color: MmColors.ink),
    title: Text(label, style: const TextStyle(fontSize: 14.5)),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (warn != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(999)),
            child: Text(
              warn!,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF92400E)),
            ),
          )
        else if (value != null)
          Text(value!, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
        const Icon(Icons.chevron_right, color: MmColors.inkMuted),
      ],
    ),
    onTap: onTap,
  );
}

/// Réglages du compte (roue de « Mon compte », planche UX-M-Reglages).
class AccountSettingsPage extends ConsumerWidget {
  const AccountSettingsPage({super.key});

  static const route = '/profil/reglages';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fx = ref.watch(feedbackPrefsProvider);
    final fxLabel = [if (fx.animations) 'Animations', if (fx.sounds) 'sons'].join(', ');
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Réglages')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _Group(
            title: 'Compte',
            rows: [
              _Row(Icons.badge_outlined, 'Mes informations', onTap: () => context.push(Routes.completeProfile)),
              _Row(Icons.lock_outline, 'Mot de passe', onTap: () => context.push(Routes.resetPassword)),
            ],
          ),
          _Group(
            title: 'Préférences',
            rows: [
              _Row(
                Icons.notifications_none_rounded,
                'Notifications',
                value: 'Push, e-mail',
                onTap: () => context.push(NotificationPreferencesPage.route),
              ),
              _Row(
                Icons.auto_awesome_outlined,
                'Animations et sons',
                value: fxLabel.isEmpty ? 'Coupés' : fxLabel[0].toUpperCase() + fxLabel.substring(1),
                onTap: () => context.push(FeedbackSettingsPage.route),
              ),
            ],
          ),
          _Group(
            title: 'Informations',
            rows: [
              _Row(
                Icons.policy_outlined,
                'Conditions et confidentialité',
                onTap: () => context.push(LegalIndexPage.route),
              ),
              _Row(Icons.help_outline, 'Centre d’aide', onTap: () => context.push(HelpCenterPage.route)),
              // Crédits des modèles 3D : seulement avec la personnalisation (D20).
              if (personalizationEnabled(ref))
                _Row(Icons.info_outline, 'Crédits', onTap: () => context.push(CreditsPage.route)),
            ],
          ),
          _Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.logout, color: Color(0xFFB91C1C)),
                  title: const Text('Se déconnecter', style: TextStyle(color: Color(0xFFB91C1C))),
                  onTap: () => signOutAndGoHome(context, ref),
                ),
                ListTile(
                  leading: const Icon(Icons.delete_outline, color: Color(0xFFB91C1C)),
                  title: const Text('Supprimer mon compte', style: TextStyle(color: Color(0xFFB91C1C))),
                  onTap: () => context.push(DeleteAccountPage.route),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Text(
              developedBy,
              key: ValueKey('developed-by'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
            ),
          ),
        ],
      ),
    );
  }
}

/// Réglages › Animations et sons (D108) : pour ce téléphone.
class FeedbackSettingsPage extends ConsumerWidget {
  const FeedbackSettingsPage({super.key});

  static const route = '/profil/animations-sons';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fx = ref.watch(feedbackPrefsProvider);
    final set = ref.read(feedbackPrefsProvider.notifier).set;
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Animations et sons')),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          MmTile(
            children: [
              MmSettingSwitch(
                key: const ValueKey('fx-animations'),
                label: 'Animations',
                hint: 'Ajout au panier, favori, paiement, ouverture d’un article.',
                value: fx.animations,
                onChanged: (v) => set(animations: v),
              ),
              MmSettingSwitch(
                key: const ValueKey('fx-sounds'),
                label: 'Sons',
                hint: 'Sons courts sur les validations. Muets quand le téléphone est en silencieux.',
                value: fx.sounds,
                onChanged: (v) {
                  set(sounds: v);
                  if (v) ref.read(feedbackProvider).play(MmSound.ok);
                },
              ),
              MmSettingSwitch(
                key: const ValueKey('fx-vibrations'),
                label: 'Vibrations',
                hint: 'Petite vibration sur les validations.',
                value: fx.vibrations,
                onChanged: (v) {
                  set(vibrations: v);
                  if (v) ref.read(feedbackProvider).haptic(MmHaptic.success);
                },
              ),
            ],
          ),
          const SizedBox(height: MmSpace.s3),
          const MmSettingNote(
            'Si le téléphone demande moins d’animations (accessibilité), l’application les retire aussi. Ce réglage ne '
            'vaut que pour ce téléphone.',
          ),
        ],
      ),
    );
  }
}

/// Retours et échanges du client, toutes commandes confondues ; une ligne ouvre la commande.
class MyReturnsPage extends ConsumerWidget {
  const MyReturnsPage({super.key});

  static const route = '/profil/retours';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(myOpenReturnsProvider);
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Retours et échanges')),
      body: switch (list) {
        AsyncData(:final value) when value.isEmpty => const MmEmptyState(
          icon: Icons.assignment_return_outlined,
          title: 'Aucun retour',
          message: 'Pour retourner ou échanger un article, ouvrez la commande concernée.',
        ),
        AsyncData(:final value) => ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            for (final r in value)
              Padding(
                padding: const EdgeInsets.only(bottom: MmSpace.s2),
                child: Material(
                  color: MmColors.tile,
                  borderRadius: BorderRadius.circular(14),
                  child: ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    leading: const Icon(Icons.assignment_return_outlined),
                    title: Text(r.orderNumber ?? 'Commande', style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      '${returnWishes[r.wish] ?? r.wish} · ${returnStatuses[r.status] ?? r.status}\n'
                      'Demandé le ${mmDateTime(r.createdAt)}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(OrderDetailPage.routeFor(r.orderId)),
                  ),
                ),
              ),
          ],
        ),
        AsyncError(:final error) => MmErrorState(
          message: mmErrorMessage(error, 'Chargement impossible.'),
          offline: mmIsOffline(error),
          onRetry: () => ref.invalidate(myOpenReturnsProvider),
        ),
        _ => const MmListSkeleton(rows: 3),
      },
    );
  }
}
