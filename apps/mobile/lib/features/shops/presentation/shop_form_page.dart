import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_setting_row.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../catalog/presentation/shop/shop_providers.dart' show shopCatalogProvider;
import '../../legal/legal_document.dart';
import '../../legal/legal_page.dart';
import '../../profile/domain/phone.dart';
import '../../profile/presentation/profile_providers.dart';
import '../../profile/presentation/widgets/profile_fields.dart';
import '../shops.dart';
import 'banner_crop_page.dart';
import 'my_shop_page.dart';
import 'public_shop_page.dart' show ShopBanner;
import 'shop_widgets.dart';

/// « Ouvrir ma boutique » (maquette V1-M-CreerBoutique).
class ShopFormPage extends ConsumerWidget {
  const ShopFormPage({super.key});

  static const route = '/ma-boutique/ouvrir';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Le numéro et la ville du compte sont proposés : on attend qu'ils soient lus.
    final profile = ref.watch(profileProvider);
    if (profile.isLoading && !profile.hasValue) {
      return Scaffold(
        appBar: AppBar(title: const Text('Ouvrir ma boutique')),
        body: const MmListSkeleton(rows: 4, thumbnail: false),
      );
    }
    return _ShopForm(whatsapp: profile.value?.whatsapp);
  }
}

/// « Réglages de la boutique » : les mêmes champs, avec le délai de retour et la fermeture.
class ShopSettingsPage extends ConsumerWidget {
  const ShopSettingsPage({super.key});

  static const route = '/ma-boutique/reglages';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(myShopProvider);
    return switch (shop) {
      AsyncValue(value: final s?) => _ShopForm(key: ValueKey(s.id), shop: s, whatsapp: s.whatsapp),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(title: const Text('Réglages de la boutique')),
        body: MmErrorState(
          message: error is CatalogFailure ? error.message : 'Chargement impossible.',
          onRetry: () => ref.invalidate(myShopProvider),
        ),
      ),
      _ => Scaffold(
        appBar: AppBar(title: const Text('Réglages de la boutique')),
        body: const MmListSkeleton(rows: 4, thumbnail: false),
      ),
    };
  }
}

class _ShopForm extends ConsumerStatefulWidget {
  const _ShopForm({super.key, this.shop, this.whatsapp});

  /// null : ouverture.
  final MyShop? shop;
  final String? whatsapp;

  @override
  ConsumerState<_ShopForm> createState() => _ShopFormState();
}

class _ShopFormState extends ConsumerState<_ShopForm> {
  final _form = GlobalKey<FormState>();
  final _scroll = ScrollController();
  late final MyShop? _shop = widget.shop;
  late final _name = TextEditingController(text: _shop?.name);
  late final _description = TextEditingController(text: _shop?.description);
  late final _city = TextEditingController(text: _shop?.city);
  late final _district = TextEditingController(text: _shop?.district);
  late DialCode _dial;
  late final TextEditingController _phone;
  late final _returnDays = TextEditingController(text: _shop?.returnDays?.toString());
  late SellerType _type = _shop?.type ?? SellerType.individual;
  late bool _pickup = _shop?.pickup ?? false;
  late final _terms = TapGestureRecognizer()..onTap = () => context.push(LegalPage.routeFor(LegalIds.sellers));
  bool _accepted = false;
  PickedPhoto? _logo;

  /// Bannière choisie et recadrée, ou retirée ; enregistrée avec le reste.
  PickedPhoto? _banner;
  bool _bannerGone = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final (dial, local) = splitE164(widget.whatsapp);
    _dial = dial;
    _phone = TextEditingController(text: local);
  }

  @override
  void dispose() {
    for (final c in [_name, _description, _city, _district, _phone, _returnDays]) {
      c.dispose();
    }
    _terms.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _fail(String message) {
    setState(() => _error = message);
    if (_scroll.hasClients) {
      _scroll.animateTo(0, duration: MmMotion.transition, curve: Curves.easeOut);
    }
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return _fail('Vérifiez les champs signalés en rouge.');
    if (_shop == null && !_accepted) return _fail('Acceptez les conditions des vendeurs pour ouvrir votre boutique.');
    final repo = ref.read(shopsRepositoryProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final whatsapp = toE164(_dial, _phone.text);
      var logoFailed = false;
      if (_shop == null) {
        final id = await repo.open(
          name: _name.text,
          type: _type,
          city: _city.text,
          whatsapp: whatsapp,
          acceptTerms: _accepted,
          district: _district.text,
          description: _description.text,
          pickup: _pickup,
        );
        // La boutique existe : un logo refusé ne doit pas faire croire le contraire.
        if (_logo != null) {
          try {
            await repo.setLogo(id, _logo!);
          } on CatalogFailure {
            logoFailed = true;
          }
        }
      } else {
        await repo.update(_shop.id, {
          'name': _name.text,
          'description': _description.text,
          'city': _city.text,
          'district': _district.text,
          'pickup_enabled': _pickup,
          'return_days': int.tryParse(_returnDays.text.trim()),
          'whatsapp': whatsapp,
        });
        if (_logo != null) await repo.setLogo(_shop.id, _logo!);
        if (_banner != null || _bannerGone) await repo.setBanner(_shop.id, _banner);
      }
      ref.invalidate(myShopProvider);
      if (_shop != null) {
        ref
          ..invalidate(shopSellerProvider(_shop.id))
          ..invalidate(shopPageProvider(_shop.id));
      }
      if (!mounted) return;
      MmToast.show(
        context,
        logoFailed
            ? 'Boutique ouverte. Le logo n’a pas pu être envoyé : ajoutez-le dans les réglages.'
            : _shop == null
            ? 'Votre boutique est ouverte.'
            : 'Boutique enregistrée.',
        kind: logoFailed ? MmBannerKind.warning : MmBannerKind.success,
      );
      _shop == null ? context.pushReplacement(MyShopPage.route) : context.pop();
    } on CatalogFailure catch (e) {
      if (mounted) _fail(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close() async {
    final ctrl = TextEditingController();
    final word = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Fermer la boutique ?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Vos articles ne seront plus en vente, et vos documents et votre numéro seront effacés. C’est définitif. '
              'Tapez FERMER pour confirmer.',
            ),
            const SizedBox(height: 12),
            TextField(key: const ValueKey('close-word'), controller: ctrl, autofocus: true),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
          TextButton(
            key: const ValueKey('close-confirm'),
            style: TextButton.styleFrom(foregroundColor: MmColors.error),
            onPressed: () => Navigator.pop(c, ctrl.text),
            child: const Text('Fermer la boutique'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(seconds: 1), ctrl.dispose);
    if (word == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(shopsRepositoryProvider).close(_shop!.id, word);
      ref.invalidate(myShopProvider);
      ref.read(shopCatalogProvider.notifier).refresh().ignore();
      if (!mounted) return;
      MmToast.show(context, 'Votre boutique est fermée.', kind: MmBannerKind.success);
      context.go('/accueil');
    } on CatalogFailure catch (e) {
      if (mounted) _fail(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickBanner(MyShop shop) async {
    final p = await pickShopPhoto(context, ref, 'Bannière de la boutique');
    if (p == null || !mounted) return;
    final cropped = await BannerCropPage.open(context, p, name: shop.name, logoPath: shop.logoPath);
    if (cropped == null || !mounted) return;
    setState(() {
      _banner = cropped;
      _bannerGone = false;
    });
  }

  /// Bannière en haut de la boutique (maquette B5-7, B97).
  Widget _bannerTile(MyShop shop) {
    final kept = _bannerGone ? null : shop.bannerPath;
    final has = _banner != null || kept != null;
    final allowed = shop.bannerState == 'on';
    return MmTile(
      title: 'Bannière',
      icon: Icons.panorama_outlined,
      children: [
        if (_banner != null)
          AspectRatio(
            aspectRatio: 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(MmRadius.lg),
              child: Image.memory(_banner!.bytes, fit: BoxFit.cover),
            ),
          )
        else if (kept != null)
          ShopBanner(path: kept, shop: shop.name),
        if (allowed || has)
          Row(
            spacing: 10,
            children: [
              if (allowed)
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('shop-banner'),
                    icon: const Icon(Icons.image_outlined, size: 20),
                    label: Text(has ? 'Changer' : 'Ajouter une bannière'),
                    onPressed: _busy ? null : () => _pickBanner(shop),
                  ),
                ),
              if (has)
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('shop-banner-remove'),
                    style: OutlinedButton.styleFrom(foregroundColor: MmColors.discount),
                    icon: const Icon(Icons.delete_outline, size: 20),
                    label: const Text('Retirer'),
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _bannerGone = shop.bannerPath != null;
                            _banner = null;
                          }),
                  ),
                ),
            ],
          ),
        Text(switch (shop.bannerState) {
          'on' => 'Visible en haut de votre boutique. Idéal : 1200 × 400 px.',
          'verified_only' =>
            'Les bannières sont réservées aux boutiques vérifiées. Demandez la vérification dans Ma boutique.',
          _ => 'Les bannières sont coupées pour le moment. La vôtre est gardée.',
        }, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final cities = ref.watch(citiesProvider).value ?? const <String>[];
    final info = ref.watch(marketplaceInfoProvider).value ?? const MarketplaceInfo();
    final shop = _shop;
    const gap = SizedBox(height: MmSpace.s4);
    return Scaffold(
      appBar: AppBar(title: Text(shop == null ? 'Ouvrir ma boutique' : 'Réglages de la boutique')),
      body: Form(
        key: _form,
        // Colonne entière (pas de liste paresseuse) : tous les champs restent contrôlés, même hors de l'écran.
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[MmBanner(kind: MmBannerKind.error, message: _error!), gap],
              if (shop == null) ...[
                Text(
                  'Votre boutique est ouverte tout de suite. Vos articles sont en vente dès que vous les publiez.',
                  style: text.bodyMedium?.copyWith(color: MmColors.inkMuted),
                ),
                gap,
              ],
              if (shop != null && (shop.bannerState != 'off' || shop.bannerPath != null)) ...[_bannerTile(shop), gap],
              MmTile(
                title: 'Votre boutique',
                icon: Icons.storefront_outlined,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: SizedBox.square(
                          dimension: 72,
                          child: _logo != null
                              ? Image.memory(_logo!.bytes, fit: BoxFit.cover)
                              : shop != null
                              ? ShopLogo(name: shop.name, path: shop.logoPath, size: 72)
                              : const ColoredBox(
                                  color: MmColors.iconTint,
                                  child: Center(
                                    child: Text(
                                      'Logo',
                                      style: TextStyle(color: MmColors.primary, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            OutlinedButton(
                              key: const ValueKey('shop-logo'),
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      final p = await pickShopPhoto(context, ref, 'Logo de la boutique');
                                      if (p != null && mounted) setState(() => _logo = p);
                                    },
                              child: Text(
                                _logo != null || shop?.logoPath != null ? 'Changer le logo' : 'Ajouter un logo',
                              ),
                            ),
                            if (shop == null)
                              Text(
                                'Facultatif, modifiable plus tard',
                                style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  MmTextField(
                    key: const ValueKey('shop-name'),
                    label: 'Nom de la boutique',
                    hint: 'Ex. Awa Mode',
                    controller: _name,
                    showLabelAbove: true,
                    validator: (v) {
                      final n = (v ?? '').trim();
                      return n.length < 2 || n.length > 60 ? 'Entre 2 et 60 caractères.' : null;
                    },
                  ),
                  MmTextField(
                    label: 'Présentation (facultatif)',
                    hint: 'Ce que vous vendez, en quelques mots',
                    controller: _description,
                    maxLines: 3,
                    showLabelAbove: true,
                    validator: (v) => (v ?? '').trim().length > 500 ? '500 caractères au plus.' : null,
                  ),
                ],
              ),
              gap,
              if (shop == null) ...[
                MmTile(
                  title: 'Vous vendez en tant que',
                  icon: Icons.person_outline,
                  children: [
                    SellerTypeChoice(
                      value: _type,
                      hints: const {SellerType.individual: 'En votre nom', SellerType.company: 'Avec RCCM ou IFU'},
                      onChanged: (t) => setState(() => _type = t),
                    ),
                  ],
                ),
                gap,
              ],
              MmTile(
                title: 'Où vous trouver',
                icon: Icons.location_on_outlined,
                children: [
                  CityField(controller: _city, cities: cities),
                  MmTextField(
                    label: 'Quartier et repère (facultatif)',
                    hint: 'Ex. Belleville, près du marché',
                    controller: _district,
                    showLabelAbove: true,
                    validator: (v) => (v ?? '').trim().length > 200 ? '200 caractères au plus.' : null,
                  ),
                  if (info.pickupEnabled)
                    MmSettingSwitch(
                      label: 'Retrait chez moi',
                      hint: 'Les clients peuvent venir chercher leur commande.',
                      value: _pickup,
                      onChanged: (v) => setState(() => _pickup = v),
                    ),
                  if (shop != null)
                    MmSettingRow(
                      key: const ValueKey('shop-cod-readonly'),
                      label: 'Paiement à la livraison',
                      hint: shop.cod
                          ? 'Réglé par BurkiBuy.'
                          : 'Réglé par BurkiBuy : vos clients paient à la commande, à BurkiBuy.',
                      child: Text(shop.cod ? 'Accepté' : 'Non', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                ],
              ),
              gap,
              MmTile(
                title: 'Votre contact',
                icon: Icons.chat_outlined,
                children: [
                  PhoneField(
                    label: 'WhatsApp',
                    controller: _phone,
                    dial: _dial,
                    icon: Icons.chat_outlined,
                    onDialChanged: (d) => setState(() => _dial = d),
                  ),
                  const ShopNote(
                    icon: Icons.lock_outline,
                    text: 'Réservé à BurkiBuy. Les clients ne voient pas ce numéro.',
                  ),
                ],
              ),
              if (shop != null) ...[
                gap,
                MmTile(
                  title: 'Retours et commission',
                  icon: Icons.assignment_return_outlined,
                  children: [
                    MmTextField(
                      key: const ValueKey('return-days'),
                      label: 'Délai de retour (jours)',
                      hint: '${shop.returnDaysCommon}',
                      controller: _returnDays,
                      keyboardType: TextInputType.number,
                      showLabelAbove: true,
                      validator: (v) {
                        final t = (v ?? '').trim();
                        if (t.isEmpty) return null;
                        final n = int.tryParse(t);
                        return n == null || n < shop.returnDaysCommon || n > shop.returnDaysMax
                            ? 'Entre ${shop.returnDaysCommon} et ${shop.returnDaysMax} jours.'
                            : null;
                      },
                    ),
                    Text(
                      'Au moins ${shop.returnDaysCommon} jours. Laissez vide pour garder ce délai.',
                      style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
                    ),
                    ShopNote(
                      icon: Icons.percent,
                      text: shop.commissionRate == null
                          ? 'Commission de BurkiBuy : pas encore fixée.'
                          : 'Commission de BurkiBuy : ${rateLabel(shop.commissionRate!)} du prix des articles vendus, '
                                'sans la livraison.',
                    ),
                  ],
                ),
                gap,
                Center(
                  child: TextButton(
                    key: const ValueKey('close-shop'),
                    style: TextButton.styleFrom(foregroundColor: MmColors.error),
                    onPressed: _busy || shop.suspended ? null : _close,
                    child: const Text('Fermer ma boutique'),
                  ),
                ),
              ],
              if (shop == null) ...[
                const SizedBox(height: MmSpace.s2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Checkbox(
                      key: const ValueKey('accept-terms'),
                      value: _accepted,
                      onChanged: (v) => setState(() => _accepted = v ?? false),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text.rich(
                          key: const ValueKey('seller-terms'),
                          TextSpan(
                            children: [
                              const TextSpan(text: 'J’accepte les '),
                              TextSpan(
                                text: 'conditions des vendeurs',
                                recognizer: _terms,
                                style: const TextStyle(
                                  color: MmColors.primary,
                                  fontWeight: FontWeight.w600,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                              TextSpan(
                                text: info.commissionRate == null
                                    ? ', dont la commission sur les ventes.'
                                    : ', dont la commission de ${rateLabel(info.commissionRate!)} sur les ventes.',
                              ),
                            ],
                          ),
                          style: const TextStyle(height: 1.5),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          MmButton(
            key: const ValueKey('shop-save'),
            label: shop == null ? 'Ouvrir ma boutique' : 'Enregistrer',
            loading: _busy,
            onPressed: _busy ? null : _save,
          ),
        ],
      ),
    );
  }
}
