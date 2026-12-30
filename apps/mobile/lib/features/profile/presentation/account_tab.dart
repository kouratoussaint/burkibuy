import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/rules/text_size.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../shops/presentation/options/option_parts.dart' show OptionRow;
import 'preferences_pages.dart' show TextSizePage;
import '../../../core/config/contact.dart' show developedBy;
import '../../../core/feedback/feedback.dart';
import '../../../core/push/push_service.dart';
import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_image_viewer.dart';
import '../../../design_system/components/mm_setting_row.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../../admin/data/console_settings.dart';
import '../../cart/presentation/cart_page.dart' show CartButton;
import '../../catalog/presentation/shop/product_page.dart' show FavoritesPage;
import '../../catalog/presentation/shop/shop_providers.dart';
import '../../legal/legal_page.dart';
import '../../loyalty/data/loyalty_repository.dart';
import '../../loyalty/presentation/my_points_page.dart';
import '../../notifications/presentation/notification_preferences_page.dart';
import '../../orders/data/orders_repository.dart' show OrderSummary;
import '../../orders/presentation/checkout_page.dart' show myOrdersProvider;
import '../../orders/presentation/my_orders_section.dart';
import '../../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider, supportWhatsappProvider;
import '../../returns/return_pages.dart' show MyReturnsPage;
import '../../returns/returns.dart';
import '../../returns/returns_widgets.dart' show HelpCenterPage;
import '../../shops/presentation/sell_card.dart';
import '../team_invitation.dart';
import 'delete_account_page.dart';
import 'profile_providers.dart';

/// Version affichée en bas de « Mon compte ».
const appVersionLabel = 'BurkiBuy · version 1.0';

/// « Mon compte », concept A du design mixte (maquette KM-Compte, 27/12/2026) : en-tête vert avec compteurs et
/// panier, espace équipe, « Ma boutique » pour un vendeur, commandes par étape, réglages directement sur la page.
class AccountTab extends ConsumerWidget {
  const AccountTab({super.key, this.onOpenOrders});

  /// Ouvre « Mes commandes » (l'étape est demandée par [orderStageRequestProvider]).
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
    final addressList = ref.watch(addressesProvider).value;
    final addresses = addressList?.length;
    // Ville de l'adresse par défaut (maquette KM-Compte : « Ouagadougou · … »).
    final city = (addressList?.where((a) => a.isDefault).firstOrNull ?? addressList?.firstOrNull)?.city;
    final returns = ref.watch(myReturnsProvider).value ?? const <ReturnInfo>[];
    final openReturns = returns.where((r) => !r.stage.finished).length;
    final loyalMin = ref.watch(consoleSettingsProvider).value?.loyalMin ?? 2;
    final kept = orders.where((o) => o.status != 'cancelled').length;
    final name = [profile?.lastName, profile?.firstName].whereType<String>().join(' ').trim();
    final initials = name.isEmpty
        ? '?'
        : name.split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0].toUpperCase()).join();
    final points = loyalty != null && loyalty.enabled;
    final fx = ref.watch(feedbackPrefsProvider);
    final fxLabel = [if (fx.animations) 'Animations', if (fx.sounds) 'sons'].join(', ');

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
          // En-tête vert du concept A (maquette KM-Compte) : identité, modifier, panier, compteurs.
          Container(
            color: MmColors.primary,
            padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 14, 12, 16),
            child: Column(
              children: [
                Row(
                  children: [
                    // Photo de profil (correction du 19/12/2026) : un toucher l'affiche en grand ; sans photo, les
                    // initiales sur rond jaune, et un toucher ouvre la modification.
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
                          decoration: const BoxDecoration(color: MmColors.brandYellow, shape: BoxShape.circle),
                          child: avatarUrl == null
                              ? Text(initials, style: _initialsStyle)
                              : Image.network(
                                  avatarUrl,
                                  key: const ValueKey('account-avatar-image'),
                                  width: 60,
                                  height: 60,
                                  fit: BoxFit.cover,
                                  cacheWidth: 180,
                                  errorBuilder: (_, _, _) => Text(initials, style: _initialsStyle),
                                ),
                        ),
                      ),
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
                            [?city, profile?.whatsapp == null ? email : _phone(profile!.whatsapp!)].join(' · '),
                            maxLines: 2,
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
                      key: const ValueKey('account-avatar-edit'),
                      tooltip: 'Modifier mon profil',
                      style: _headerButton,
                      icon: const Icon(Icons.edit_outlined, color: MmColors.onPrimary),
                      onPressed: () => context.push(Routes.completeProfile),
                    ),
                    const SizedBox(width: 6),
                    CartButton(background: Colors.white.withValues(alpha: .14)),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  spacing: 8,
                  children: [
                    // Une seule entrée par page (correction du 27/12/2026) : points, favoris et adresses ici ;
                    // commandes et retours dans « Mes commandes ».
                    if (points)
                      _Counter(
                        key: const ValueKey('counter-points'),
                        value: _n(loyalty.balance),
                        label: 'Points · ${_n(loyalty.balance * loyalty.config.pointValue)} F',
                        onTap: () => context.push(MyPointsPage.route),
                      ),
                    _Counter(
                      key: const ValueKey('counter-favorites'),
                      value: '$favorites',
                      label: 'Favoris',
                      onTap: () => context.push(FavoritesPage.route),
                    ),
                    _Counter(
                      key: const ValueKey('counter-addresses'),
                      value: addresses == null ? '–' : '$addresses',
                      label: 'Adresses',
                      onTap: () => context.push(Routes.addresses),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (isStaff)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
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
          // Vendeur : bouton « Ma boutique » ; l'invitation à vendre reste sur l'accueil (design mixte, 27/12/2026).
          const SellCard(offer: false),
          // Mes commandes par étape.
          _Card(
            padding: const EdgeInsets.fromLTRB(10, 4, 6, 14),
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
                          style: TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 16),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => openStage('all'),
                      style: TextButton.styleFrom(foregroundColor: MmColors.primary),
                      child: const Text('Tout voir', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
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
          // Réglages sortis de la roue (design mixte, 27/12/2026) : tout est sur cette page.
          _Group(
            title: 'Mon compte',
            rows: [
              _Row(
                Icons.badge_outlined,
                'Mes informations',
                warn: profile != null && !profile.isComplete ? 'À compléter' : null,
                onTap: () => context.push(Routes.completeProfile),
              ),
              _Row(Icons.lock_outline, 'Mot de passe', onTap: () => context.push(Routes.resetPassword)),
              _Row(
                Icons.notifications_none_rounded,
                'Notifications',
                value: 'Push, e-mail',
                onTap: () => context.push(NotificationPreferencesPage.route),
              ),
            ],
          ),
          _Group(
            title: 'Ce téléphone',
            rows: [
              _Row(
                Icons.auto_awesome_outlined,
                'Animations et sons',
                value: fxLabel.isEmpty ? 'Coupés' : fxLabel[0].toUpperCase() + fxLabel.substring(1),
                onTap: () => context.push(FeedbackSettingsPage.route),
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
                  'Écrire à BurkiBuy',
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
              leading: const _RowIcon(Icons.logout, color: Color(0xFFB91C1C), tint: Color(0xFFFDE2E2)),
              title: const Text('Se déconnecter', style: TextStyle(color: Color(0xFFB91C1C))),
              onTap: () => signOutAndGoHome(context, ref),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: TextButton(
              key: const ValueKey('delete-account'),
              style: TextButton.styleFrom(foregroundColor: MmColors.inkMuted),
              onPressed: () => context.push(DeleteAccountPage.route),
              child: const Text('Supprimer mon compte', style: TextStyle(decoration: TextDecoration.underline)),
            ),
          ),
          const SizedBox(height: 14),
          const Center(
            child: Text(
              '$appVersionLabel · $developedBy',
              key: ValueKey('developed-by'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
            ),
          ),
          const SizedBox(height: 18),
        ],
      ),
    );
  }
}

const _initialsStyle = TextStyle(
  fontFamily: MmFonts.heading,
  fontSize: 21,
  fontWeight: FontWeight.w700,
  color: MmColors.ink,
);

/// Boutons carrés translucides de l'en-tête vert (modifier, panier).
final _headerButton = IconButton.styleFrom(
  backgroundColor: Colors.white.withValues(alpha: .14),
  fixedSize: const Size(44, 44),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
);

/// Compte d'un invité, concept A (correction du 27/12/2026) : en-tête vert sous l'heure du téléphone avec panier,
/// « Créer un compte » en jaune, « Se connecter » ; mêmes groupes que le compte ; fonctions réservées verrouillées.
class GuestAccountTab extends ConsumerWidget {
  const GuestAccountTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fx = ref.watch(feedbackPrefsProvider);
    final fxLabel = [if (fx.animations) 'Animations', if (fx.sounds) 'sons'].join(', ');
    return ColoredBox(
      color: MmColors.surfaceMuted,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            color: MmColors.primary,
            padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 14, 12, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: const BoxDecoration(color: MmColors.brandYellow, shape: BoxShape.circle),
                      child: const Icon(Icons.person_outline, size: 30, color: MmColors.ink),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bienvenue',
                            style: TextStyle(
                              fontFamily: MmFonts.heading,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: MmColors.onPrimary,
                            ),
                          ),
                          Text('Vous commandez sans compte', style: TextStyle(fontSize: 13, color: MmColors.onPrimary)),
                        ],
                      ),
                    ),
                    CartButton(background: Colors.white.withValues(alpha: .14)),
                  ],
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('guest-create-account'),
                          style: FilledButton.styleFrom(
                            backgroundColor: MmColors.brandYellow,
                            foregroundColor: MmColors.ink,
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () => context.push(Routes.signUp),
                          icon: const Icon(Icons.person_add_alt, size: 18),
                          label: const FittedBox(
                            child: Text('Créer un compte', maxLines: 1, style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ),
                      ),
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('guest-sign-in'),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white.withValues(alpha: .14),
                            foregroundColor: MmColors.onPrimary,
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () => context.push(Routes.signIn),
                          icon: const Icon(Icons.login, size: 18),
                          label: const FittedBox(
                            child: Text('Se connecter', maxLines: 1, style: TextStyle(fontWeight: FontWeight.w600)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _Group(
            title: 'Mes commandes',
            rows: [_Row(Icons.search, 'Retrouver ma commande', onTap: () => context.push(Routes.findOrder))],
          ),
          _Group(
            title: 'Ce téléphone',
            rows: [
              // Notifications : seulement une fois la session invitée ouverte (premier panier).
              if (ref.watch(currentUserIdProvider) != null)
                _Row(
                  Icons.notifications_none_rounded,
                  'Notifications',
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
            title: 'Aide',
            rows: [
              _Row(Icons.help_outline, 'Centre d’aide et FAQ', onTap: () => context.push(HelpCenterPage.route)),
              if (ref.watch(supportWhatsappProvider).value case final wa?)
                _Row(
                  Icons.chat_outlined,
                  'Écrire à BurkiBuy',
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
          _Group(
            title: 'Avec un compte',
            rows: [
              for (final (icon, label) in const [
                (Icons.favorite_border, 'Favoris et alertes'),
                (Icons.star_outline_rounded, 'Mes avis'),
                (Icons.assignment_return_outlined, 'Retours et échanges'),
              ])
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  leading: _RowIcon(icon, color: MmColors.inkMuted, tint: MmColors.surfaceMuted),
                  title: Text(label, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
                  trailing: const Icon(Icons.lock_outline, size: 20, color: MmColors.inkMuted),
                  onTap: () => context.push(Routes.signUp),
                ),
            ],
          ),
          const SizedBox(height: 18),
          const Center(
            child: Text(
              '$appVersionLabel · $developedBy',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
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
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
    child: Material(
      color: MmColors.tile,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: MmColors.border),
      ),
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
      color: Colors.white.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(
                // Poppins n'a pas l'espace fine : espace insécable ordinaire entre les milliers.
                value.replaceAll('\u202f', '\u00a0'),
                style: const TextStyle(
                  fontFamily: MmFonts.heading,
                  fontWeight: FontWeight.w700,
                  fontSize: 18,
                  color: MmColors.highlight,
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: MmColors.onPrimary),
              ),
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
              child: Icon(icon, size: 26, color: MmColors.primary),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1),
              style: TextStyle(
                fontSize: MediaQuery.sizeOf(context).width < 350 ? 10 : 11,
                height: 1.2,
                letterSpacing: 0,
              ),
            ),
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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 0),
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
      _Card(child: Column(children: rows)),
    ],
  );
}

/// Icône des lignes de « Mon compte » : pastille teintée (maquette KM-Compte).
class _RowIcon extends StatelessWidget {
  const _RowIcon(this.icon, {this.color = MmColors.primary, this.tint = MmColors.iconTint});

  final IconData icon;
  final Color color;
  final Color tint;

  @override
  Widget build(BuildContext context) => Container(
    width: 34,
    height: 34,
    decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(9)),
    child: Icon(icon, size: 19, color: color),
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
    leading: _RowIcon(icon),
    title: Text(label, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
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
              OptionRow(
                key: const ValueKey('text-size'),
                divider: false,
                icon: Icons.format_size_rounded,
                tone: MmTone.info,
                label: 'Taille du texte',
                value: ref.watch(textSizeProvider)?.label ?? 'Comme le téléphone',
                onTap: () => context.push(TextSizePage.route),
              ),
            ],
          ),
          const SizedBox(height: MmSpace.s3),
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
