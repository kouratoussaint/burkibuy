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
import '../../personalization/data/imports_repository.dart' show newAssetId;
import '../../loyalty/data/loyalty_repository.dart';
import '../../loyalty/presentation/loyalty_checkout.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../../pricing/presentation/quote_widgets.dart' show sampleTariffMessage;
import '../../profile/data/profile_repository.dart';
import '../../profile/presentation/address_form_page.dart';
import '../../profile/presentation/profile_providers.dart';
import '../data/orders_repository.dart';
import 'checkout_items.dart';
import '../../../core/router/app_router.dart' show Routes;
import '../../../design_system/components/mm_v2.dart' show MmEmptyState;
import '../../home/presentation/home_shell_page.dart' show homeTabRequestProvider, homeShopTab;
import '../../payments/mobile_money_widgets.dart';
import '../../auth/presentation/guest_widgets.dart' show GuestAccountOffer;
import '../../profile/domain/phone.dart';
import '../../notifications/presentation/notifications_page.dart' show notificationsRepositoryProvider;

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
  // D96 (maquette EC-M-Invite) : sans compte, e-mail facultatif pour le suivi, et accord pour les offres.
  final _email = TextEditingController();
  bool _emailOffers = false;
  // Lot C3 : code promo vérifié par le serveur, appliqué à la validation.
  final _promoField = TextEditingController();
  ({String code, int discountFcfa})? _promo;
  String? _promoError;
  // Lot FI : récompense de fidélité choisie (un article, des points ou un palier).
  LoyaltyReward? _reward;
  bool _checkingPromo = false;
  Fulfillment? _mode;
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

  Future<void> _applyPromo() async {
    final code = _promoField.text.trim();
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

  Future<void> _submit({required int expectedTotal, required bool withContact, required bool withAddress}) async {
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
    await _place(expectedTotal: expectedTotal);
  }

  Future<void> _place({required int expectedTotal}) async {
    setState(() {
      _placing = true;
      _error = null;
    });
    try {
      final order = await ref
          .read(ordersRepositoryProvider)
          .place(
            idempotencyKey: _key,
            fulfillment: _mode!,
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

    final modes = settings.value?.modes ?? const <Fulfillment>[];
    final mode = _mode ?? (modes.isEmpty ? null : modes.first);
    final list = addresses.value ?? const <Address>[];
    final profileState = ref.watch(profileProvider);
    final withContact =
        profileState.hasValue && !profileState.isLoading && CheckoutPage.needsContact(profileState.value);
    final contactOk = !withContact || validateLocalNumber(_phone.text, dialCodes.first) == null;
    final withAddress = mode == Fulfillment.delivery && !addresses.isLoading && list.isEmpty;
    final saved =
        list.where((a) => a.id == _addressId).firstOrNull ??
        list.where((a) => a.isDefault).firstOrNull ??
        list.firstOrNull;
    final address = withAddress
        ? (_city.text.trim().isEmpty ? null : Address(label: 'Livraison', city: _city.text.trim()))
        : saved;
    final fee = mode == Fulfillment.delivery && address != null ? ref.watch(deliveryFeeProvider(address.city)) : null;
    final c = cart.value;
    final feeValue = mode == Fulfillment.pickup ? 0 : (fee?.hasError ?? true ? null : fee?.value);
    final discount = c == null ? 0 : (_promo?.discountFcfa ?? 0).clamp(0, c.totalFcfa);
    final loyalty = ref.watch(myLoyaltyProvider).value;
    // La récompense suit le panier : un article retiré l'annule.
    final reward = c != null && _reward != null && rewardLines(c).any((l) => l.variantId == _reward!.variantId)
        ? _reward
        : null;
    final pointsOff = c == null || reward == null ? 0 : reward.discountFcfa.clamp(0, c.totalFcfa - discount);
    final total = c == null || feeValue == null ? null : c.totalFcfa + feeValue - discount - pointsOff;
    final willEarn = c == null || loyalty == null || !loyalty.enabled
        ? 0
        : loyalty.config.pointsFor(c.totalFcfa - discount - pointsOff, loyalty.completedOrders + 1).total;
    final ready =
        c != null &&
        c.items.isNotEmpty &&
        c.complete &&
        mode != null &&
        total != null &&
        (mode == Fulfillment.pickup || address != null) &&
        (!withAddress || _spot.text.trim().isNotEmpty) &&
        contactOk &&
        !_placing;

    void openShop() {
      ref.read(homeTabRequestProvider.notifier).open(homeShopTab);
      context.go(Routes.home);
    }

    void confirm() {
      _reward = reward;
      _mode = mode;
      _addressId = mode == Fulfillment.delivery && !withAddress ? address?.id : null;
      _submit(expectedTotal: total!, withContact: withContact, withAddress: withAddress);
    }

    // Design A (D21) : sections blanches sur fond gris, mode de remise en deux cartes, total à payer à la
    // réception et « Confirmer la commande » fixés en bas.
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Valider la commande')),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        decoration: const BoxDecoration(
          color: MmColors.tile,
          border: Border(top: BorderSide(color: MmColors.border)),
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('À payer à la réception', style: muted),
                    Text(
                      total == null ? '…' : fcfa(total),
                      key: const ValueKey('checkout-total'),
                      style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 200,
                child: PillButton(label: 'Confirmer la commande', loading: _placing, onPressed: ready ? confirm : null),
              ),
            ],
          ),
        ),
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
                actionLabel: 'Retour à la boutique',
                onAction: openShop,
              )
            else ...[
              CheckoutItems(cart: c, onAddMore: openShop),
              const SizedBox(height: MmSpace.s3),
            ],
            if (c.items.isNotEmpty && !c.complete)
              const MmBanner(
                kind: MmBannerKind.warning,
                message: 'Certaines lignes du panier ne peuvent pas être chiffrées : corrigez-les avant de commander.',
              ),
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
            MmTile(
              title: 'Mode de remise',
              icon: Icons.local_shipping_outlined,
              children: [
                if (modes.isEmpty) const Text('Aucun mode de remise n’est proposé pour le moment.'),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final m in modes) ...[
                        if (m != modes.first) const SizedBox(width: 10),
                        Expanded(
                          child: _ModeCard(
                            mode: m,
                            selected: m == mode,
                            subtitle: m == Fulfillment.pickup
                                ? (settings.value?.pickupPlace ?? 'Lieu de retrait communiqué par la boutique.')
                                : 'Frais selon la ville',
                            onTap: () => setState(() => _mode = m),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (mode == Fulfillment.delivery) ...[
              const SizedBox(height: MmSpace.s3),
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
                    const SizedBox(height: MmSpace.s2),
                    MmTextField(
                      key: const ValueKey('checkout-place'),
                      label: 'Quartier et repère',
                      hint: 'Gounghin, près de la pharmacie du marché',
                      controller: _spot,
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                  RadioGroup<String>(
                    groupValue: address?.id,
                    onChanged: (v) => setState(() => _addressId = v),
                    child: Column(
                      children: [
                        for (final a in list)
                          RadioListTile<String>(
                            key: ValueKey('address-${a.id}'),
                            contentPadding: EdgeInsets.zero,
                            value: a.id!,
                            activeColor: MmColors.primary,
                            title: Text('${a.label} · ${a.city}'),
                            subtitle: Text([a.district, a.landmark].whereType<String>().join(' · ')),
                          ),
                      ],
                    ),
                  ),
                  if (!withAddress)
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
              ),
            ],
            const SizedBox(height: MmSpace.s3),
            const MmTile(
              title: 'Paiement',
              icon: Icons.payments_outlined,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('Paiement à la réception', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    Icon(Icons.check_circle, color: MmColors.success),
                  ],
                ),
                Text('Vous payez à la livraison ou au retrait.'),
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
                _row(
                  text,
                  'Articles (${c.items.fold<int>(0, (n, i) => n + i.quantity)})',
                  c.complete ? c.totalFcfa : null,
                ),
                if (mode == Fulfillment.delivery)
                  // Une erreur reste affichée pendant les nouvelles tentatives automatiques.
                  if (fee?.error case final error?)
                    MmBanner(
                      kind: MmBannerKind.warning,
                      message: error is CatalogFailure ? error.message : 'Frais de livraison indisponibles.',
                    )
                  else if (fee?.value case final value?)
                    _row(text, 'Livraison · ${address!.city}', value)
                  else
                    _row(text, 'Livraison', null)
                else if (mode == Fulfillment.pickup)
                  _row(text, 'Retrait à la boutique', 0),
                if (_promo case final promo?)
                  Row(
                    children: [
                      Expanded(
                        child: _row(
                          text,
                          'Remise · code ${promo.code}',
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
                  _row(
                    text,
                    'Points (${reward.points})',
                    -pointsOff,
                    key: const ValueKey('loyalty-discount'),
                    style: text.bodyMedium?.copyWith(color: MmColors.error),
                  ),
                const Divider(height: MmSpace.s4),
                _row(text, 'Total', total, style: text.titleMedium),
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
                                TextSpan(text: mode == Fulfillment.pickup ? ' une fois retirée.' : ' une fois livrée.'),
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
                Text(
                  'Le prix est recalculé par MON MOOD. à la validation. La boutique confirme votre commande '
                  'avant de la préparer. Paiement à la réception.',
                  style: muted,
                ),
                if (ref.watch(isGuestProvider))
                  Text('En commandant, vous acceptez les conditions de vente de MON MOOD.', style: muted),
              ],
            ),
          ],
        ),
        _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      },
    );
  }

  static Widget _row(TextTheme text, String label, int? amount, {TextStyle? style, Key? key}) => Padding(
    key: key,
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(child: Text(label, style: style ?? text.bodyMedium)),
        Text(amount == null ? '…' : fcfa(amount), style: style ?? text.bodyMedium),
      ],
    ),
  );
}

class _Confirmation extends StatelessWidget {
  const _Confirmation({required this.order});

  final PlacedOrder order;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Commande envoyée'), automaticallyImplyLeading: false),
      bottomNavigationBar: MmActionBar(
        children: [MmButton(label: 'Terminer', onPressed: () => context.pop())],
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
              Text('Total : ${fcfa(order.totalFcfa)}', textAlign: TextAlign.center, style: text.titleMedium),
              const SizedBox(height: MmSpace.s3),
              const Text(
                'La boutique va confirmer votre commande. Vous la suivez dans l’onglet Commandes.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
          const SizedBox(height: MmSpace.s3),
          const GuestAccountOffer(),
          const SizedBox(height: MmSpace.s3),
          MobileMoneyPayment(orderId: order.id, amountFcfa: order.totalFcfa, orderNumber: order.number),
          const SizedBox(height: MmSpace.s3),
          PaymentProofsList(orderId: order.id),
        ],
      ),
    );
  }
}

/// Carte de choix du mode de remise (design A).
class _ModeCard extends StatelessWidget {
  const _ModeCard({required this.mode, required this.selected, required this.subtitle, required this.onTap});

  final Fulfillment mode;
  final bool selected;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: ValueKey('mode-${mode.code}'),
        borderRadius: BorderRadius.circular(MmRadius.lg),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? MmColors.iconTint.withValues(alpha: 0.5) : MmColors.tile,
            borderRadius: BorderRadius.circular(MmRadius.lg),
            border: Border.all(color: selected ? MmColors.primary : MmColors.border, width: selected ? 2 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(mode == Fulfillment.delivery ? Icons.local_shipping_outlined : Icons.storefront_outlined),
              const SizedBox(height: 4),
              Text(mode.label, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
              Text(subtitle, style: text.bodySmall?.copyWith(color: MmColors.inkMuted)),
            ],
          ),
        ),
      ),
    );
  }
}
