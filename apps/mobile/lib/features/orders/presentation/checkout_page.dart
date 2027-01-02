import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_motion.dart';

import '../../catalog/presentation/shop/shop_widgets.dart' show PillButton;
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../../cart/presentation/cart_page.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../../core/ids.dart';
import '../../loyalty/data/loyalty_repository.dart';
import '../../loyalty/presentation/loyalty_checkout.dart';
import '../../pricing/presentation/quote_widgets.dart' show sampleTariffMessage;
import '../../profile/data/profile_repository.dart';
import '../../profile/presentation/address_form_page.dart';
import '../../profile/presentation/profile_providers.dart';
import '../data/orders_repository.dart';
import 'checkout_items.dart';
import 'order_group_page.dart';
import '../../shops/admin/market_widgets.dart' show marketPhone;
import 'order_parts.dart';
import '../data/order_shop.dart';
import '../../cart/data/cart_rules.dart' show shareDiscount;
import '../../catalog/domain/shop_models.dart' show estimatedArrival;
import '../../catalog/presentation/shop/shop_providers.dart' show deliveryLeadProvider;
import '../../cart/data/cart_repository.dart' show CartGroup;
import 'order_tracking_widgets.dart' show friendlyDay;
import '../../../core/router/app_router.dart' show Routes;
import '../../../design_system/components/mm_v2.dart' show MmEmptyState;
import '../../home/presentation/home_shell_page.dart' show homeTabRequestProvider, homeShopTab;
import '../../payments/mobile_money.dart' show mobileMoneyMethodsProvider;
import '../../payments/mobile_money_widgets.dart';
import '../../payments/payment_logos.dart' show MobileMoneyLogo;
import '../../auth/presentation/guest_widgets.dart' show GuestAccountOffer;
import '../../profile/domain/phone.dart';
import '../../notifications/presentation/notifications_page.dart' show notificationsRepositoryProvider;
import '../../places/place.dart';
import '../../places/place_widgets.dart';
import '../../offers/offers.dart';
import '../../offers/offers_pages.dart' show VoucherCard;

final ordersRepositoryProvider = Provider<OrdersRepository>(
  (ref) => OrdersRepository(ref.watch(supabaseClientProvider)),
);
final checkoutSettingsProvider = FutureProvider.autoDispose<CheckoutSettings>(
  (ref) => ref.watch(ordersRepositoryProvider).settings(),
);
final deliveryFeeProvider = FutureProvider.autoDispose.family<int, String>(
  (ref, city) => ref.watch(ordersRepositoryProvider).deliveryFee(city),
);
final myOrdersProvider = FutureProvider.autoDispose<List<OrderSummary>>((ref) {
  ref.watch(currentUserIdProvider);
  return ref.watch(ordersRepositoryProvider).myOrders();
});

/// Tunnel de commande (lot 6.4) : mode de remise, adresse, récapitulatif, validation.
/// La clé d'idempotence est créée à l'ouverture et réutilisée à chaque nouvel essai :
/// une validation répétée après une coupure renvoie la même commande.
class CheckoutPage extends ConsumerStatefulWidget {
  /// « Nom Prénom » (D68) : le premier mot est le nom, le reste le prénom. Facultatif ; un seul mot est accepté
  /// (rangé dans le nom). Vide : aucune identité (seul le numéro WhatsApp est obligatoire, D69).
  static ({String? last, String? first}) splitName(String input) {
    final words = input.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return (last: null, first: null);
    return (last: words.first, first: words.length > 1 ? words.skip(1).join(' ') : null);
  }

  /// Coordonnées à demander : seulement si le numéro WhatsApp manque (D69).
  static bool needsContact(Profile? p) => p == null || p.whatsapp == null;

  const CheckoutPage({super.key});

  static const route = '/commande';

  /// Adresse e-mail plausible (même règle que le serveur).
  static bool validEmail(String v) => RegExp(r'^[^@\s]+@[^@\s]+\.[a-z]{2,}$').hasMatch(v.trim().toLowerCase());

  @override
  ConsumerState<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends ConsumerState<CheckoutPage> {
  final String _key = newAssetId();
  final _note = TextEditingController();
  // Sans compte ou profil incomplet : coordonnées et adresse saisies ici (maquette V4-Invite-Commande).
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _city = TextEditingController();
  final _spot = TextEditingController();
  Place _spotPlace = const Place();
  // D96 (maquette EC-M-Invite) : sans compte, e-mail facultatif pour le suivi, et accord pour les offres.
  final _email = TextEditingController();
  bool _emailOffers = false;
  // Lot C3 : code promo vérifié par le serveur, appliqué à la validation.
  final _promoField = TextEditingController();
  ({String code, int discountFcfa, String? shopId, String? shop})? _promo;
  String? _promoError;
  // Lot FI : récompense de fidélité choisie (un article, des points ou un palier).
  LoyaltyReward? _reward;
  bool _checkingPromo = false;

  /// Livraison ou retrait, vendeur par vendeur (B10).
  final _modes = <String, Fulfillment>{};

  /// Payer tout de suite par mobile money, en une fois à BurkiBuy ; sinon à la réception, vendeur par vendeur.
  /// Boutiques payées maintenant par choix du client ; celles sans paiement à la livraison le sont toujours.
  final _payChoice = <String, bool>{};
  Set<String> _lastPayNow = const {};
  bool _pickAddress = false;
  String? _addressId;
  bool _placing = false;
  String? _error;
  PlacedOrder? _placed;

  @override
  void dispose() {
    _note.dispose();
    _name.dispose();
    _phone.dispose();
    _city.dispose();
    _spot.dispose();
    _email.dispose();
    _promoField.dispose();
    super.dispose();
  }

  Future<void> _applyPromo([String? voucher]) async {
    final code = voucher ?? _promoField.text.trim();
    if (code.isEmpty) return;
    setState(() {
      _checkingPromo = true;
      _promoError = null;
    });
    try {
      final r = await ref.read(ordersRepositoryProvider).checkPromoCode(code);
      if (mounted) setState(() => _promo = r);
    } on CatalogFailure catch (e) {
      if (mounted) setState(() => _promoError = e.message);
    } finally {
      if (mounted) setState(() => _checkingPromo = false);
    }
  }

  List<Widget> _emailFields(TextStyle? muted) => [
    const SizedBox(height: MmSpace.s2),
    MmTextField(
      key: const ValueKey('checkout-email'),
      label: 'E-mail (facultatif)',
      hint: 'awa.zongo@gmail.com',
      controller: _email,
      keyboardType: TextInputType.emailAddress,
      onChanged: (_) => setState(() {}),
    ),
    Text('Pour recevoir le suivi et le reçu de paiement par e-mail.', style: muted),
    if (_email.text.trim().isNotEmpty)
      CheckboxListTile(
        key: const ValueKey('checkout-email-offers'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _emailOffers,
        onChanged: (v) => setState(() => _emailOffers = v ?? false),
        title: const Text('Recevoir aussi les offres et nouveautés par e-mail', style: TextStyle(fontSize: 14)),
      ),
  ];

  Future<void> _submit({
    required int expectedTotal,
    required bool withContact,
    required bool withAddress,
    required Map<String, Fulfillment> modes,
  }) async {
    setState(() {
      _placing = true;
      _error = null;
    });
    try {
      final email = _email.text.trim();
      if (ref.read(isGuestProvider) && email.isNotEmpty) {
        if (!CheckoutPage.validEmail(email)) throw const ProfileFailure('Adresse e-mail invalide.');
        await ref.read(notificationsRepositoryProvider).setContactEmail(email, promotions: _emailOffers);
      }
      final profiles = withContact || withAddress ? ref.read(profileRepositoryProvider) : null;
      if (profiles != null && withContact) {
        final name = CheckoutPage.splitName(_name.text);
        await profiles.updateProfile(
          lastName: name.last,
          firstName: name.first,
          whatsapp: toE164(dialCodes.first, _phone.text),
        );
        ref.invalidate(profileProvider);
      }
      if (profiles != null && withAddress) {
        final text = _spot.text.trim();
        final comma = text.indexOf(',');
        _addressId = await profiles.saveAddress(
          Address(
            label: 'Livraison',
            city: _city.text.trim(),
            district: comma < 0 ? text : text.substring(0, comma).trim(),
            landmark: comma < 0 ? null : text.substring(comma + 1).trim(),
            place: _spotPlace,
          ),
          makeDefault: true,
        );
        ref.invalidate(addressesProvider);
      }
    } on ProfileFailure catch (e) {
      setState(() {
        _error = e.message;
        _placing = false;
      });
      return;
    } on CatalogFailure catch (e) {
      setState(() {
        _error = e.message;
        _placing = false;
      });
      return;
    }
    await _place(expectedTotal: expectedTotal, modes: modes);
  }

  Future<void> _place({required int expectedTotal, required Map<String, Fulfillment> modes}) async {
    final payNow = {..._lastPayNow.where(modes.containsKey)};
    setState(() {
      _placing = true;
      _error = null;
    });
    try {
      final order = await ref
          .read(ordersRepositoryProvider)
          .place(
            idempotencyKey: _key,
            fulfillment: modes.values.contains(Fulfillment.delivery) ? Fulfillment.delivery : Fulfillment.pickup,
            modes: modes.values.toSet().length > 1 ? modes : null,
            payNow: payNow,
            addressId: _addressId,
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
            expectedTotalFcfa: expectedTotal,
            promoCode: _promo?.code,
            loyalty: _reward == null
                ? null
                : {'variant_id': _reward!.variantId, 'points': _reward!.points, 'tier': ?_reward!.tier},
          );
      ref
        ..invalidate(cartProvider)
        ..invalidate(myOrdersProvider)
        ..invalidate(myLoyaltyProvider);
      setState(() => _placed = order);
    } on CatalogFailure catch (e) {
      // Prix revu, ligne devenue indisponible… : le panier est rechargé pour afficher l'état réel.
      ref.invalidate(cartProvider);
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _placing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_placed case final placed?) return _Confirmation(order: placed);
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final cart = ref.watch(cartProvider);
    final settings = ref.watch(checkoutSettingsProvider);
    final addresses = ref.watch(addressesProvider);

    final c = cart.value;
    final groups = c?.groups ?? const <CartGroup>[];
    List<Fulfillment> modesOf(OrderShop shop) => [
      if (settings.value?.deliveryEnabled ?? false) Fulfillment.delivery,
      if (shop.isPlatform ? settings.value?.pickupEnabled ?? false : shop.pickup) Fulfillment.pickup,
    ];
    final modes = <String, Fulfillment>{};
    for (final g in groups) {
      final allowed = modesOf(g.shop);
      final chosen = _modes[g.shop.id];
      if (allowed.isNotEmpty) modes[g.shop.id] = allowed.contains(chosen) ? chosen! : allowed.first;
    }
    final deliveries = modes.values.where((m) => m == Fulfillment.delivery).length;
    final list = addresses.value ?? const <Address>[];
    final profileState = ref.watch(profileProvider);
    final withContact =
        profileState.hasValue && !profileState.isLoading && CheckoutPage.needsContact(profileState.value);
    final contactOk = !withContact || validateLocalNumber(_phone.text, dialCodes.first) == null;
    final withAddress = deliveries > 0 && !addresses.isLoading && list.isEmpty;
    final saved =
        list.where((a) => a.id == _addressId).firstOrNull ??
        list.where((a) => a.isDefault).firstOrNull ??
        list.firstOrNull;
    final address = withAddress
        ? (_city.text.trim().isEmpty ? null : Address(label: 'Livraison', city: _city.text.trim()))
        : saved;
    final fee = deliveries > 0 && address != null ? ref.watch(deliveryFeeProvider(address.city)) : null;
    final feeEach = fee?.hasError ?? true ? null : fee?.value;
    final lead = ref.watch(deliveryLeadProvider).value;
    // Paiement préféré (lot 5) : déjà choisi, modifiable à chaque commande.
    final preferred = ref.watch(shoppingPreferencesProvider).value?.payment;
    final prefersNow = preferred == 'orange_money' || preferred == 'moov_money';
    bool wantsNow(String shopId) => _payChoice[shopId] ?? prefersNow;
    _lastPayNow = {
      for (final g in groups)
        if (wantsNow(g.shop.id)) g.shop.id,
    };
    final canPayNow = (ref.watch(mobileMoneyMethodsProvider).value ?? const []).any((m) => m.enabled);
    final discount = c == null ? 0 : (_promo?.discountFcfa ?? 0).clamp(0, c.totalFcfa);
    // Une livraison par vendeur, offerte dès le montant réglé dans la console (après réduction par code).
    final shares = shareDiscount(
      [for (final g in groups) g.totalFcfa],
      discount,
      only: _promo?.shopId == null ? null : groups.indexWhere((g) => g.shop.id == _promo!.shopId),
    );
    bool offered(CartGroup g) =>
        modes[g.shop.id] == Fulfillment.delivery &&
        address != null &&
        c!.rules.missingFree(address.city, g.totalFcfa - shares[groups.indexOf(g)]) == 0;
    final paidDeliveries = groups.where((g) => modes[g.shop.id] == Fulfillment.delivery && !offered(g)).length;
    final feeValue = deliveries == 0 ? 0 : (feeEach == null ? null : feeEach * paidDeliveries);
    final tooSmall = c?.tooSmall ?? const <CartGroup>[];
    final loyalty = ref.watch(myLoyaltyProvider).value;
    // La récompense suit le panier : un article retiré l'annule.
    final reward = c != null && _reward != null && rewardLines(c).any((l) => l.variantId == _reward!.variantId)
        ? _reward
        : null;
    final pointsOff = c == null || reward == null ? 0 : reward.discountFcfa.clamp(0, c.totalFcfa - discount);
    final total = c == null || feeValue == null ? null : c.totalFcfa + feeValue - discount - pointsOff;
    // Paiement boutique par boutique (maquette P-Valider, 29/12/2026) : sans paiement à la livraison, maintenant.
    bool now(CartGroup g) => !g.shop.cod || (wantsNow(g.shop.id) && canPayNow);
    // La livraison se paie en espèces au livreur : jamais à l'avance (B87).
    int partTotal(CartGroup g) {
      final points = c == null || c.totalFcfa == 0 ? 0 : (pointsOff * g.totalFcfa / c.totalFcfa).round();
      return g.totalFcfa - shares[groups.indexOf(g)] - points;
    }

    final nowGroups = [
      for (final g in groups)
        if (now(g)) g,
    ];
    final payNowFcfa = nowGroups.fold<int>(0, (n, g) => n + partTotal(g));
    final blocked = nowGroups.isNotEmpty && !canPayNow;
    final willEarn = c == null || loyalty == null || !loyalty.enabled
        ? 0
        : loyalty.config.pointsFor(c.totalFcfa - discount - pointsOff, loyalty.completedOrders + 1).total;
    final ready =
        c != null &&
        c.items.isNotEmpty &&
        c.complete &&
        tooSmall.isEmpty &&
        modes.length == groups.length &&
        total != null &&
        (deliveries == 0 || address != null) &&
        (!withAddress || _spot.text.trim().isNotEmpty) &&
        contactOk &&
        !blocked &&
        !_placing;

    void openShop() {
      ref.read(homeTabRequestProvider.notifier).open(homeShopTab);
      context.go(Routes.home);
    }

    void confirm() {
      _reward = reward;
      _addressId = deliveries > 0 && !withAddress ? address?.id : null;
      _submit(expectedTotal: total!, withContact: withContact, withAddress: withAddress, modes: modes);
    }

    // Maquette V2-C-Valider : adresse, une carte par vendeur avec sa remise, paiement, totaux.
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Valider la commande')),
      bottomNavigationBar: MmActionBar(
        children: [
          PillButton(
            label: payNowFcfa > 0 && total != null ? 'Commander et payer ${mmF(payNowFcfa)}' : 'Confirmer la commande',
            loading: _placing,
            onPressed: ready ? confirm : null,
          ),
        ],
      ),
      body: switch ((cart, settings)) {
        (AsyncError(:final error), _) || (_, AsyncError(:final error)) => Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.error,
            message: error is CatalogFailure ? error.message : 'Chargement impossible.',
          ),
        ),
        (AsyncData(), AsyncData()) => ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            if (_error != null) ...[
              MmBanner(kind: MmBannerKind.error, message: _error!),
              const SizedBox(height: MmSpace.s3),
            ],
            // Maquettes VC (17/12/2026) : articles modifiables en tête ; commande vide = confirmation impossible.
            if (c!.items.isEmpty)
              MmEmptyState(
                key: const ValueKey('checkout-empty'),
                icon: Icons.shopping_bag_outlined,
                title: 'Votre commande est vide',
                message: 'Ajoutez des articles pour pouvoir commander.',
                actionLabel: 'Continuer mes achats',
                onAction: openShop,
              )
            else if (!c.complete) ...[
              const MmBanner(
                kind: MmBannerKind.warning,
                message: 'Certaines lignes du panier ne peuvent pas être chiffrées : corrigez-les avant de commander.',
              ),
              const SizedBox(height: MmSpace.s3),
            ] else if (tooSmall.isNotEmpty) ...[
              MmBanner(
                key: const ValueKey('checkout-too-small'),
                kind: MmBannerKind.warning,
                message:
                    'Commande minimum : ${mmF(c.rules.minShop)} par boutique. Complétez ou retirez '
                    '${[for (final g in tooSmall) g.shop.name].join(', ')}.',
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            if (ref.watch(isGuestProvider)) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFE7F8F1), borderRadius: BorderRadius.circular(12)),
                child: const Row(
                  children: [
                    Icon(Icons.check_circle, color: MmColors.successInk),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: 'Pas besoin de compte\n',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            TextSpan(
                              text: 'Vos coordonnées servent seulement à livrer et suivre la commande.',
                              style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            if (withContact) ...[
              MmTile(
                title: 'Vos coordonnées',
                icon: Icons.person_outline,
                children: [
                  MmTextField(
                    key: const ValueKey('checkout-name'),
                    label: 'Nom et prénom (facultatif)',
                    hint: 'Zongo Awa',
                    controller: _name,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: MmSpace.s2),
                  MmTextField(
                    key: const ValueKey('checkout-phone'),
                    label: 'Numéro WhatsApp (+226)',
                    hint: '70 12 34 56',
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    onChanged: (_) => setState(() {}),
                  ),
                  Text('Pour la livraison et pour retrouver votre commande', style: muted),
                  if (ref.watch(isGuestProvider)) ..._emailFields(muted),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
            ] else if (ref.watch(isGuestProvider)) ...[
              MmTile(title: 'Suivi par e-mail', icon: Icons.mail_outline, children: _emailFields(muted)),
              const SizedBox(height: MmSpace.s3),
            ],
            if (deliveries > 0) ...[
              MmTile(
                title: 'Adresse de livraison',
                icon: Icons.place_outlined,
                children: [
                  if (addresses.isLoading) const LinearProgressIndicator(color: MmColors.primary),
                  if (withAddress) ...[
                    MmTextField(
                      key: const ValueKey('checkout-city'),
                      label: 'Ville',
                      hint: 'Ouagadougou',
                      controller: _city,
                      onChanged: (_) => setState(() {}),
                    ),
                    MmTextField(
                      key: const ValueKey('checkout-place'),
                      label: 'Quartier et repère',
                      hint: 'Gounghin, près de la pharmacie du marché',
                      controller: _spot,
                      onChanged: (_) => setState(() {}),
                    ),
                    PlaceFields(value: _spotPlace, city: _city.text, onChanged: (p) => setState(() => _spotPlace = p)),
                  ] else if (saved != null && !_pickAddress)
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${saved.label}, ${saved.city}',
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              if ([saved.district, saved.landmark].whereType<String>().isNotEmpty)
                                Text([saved.district, saved.landmark].whereType<String>().join(', '), style: muted),
                              if ((saved.phone ?? profileState.value?.whatsapp) case final phone?)
                                Text(marketPhone(phone), style: muted),
                            ],
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('address-change'),
                          onPressed: () => setState(() => _pickAddress = true),
                          child: const Text('Changer', style: TextStyle(decoration: TextDecoration.underline)),
                        ),
                      ],
                    )
                  else ...[
                    RadioGroup<String>(
                      groupValue: address?.id,
                      onChanged: (v) => setState(() {
                        // Toucher l'adresse déjà choisie la garde.
                        if (v != null) _addressId = v;
                        _pickAddress = false;
                      }),
                      child: Column(
                        children: [
                          for (final a in list)
                            RadioListTile<String>(
                              key: ValueKey('address-${a.id}'),
                              contentPadding: EdgeInsets.zero,
                              value: a.id!,
                              toggleable: true,
                              activeColor: MmColors.primary,
                              title: Text('${a.label}, ${a.city}'),
                              subtitle: Text([a.district, a.landmark].whereType<String>().join(', ')),
                            ),
                        ],
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: const Icon(Icons.add),
                        label: const Text('Nouvelle adresse'),
                        onPressed: () async {
                          await context.push(AddressFormPage.route);
                          ref.invalidate(addressesProvider);
                        },
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            for (final g in groups) ...[
              _SellerCard(
                group: g,
                modes: modesOf(g.shop),
                mode: modes[g.shop.id],
                pickupPlace: g.shop.isPlatform
                    ? settings.value?.pickupPlace ?? 'Lieu de retrait communiqué par la boutique.'
                    : ['Chez ${g.shop.name}', g.shop.district, g.shop.city].whereType<String>().join(', '),
                delivery: address == null || lead == null
                    ? 'Livraison'
                    : 'Livré ${friendlyDay(estimatedArrival(address.city, lead.byCity, lead.fallback, shopCity: g.shop.city))}',
                fee: feeEach,
                offered: offered(g),
                onMode: (m) => setState(() => _modes[g.shop.id] = m),
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            // Une erreur reste affichée pendant les nouvelles tentatives automatiques.
            if (fee?.error case final error?) ...[
              MmBanner(
                kind: MmBannerKind.warning,
                message: error is CatalogFailure ? error.message : 'Frais de livraison indisponibles.',
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            if (c.items.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('checkout-add-more'),
                  onPressed: openShop,
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter d’autres articles'),
                ),
              ),
            const SizedBox(height: MmSpace.s2),
            MmTile(
              key: const ValueKey('checkout-payment'),
              title: 'Paiement',
              icon: Icons.account_balance_wallet_outlined,
              children: [
                for (final g in groups)
                  _PartPayment(
                    key: ValueKey('pay-${g.shop.id}'),
                    shopId: g.shop.id,
                    shop: g.shop.name,
                    amountFcfa: total == null ? null : partTotal(g),
                    cod: g.shop.cod,
                    now: now(g),
                    canPayNow: canPayNow,
                    onNow: (v) => setState(() => _payChoice[g.shop.id] = v),
                  ),
                if (blocked)
                  const MmBanner(
                    kind: MmBannerKind.warning,
                    message: 'Le paiement mobile est indisponible pour le moment : retirez les articles des boutiques qui le demandent.',
                  )
                else if (canPayNow)
                  const Padding(
                    padding: EdgeInsets.only(top: MmSpace.s2),
                    child: Row(
                      spacing: 8,
                      children: [
                        MobileMoneyLogo(code: 'orange_money', size: 28),
                        MobileMoneyLogo(code: 'moov_money', size: 28),
                        Expanded(
                          child: Text(
                            'Maintenant : à BurkiBuy. Une boutique reçoit sa commande une fois votre paiement vérifié.',
                            style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            if (loyalty != null && loyalty.enabled && loyalty.balance > 0) ...[
              const SizedBox(height: MmSpace.s3),
              LoyaltyCheckoutTile(
                summary: loyalty,
                cart: c,
                reward: reward,
                promoActive: _promo != null,
                onChanged: (r) => setState(() => _reward = r),
              ),
            ],
            const SizedBox(height: MmSpace.s3),
            MmTile(
              title: 'Note pour la boutique',
              icon: Icons.edit_note,
              children: [
                MmTextField(label: 'Note (facultatif)', hint: 'Ex. livrer après 17 h', controller: _note, maxLines: 2),
              ],
            ),
            const SizedBox(height: MmSpace.s3),
            MmTile(
              title: 'Récapitulatif',
              icon: Icons.receipt_long_outlined,
              highlighted: true,
              children: [
                if (c.isSample) ...[
                  const MmBanner(kind: MmBannerKind.warning, message: sampleTariffMessage),
                  const SizedBox(height: MmSpace.s3),
                ],
                AmountLine(
                  'Articles (${c.items.fold<int>(0, (n, i) => n + i.quantity)})',
                  c.complete ? c.totalFcfa : null,
                ),
                if (deliveries > 0)
                  AmountLine(
                    '${deliveries > 1 ? 'Livraisons ($deliveries)' : 'Livraison'}'
                    '${paidDeliveries == 0 ? (deliveries > 1 ? ', offertes' : ', offerte') : ''}',
                    feeValue,
                  ),
                if (_promo case final promo?)
                  Row(
                    children: [
                      Expanded(
                        child: AmountLine(
                          'Remise, code ${promo.code}${promo.shop == null ? '' : ', chez ${promo.shop}'}',
                          -discount,
                          key: const ValueKey('promo-discount'),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Retirer le code',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => setState(() => _promo = null),
                      ),
                    ],
                  )
                else if (reward != null && !(loyalty?.config.withPromo ?? false))
                  Padding(
                    key: const ValueKey('promo-blocked'),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        const Icon(Icons.sell_outlined, size: 18, color: MmColors.inkMuted),
                        const SizedBox(width: 8),
                        Expanded(child: Text('Code promo indisponible : non cumulable avec les points.', style: muted)),
                      ],
                    ),
                  )
                else ...[
                  const SizedBox(height: MmSpace.s2),
                  for (final v in ref.watch(myOffersProvider).value?.vouchers ?? const <Voucher>[])
                    Padding(
                      padding: const EdgeInsets.only(bottom: MmSpace.s2),
                      child: VoucherCard(v, busy: _checkingPromo, onUse: () => _applyPromo(v.code)),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('promo-code'),
                          controller: _promoField,
                          textCapitalization: TextCapitalization.characters,
                          decoration: InputDecoration(labelText: 'Code promo (facultatif)', errorText: _promoError),
                          onSubmitted: (_) => _applyPromo(),
                        ),
                      ),
                      const SizedBox(width: MmSpace.s2),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: TextButton(
                          key: const ValueKey('promo-apply'),
                          onPressed: _checkingPromo ? null : _applyPromo,
                          child: const Text('Appliquer'),
                        ),
                      ),
                    ],
                  ),
                ],
                if (reward != null)
                  AmountLine(
                    'Points (${reward.points})',
                    -pointsOff,
                    key: const ValueKey('loyalty-discount'),
                    color: MmColors.discount,
                  ),
                const Divider(height: MmSpace.s4),
                AmountLine('Total', total, strong: true, valueKey: const ValueKey('checkout-total')),
                if (payNowFcfa > 0 && total != null) ...[
                  AmountLine('À payer maintenant', payNowFcfa, valueKey: const ValueKey('checkout-pay-now')),
                  if (total - (feeValue ?? 0) - payNowFcfa > 0)
                    AmountLine('Articles, à payer à la réception', total - (feeValue ?? 0) - payNowFcfa),
                ],
                if ((feeValue ?? 0) > 0)
                  AmountLine(
                    'Livraison, en espèces au livreur',
                    feeValue,
                    valueKey: const ValueKey('checkout-courier'),
                  ),
                if (willEarn > 0) ...[
                  const SizedBox(height: MmSpace.s2),
                  Container(
                    key: const ValueKey('loyalty-earn'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0xFFEDE9FE), borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      children: [
                        const Icon(Icons.star_border, size: 18, color: Color(0xFF5B21B6)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                const TextSpan(text: 'Cette commande vous rapportera '),
                                TextSpan(
                                  text: '$willEarn points',
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                TextSpan(text: deliveries == 0 ? ' une fois retirée.' : ' une fois livrée.'),
                              ],
                            ),
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: MmSpace.s2),
                Text('En commandant, vous acceptez les conditions de vente de BurkiBuy.', style: muted),
              ],
            ),
          ],
        ),
        _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      },
    );
  }
}

class _Confirmation extends StatelessWidget {
  const _Confirmation({required this.order});

  final PlacedOrder order;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final pay = order.payNow;
    final payFcfa = pay.fold<int>(0, (n, p) => n + p.totalFcfa);
    return Scaffold(
      appBar: AppBar(title: const Text('Commande envoyée'), automaticallyImplyLeading: false),
      bottomNavigationBar: MmActionBar(
        children: [
          if (order.parts > 1) ...[
            MmButton(
              key: const ValueKey('see-order'),
              label: 'Suivre ma commande',
              onPressed: () => context.pushReplacement(OrderGroupPage.routeFor(order.id)),
            ),
            const SizedBox(height: MmSpace.s2),
          ],
          MmButton(
            label: 'Terminer',
            variant: order.parts > 1 ? MmButtonVariant.secondary : MmButtonVariant.primary,
            onPressed: () => context.pop(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          MmTile(
            highlighted: true,
            children: [
              const Center(child: MmSuccessBurst(size: 56)),
              const SizedBox(height: MmSpace.s3),
              Text('Commande ${order.number} reçue', style: text.titleLarge, textAlign: TextAlign.center),
              const SizedBox(height: MmSpace.s2),
              Text('Total : ${mmF(order.totalFcfa)}', textAlign: TextAlign.center, style: text.titleMedium),
              const SizedBox(height: MmSpace.s3),
              Text(
                pay.isNotEmpty
                    ? (pay.length == 1
                          ? '${pay.first.shop} reçoit sa commande une fois votre paiement vérifié par BurkiBuy.'
                          : 'Chaque boutique reçoit sa commande une fois votre paiement vérifié par BurkiBuy.')
                    : order.parts > 1
                    ? 'Les ${order.parts} vendeurs confirment chacun leur part. Vous suivez tout dans l’onglet Commandes.'
                    : 'La boutique va confirmer votre commande. Vous la suivez dans l’onglet Commandes.',
                textAlign: TextAlign.center,
              ),
              if (pay.isEmpty) ...[
                const SizedBox(height: MmSpace.s2),
                Text(
                  order.parts > 1 ? 'Vous payez à chaque réception.' : 'Vous payez à la réception.',
                  textAlign: TextAlign.center,
                ),
                if (order.deliveryFcfa > 0)
                  Text(
                    'La livraison (${mmF(order.deliveryFcfa)}) se paie en espèces au livreur.',
                    textAlign: TextAlign.center,
                  ),
              ],
            ],
          ),
          const SizedBox(height: MmSpace.s3),
          if (pay.isNotEmpty) ...[
            // Une partie : sa capture lui est rattachée ; plusieurs : une capture commune, l'équipe choisit.
            MobileMoneyPayment(
              orderId: pay.first.id,
              amountFcfa: payFcfa,
              courierFcfa: order.deliveryFcfa,
              orderNumber: pay.length == 1 ? pay.first.number : order.number,
              wholeOrder: pay.length > 1,
              partIds: pay.length > 1 ? [for (final p in pay) p.id] : null,
              title: pay.length == 1 ? 'Payer ${pay.first.shop}' : 'Payer ${mmF(payFcfa)}',
              subtitle: pay.length == 1
                  ? '${mmF(payFcfa)} à payer, ${pay.first.number}.'
                  : '${[for (final p in pay) p.shop].join(', ')} : ${mmF(payFcfa)} en une fois.',
            ),
            const SizedBox(height: MmSpace.s3),
            PaymentProofsList(orderId: pay.first.id),
            const SizedBox(height: MmSpace.s3),
          ],
          const GuestAccountOffer(),
        ],
      ),
    );
  }
}

/// Paiement d'une boutique à la validation : à la livraison ou maintenant, ou maintenant seulement.
class _PartPayment extends StatelessWidget {
  const _PartPayment({
    super.key,
    required this.shopId,
    required this.shop,
    required this.amountFcfa,
    required this.cod,
    required this.now,
    required this.canPayNow,
    required this.onNow,
  });

  final String shopId;
  final String shop;
  final int? amountFcfa;
  final bool cod;
  final bool now;
  final bool canPayNow;
  final ValueChanged<bool> onNow;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(shop, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            if (amountFcfa case final a?) Text(mmF(a), style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        if (!cod)
          const MmBanner(
            kind: MmBannerKind.warning,
            message: 'À payer maintenant : cette boutique ne prend pas le paiement à la livraison.',
          )
        else if (canPayNow)
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: _PayChoice(
                  key: ValueKey('pay-later-$shopId'),
                  title: 'À la livraison',
                  selected: !now,
                  onTap: () => onNow(false),
                ),
              ),
              Expanded(
                child: _PayChoice(
                  key: ValueKey('pay-now-$shopId'),
                  title: 'Maintenant',
                  selected: now,
                  onTap: () => onNow(true),
                ),
              ),
            ],
          )
        else
          const Text(
            'Articles à la réception, en espèces ou par mobile money.',
            style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
          ),
      ],
    ),
  );
}

/// Articles d'un vendeur, livraison ou retrait, et frais de sa livraison.
class _SellerCard extends StatelessWidget {
  const _SellerCard({
    required this.group,
    required this.modes,
    required this.mode,
    required this.pickupPlace,
    required this.delivery,
    required this.fee,
    required this.offered,
    required this.onMode,
  });

  final CartGroup group;
  final List<Fulfillment> modes;
  final Fulfillment? mode;
  final String pickupPlace;
  final String delivery;
  final int? fee;

  /// Livraison offerte dans cette boutique.
  final bool offered;
  final ValueChanged<Fulfillment> onMode;

  @override
  Widget build(BuildContext context) => MmTile(
    key: ValueKey('seller-${group.shop.id}'),
    children: [
      ShopHeader(
        name: group.shop.name,
        shopId: group.shop.id,
        logoPath: group.shop.logoPath,
        subtitle: '${group.quantity} article${group.quantity > 1 ? 's' : ''}',
      ),
      if (modes.isEmpty)
        const MmBanner(
          kind: MmBannerKind.warning,
          message: 'Ce vendeur ne livre pas pour le moment et ne propose pas le retrait.',
        )
      else if (modes.length > 1)
        Row(
          spacing: 10,
          children: [
            for (final m in modes)
              Expanded(
                child: _ModeCard(
                  key: ValueKey('mode-${group.shop.id}-${m.code}'),
                  mode: m,
                  selected: m == mode,
                  onTap: () => onMode(m),
                ),
              ),
          ],
        ),
      CheckoutItems(items: group.items),
      if (mode == Fulfillment.delivery)
        AmountLine(offered ? '$delivery, livraison offerte' : delivery, offered ? 0 : fee)
      else if (mode == Fulfillment.pickup)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.place_outlined, size: 18, color: MmColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(pickupPlace, style: const TextStyle(color: MmColors.inkMuted)),
            ),
            const Text('Gratuit', style: TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
    ],
  );
}

/// « Livraison » ou « Retrait ».
class _ModeCard extends StatelessWidget {
  const _ModeCard({super.key, required this.mode, required this.selected, required this.onTap});

  final Fulfillment mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Choice(
    selected: selected,
    onTap: onTap,
    child: Row(
      children: [
        Icon(
          mode == Fulfillment.delivery ? Icons.local_shipping_outlined : Icons.place_outlined,
          size: 20,
          color: MmColors.primary,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              mode == Fulfillment.delivery ? 'Livraison' : 'Retrait',
              maxLines: 1,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ],
    ),
  );
}

class _PayChoice extends StatelessWidget {
  const _PayChoice({super.key, required this.title, required this.selected, required this.onTap});

  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Choice(
    selected: selected,
    onTap: onTap,
    child: Row(
      children: [
        Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: MmColors.primary, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Text(title, style: const TextStyle(fontWeight: FontWeight.w600))],
          ),
        ),
      ],
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({required this.selected, required this.onTap, required this.child});

  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: selected ? MmColors.iconTint : MmColors.tile,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MmRadius.md),
        side: BorderSide(color: selected ? MmColors.primary : MmColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12), child: child),
      ),
    ),
  );
}
