import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/contact.dart' show developedBy;
import '../../../core/feedback/feedback.dart';
import '../../../core/router/app_router.dart';
import '../../../core/rules/app_guide.dart';
import '../../../core/rules/text_size.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_image_viewer.dart';
import '../../../design_system/components/mm_setting_row.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../../cart/presentation/cart_page.dart' show CartButton;
import '../../catalog/presentation/shop/product_page.dart' show FavoritesPage;
import '../../catalog/presentation/shop/shop_providers.dart';
import '../../home/presentation/home_shell_page.dart' show replayGuide;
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
import '../team_invitation.dart';
import 'account_team.dart';
import 'delete_account_page.dart';
import 'preferences_pages.dart' show MyPreferencesPage, TextSizePage, payChoices;
import 'profile_providers.dart';
import 'widgets/account_rows.dart';
import 'widgets/sign_out.dart';
import '../../offers/offers.dart';
import '../../offers/offers_pages.dart' show OffersPage;

/// Version affichée en bas de « Mon compte ».
const appVersionLabel = 'BurkiBuy, version 1.0';

/// Compte (proposition B, maquettes CB-1 à CB-6, 30/12/2026) : la même page pour tous. Seul le haut change : la
/// boutique d'un vendeur, le travail d'un membre de l'équipe. Une seule entrée par page.
class AccountTab extends ConsumerWidget {
  const AccountTab({super.key, this.onOpenOrders});

  /// Ouvre « Mes commandes » (l'étape est demandée par [orderStageRequestProvider]).
  final VoidCallback? onOpenOrders;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).value;
    final orders = ref.watch(myOrdersProvider).value ?? const <OrderSummary>[];
    final favorites = ref.watch(favoritesProvider).value?.length ?? 0;
    final loyalty = ref.watch(myLoyaltyProvider).value;
    final offers = ref.watch(myOffersProvider).value;
    final points = loyalty != null && loyalty.enabled;
    final addresses = ref.watch(addressesProvider).value;
    // Ville de l'adresse principale.
    final city = (addresses?.where((a) => a.isDefault).firstOrNull ?? addresses?.firstOrNull)?.city;
    final openReturns = (ref.watch(myReturnsProvider).value ?? const <ReturnInfo>[])
        .where((r) => !r.stage.finished)
        .length;
    final payment = ref.watch(shoppingPreferencesProvider).value?.payment;
    final notices = ref.watch(notificationPreferencesProvider).value;
    final kinds = [
      if (notices != null) ...[
        notices.orders,
        notices.payments,
        notices.promotions,
        notices.favorites,
        notices.reopen,
        notices.points,
        notices.account,
      ],
    ];

    void openStage(String stage) {
      ref.read(orderStageRequestProvider.notifier).open(stage);
      onOpenOrders?.call();
    }

    int count(bool Function(OrderSummary) test) => orders.where(test).length;
    int inStage(String key) => count((o) => orderStages.firstWhere((s) => s.$1 == key).$3!.contains(o.status));
    final stages = [
      (Icons.account_balance_wallet_outlined, 'À payer', count(orderToPay), 'topay'),
      (Icons.inventory_2_outlined, 'En préparation', inStage('ongoing'), 'ongoing'),
      (Icons.local_shipping_outlined, 'En livraison', inStage('delivery'), 'delivery'),
      (Icons.star_border, 'À noter', count(orderToReview), 'review'),
    ];

    return ColoredBox(
      color: MmColors.surfaceMuted,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const _Header(),
          TeamInvitationCard(onAccepted: () => ref.invalidate(myPermissionsProvider)),
          const AccountShopBlock(),
          const AccountTeamBlock(),
          _Orders(stages: stages, onOpen: openStage),
          AccountBlock(
            rows: [
              AccountRow(
                Icons.assignment_return_outlined,
                'Retours et échanges',
                key: const ValueKey('stage-shortcut-returns'),
                value: openReturns == 0 ? null : '$openReturns en cours',
                onTap: () => context.push(MyReturnsPage.route),
              ),
              AccountRow(
                Icons.favorite_border,
                'Favoris',
                key: const ValueKey('counter-favorites'),
                value: favorites == 0 ? null : '$favorites',
                onTap: () => context.push(FavoritesPage.route),
              ),
              if (points)
                AccountRow(
                  Icons.card_giftcard_rounded,
                  'Mes points',
                  key: const ValueKey('counter-points'),
                  value: loyalty.balance == 0
                      ? null
                      : '${_n(loyalty.balance)}, soit ${_n(loyalty.balance * loyalty.config.pointValue)} F',
                  onTap: () => context.push(MyPointsPage.route),
                ),
              if (offers != null && !offers.isEmpty)
                AccountRow(
                  Icons.redeem_rounded,
                  'Bons et parrainage',
                  key: const ValueKey('my-offers'),
                  value: offers.vouchers.isEmpty
                      ? null
                      : '${offers.vouchers.length} bon${offers.vouchers.length > 1 ? 's' : ''}',
                  onTap: () => context.push(OffersPage.route),
                ),
              AccountRow(
                Icons.location_on_outlined,
                'Mes adresses',
                key: const ValueKey('counter-addresses'),
                value: city,
                onTap: () => context.push(Routes.addresses),
              ),
            ],
          ),
          AccountBlock(
            title: 'Réglages',
            rows: [
              AccountRow(
                Icons.person_outline,
                'Mes informations',
                value: profile != null && !profile.isComplete ? 'À compléter' : null,
                warn: true,
                onTap: () => context.push(Routes.completeProfile),
              ),
              AccountRow(Icons.lock_outline, 'Mot de passe', onTap: () => context.push(Routes.resetPassword)),
              AccountRow(
                Icons.account_balance_wallet_outlined,
                'Mes préférences',
                key: const ValueKey('my-preferences'),
                value: payment == null || payment == 'ask'
                    ? null
                    : payChoices.where((c) => c.$1 == payment).firstOrNull?.$2,
                onTap: () => context.push(MyPreferencesPage.route),
              ),
              AccountRow(
                Icons.notifications_none_rounded,
                'Notifications',
                value: kinds.isEmpty ? null : '${kinds.where((on) => on).length} sur ${kinds.length}',
                onTap: () => context.push(NotificationPreferencesPage.route),
              ),
              ..._phoneRows(context, ref),
            ],
          ),
          const _Help(),
          AccountBlock(
            rows: [
              AccountRow(
                Icons.logout,
                'Se déconnecter',
                key: const ValueKey('account-sign-out'),
                color: accountRed,
                chevron: false,
                onTap: () => signOutAndGoHome(context, ref),
              ),
            ],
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
          const _Version(),
        ],
      ),
    );
  }
}

/// Réglages gardés sur ce téléphone, avec ou sans compte.
List<Widget> _phoneRows(BuildContext context, WidgetRef ref) {
  final fx = ref.watch(feedbackPrefsProvider);
  return [
    AccountRow(
      Icons.format_size_rounded,
      'Taille du texte',
      key: const ValueKey('text-size'),
      value: ref.watch(textSizeProvider)?.label ?? 'Automatique',
      onTap: () => context.push(TextSizePage.route),
    ),
    AccountRow(
      Icons.auto_awesome_outlined,
      'Animations et sons',
      value: fx.animations && fx.sounds
          ? 'Activés'
          : fx.animations || fx.sounds
          ? (fx.sounds ? 'Sons' : 'Animations')
          : 'Coupés',
      onTap: () => context.push(FeedbackSettingsPage.route),
    ),
  ];
}

/// En-tête vert : la photo s'affiche en grand, le nom ouvre « Mes informations ».
class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).value;
    final avatarUrl = ref.watch(myAvatarUrlProvider).value;
    final name = [profile?.lastName, profile?.firstName].whereType<String>().join(' ').trim();
    final initials = name.isEmpty
        ? '?'
        : name.split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0].toUpperCase()).join();
    final contact = profile?.whatsapp == null ? ref.watch(currentUserEmailProvider) : _phone(profile!.whatsapp!);
    void edit() => context.push(Routes.completeProfile);
    return Container(
      color: MmColors.primary,
      padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 14, 8, 14),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: avatarUrl == null ? 'Ajouter une photo de profil' : 'Agrandir la photo de profil',
            child: InkWell(
              key: const ValueKey('account-avatar'),
              customBorder: const CircleBorder(),
              onTap: () =>
                  avatarUrl == null ? edit() : showMmImageViewer(context, url: avatarUrl, title: 'Photo de profil'),
              child: Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                clipBehavior: Clip.antiAlias,
                decoration: const BoxDecoration(color: MmColors.brandYellow, shape: BoxShape.circle),
                child: avatarUrl == null
                    ? Text(initials, style: _initialsStyle)
                    : Image.network(
                        avatarUrl,
                        key: const ValueKey('account-avatar-image'),
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                        cacheWidth: 168,
                        errorBuilder: (_, _, _) => Text(initials, style: _initialsStyle),
                      ),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              key: const ValueKey('account-avatar-edit'),
              borderRadius: BorderRadius.circular(12),
              onTap: edit,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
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
                        ),
                        const Icon(Icons.chevron_right, color: MmColors.onPrimary),
                      ],
                    ),
                    Text(
                      contact,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, color: MmColors.onPrimary),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const CartButton(),
        ],
      ),
    );
  }
}

/// Mes commandes par étape, avec le nombre en jaune.
class _Orders extends StatelessWidget {
  const _Orders({required this.stages, required this.onOpen});

  final List<(IconData, String, int, String)> stages;
  final void Function(String stage) onOpen;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
    child: Material(
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 6, 12),
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Text(
                      'Mes commandes',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 16),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => onOpen('all'),
                  style: TextButton.styleFrom(foregroundColor: MmColors.primary),
                  child: const Text('Tout voir', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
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
                    onTap: () => onOpen(stage),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _Help extends ConsumerWidget {
  const _Help();

  @override
  Widget build(BuildContext context, WidgetRef ref) => AccountBlock(
    title: 'Aide',
    rows: [
      AccountRow(Icons.help_outline, 'Questions fréquentes', onTap: () => context.push(HelpCenterPage.route)),
      if (!(ref.watch(appGuideProvider).value ?? const AppGuide()).isEmpty)
        AccountRow(
          Icons.play_circle_outline_rounded,
          'Revoir le guide',
          key: const ValueKey('guide-replay'),
          onTap: () => replayGuide(context, ref),
        ),
      if (ref.watch(supportWhatsappProvider).value case final wa?)
        AccountRow(
          Icons.chat_outlined,
          'Écrire à BurkiBuy',
          value: 'WhatsApp',
          onTap: () => ref.read(externalLinkLauncherProvider)(Uri.https('wa.me', '/${wa.replaceAll('+', '')}')),
        ),
      AccountRow(
        Icons.description_outlined,
        'Conditions et confidentialité',
        onTap: () => context.push(LegalIndexPage.route),
      ),
    ],
  );
}

class _Version extends StatelessWidget {
  const _Version();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
    child: Text(
      '$appVersionLabel. $developedBy',
      key: ValueKey('developed-by'),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
    ),
  );
}

const _initialsStyle = TextStyle(
  fontFamily: MmFonts.heading,
  fontSize: 19,
  fontWeight: FontWeight.w700,
  color: MmColors.ink,
);

/// Compte d'un visiteur (maquette CB-7) : créer un compte, se connecter, retrouver sa commande, réglages du téléphone.
class GuestAccountTab extends ConsumerWidget {
  const GuestAccountTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    Widget label(String t) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(t, maxLines: 1, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
    );
    return ColoredBox(
      color: MmColors.surfaceMuted,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            color: MmColors.primary,
            padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 14, 8, 18),
            child: Column(
              children: [
                const Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bienvenue',
                            style: TextStyle(
                              fontFamily: MmFonts.heading,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              color: MmColors.onPrimary,
                            ),
                          ),
                          Text(
                            'Un compte garde vos commandes et vos favoris.',
                            style: TextStyle(fontSize: 14, color: MmColors.onPrimary),
                          ),
                        ],
                      ),
                    ),
                    CartButton(),
                  ],
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: FilledButton(
                          key: const ValueKey('guest-create-account'),
                          style: FilledButton.styleFrom(
                            backgroundColor: MmColors.brandYellow,
                            foregroundColor: MmColors.ink,
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: shape,
                          ),
                          onPressed: () => context.push(Routes.signUp),
                          child: label('Créer un compte'),
                        ),
                      ),
                      Expanded(
                        child: OutlinedButton(
                          key: const ValueKey('guest-sign-in'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: MmColors.onPrimary,
                            side: const BorderSide(color: MmColors.onPrimary),
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: shape,
                          ),
                          onPressed: () => context.push(Routes.signIn),
                          child: label('Se connecter'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          AccountBlock(
            rows: [AccountRow(Icons.search, 'Retrouver ma commande', onTap: () => context.push(Routes.findOrder))],
          ),
          AccountBlock(
            title: 'Réglages',
            rows: [
              // Notifications : seulement une fois la session invitée ouverte (premier panier).
              if (ref.watch(currentUserIdProvider) != null)
                AccountRow(
                  Icons.notifications_none_rounded,
                  'Notifications',
                  onTap: () => context.push(NotificationPreferencesPage.route),
                ),
              ..._phoneRows(context, ref),
            ],
          ),
          const _Help(),
          const SizedBox(height: 10),
          const _Version(),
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
                fontSize: MediaQuery.sizeOf(context).width < 350 ? 10.5 : 12,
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
