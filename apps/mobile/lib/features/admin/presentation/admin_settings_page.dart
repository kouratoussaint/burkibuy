import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../../catalog/domain/shop_display.dart';
import '../data/settings_repository.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(supabaseClientProvider)),
);
final adminSettingsProvider = FutureProvider.autoDispose<ShopSettings>(
  (ref) => ref.watch(settingsRepositoryProvider).get(),
);

/// Administration → Paramètres (lot 8.1) : remise, frais de livraison par ville, contact, annulation, numéro.
class AdminSettingsPage extends ConsumerWidget {
  const AdminSettingsPage({super.key});

  static const route = '/admin/parametres';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final settings = perms.contains('settings.manage') ? ref.watch(adminSettingsProvider) : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Paramètres')),
      body: switch (settings) {
        null => const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Paramètres ».'),
        ),
        AsyncData(:final value) => _SettingsForm(initial: value),
        AsyncError(:final error) => Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.error,
            message: error is CatalogFailure ? error.message : 'Chargement impossible.',
          ),
        ),
        _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      },
    );
  }
}

class _SettingsForm extends ConsumerStatefulWidget {
  const _SettingsForm({required this.initial});

  final ShopSettings initial;

  @override
  ConsumerState<_SettingsForm> createState() => _SettingsFormState();
}

class _SettingsFormState extends ConsumerState<_SettingsForm> {
  late bool _delivery = widget.initial.deliveryEnabled;
  late bool _pickup = widget.initial.pickupEnabled;
  late final _place = TextEditingController(text: widget.initial.pickupPlace);
  late final _whatsapp = TextEditingController(text: widget.initial.whatsapp);
  late final _defaultFee = TextEditingController(text: widget.initial.defaultFee?.toString() ?? '');
  late final _prefix = TextEditingController(text: widget.initial.prefix);
  late final Map<String, int> _fees = {...widget.initial.cityFees};
  late CancelRule _cancel = widget.initial.cancel;
  late int _digits = widget.initial.digits;
  // Boutique en ligne (lot F1, maquette FP-W-Reglages).
  late bool _asAmount = widget.initial.display.discountAsAmount;
  late final _salesMin = TextEditingController(text: '${widget.initial.display.salesBadgeMin}');
  late bool _salesCards = widget.initial.display.salesOnCards;
  late bool _salesProduct = widget.initial.display.salesOnProduct;
  late final _shareMessage = TextEditingController(text: widget.initial.display.shareMessage);
  late final _appUrl = TextEditingController(text: widget.initial.display.appUrl);
  late bool _limitStock = widget.initial.display.limitToStock;
  late final _maxQty = TextEditingController(text: '${widget.initial.display.maxQtyPerItem}');
  late bool _lowNote = widget.initial.display.lowStockNote;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_place, _whatsapp, _defaultFee, _prefix, _salesMin, _shareMessage, _appUrl, _maxQty]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _amount(String s) {
    final t = s.replaceAll(RegExp(r'[\s  ]'), '');
    return t.isEmpty ? null : int.tryParse(t);
  }

  Future<void> _addCity() async {
    final result = await showModalBottomSheet<(String, int)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _CityFeeSheet(cities: widget.initial.cities.where((c) => !_fees.containsKey(c)).toList()),
    );
    if (result != null) setState(() => _fees[result.$1] = result.$2);
  }

  Future<void> _save() async {
    final fee = _amount(_defaultFee.text);
    if (_defaultFee.text.trim().isNotEmpty && fee == null) {
      setState(() => _error = 'Frais par défaut : un montant entier en FCFA, ou vide.');
      return;
    }
    final salesMin = _amount(_salesMin.text);
    final maxQty = _amount(_maxQty.text) ?? 0;
    final url = _appUrl.text.trim();
    final invalid = salesMin == null
        ? 'Nombre de ventes : un nombre entier (0 ou plus).'
        : _maxQty.text.trim().isNotEmpty && _amount(_maxQty.text) == null
        ? 'Maximum par article : un nombre entier (0 = sans maximum).'
        : url.isNotEmpty && !RegExp(r'^https://\S+$').hasMatch(url)
        ? 'Lien de l’application : une adresse https://…'
        : null;
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(settingsRepositoryProvider)
          .save(
            ShopSettings(
              deliveryEnabled: _delivery,
              pickupEnabled: _pickup,
              pickupPlace: _place.text,
              whatsapp: _whatsapp.text,
              defaultFee: fee,
              cityFees: _fees,
              cancel: _cancel,
              prefix: _prefix.text,
              digits: _digits,
              cities: widget.initial.cities,
              display: ShopDisplay(
                discountAsAmount: _asAmount,
                salesBadgeMin: salesMin!,
                salesOnCards: _salesCards,
                salesOnProduct: _salesProduct,
                shareMessage: _shareMessage.text,
                appUrl: url,
                limitToStock: _limitStock,
                maxQtyPerItem: maxQty,
                lowStockNote: _lowNote,
              ),
            ),
          );
      if (mounted) MmToast.show(context, 'Paramètres enregistrés.', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final example = '${_prefix.text.toUpperCase()}${'1'.padLeft(_digits, '0')}';
    final cities = _fees.keys.toList()..sort();
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(MmSizes.pageGutter),
            children: [
              if (_error != null) ...[
                MmBanner(kind: MmBannerKind.error, message: _error!),
                const SizedBox(height: MmSpace.s3),
              ],
              MmTile(
                title: 'Remise des commandes',
                icon: Icons.local_shipping_outlined,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Livraison proposée'),
                    value: _delivery,
                    activeTrackColor: MmColors.success,
                    onChanged: (v) => setState(() => _delivery = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Retrait à la boutique proposé'),
                    value: _pickup,
                    activeTrackColor: MmColors.success,
                    onChanged: (v) => setState(() => _pickup = v),
                  ),
                  MmTextField(
                    label: 'Lieu de retrait (montré au client)',
                    hint: 'Ex. Boutique MON MOOD., Gounghin',
                    controller: _place,
                    maxLines: 2,
                    showLabelAbove: true,
                  ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'Frais de livraison',
                icon: Icons.payments_outlined,
                children: [
                  Text(
                    'Une ville listée prend ses frais ; les autres villes prennent les frais par défaut. Sans frais par '
                    'défaut, la livraison n’est proposée que dans les villes listées.',
                    style: muted,
                  ),
                  MmTextField(
                    label: 'Frais par défaut (FCFA, vide = aucun)',
                    controller: _defaultFee,
                    keyboardType: TextInputType.number,
                    showLabelAbove: true,
                  ),
                  for (final c in cities)
                    Row(
                      children: [
                        Expanded(child: Text(c, style: text.bodyLarge)),
                        Text(fcfa(_fees[c]!), style: text.titleSmall),
                        IconButton(
                          tooltip: 'Retirer $c',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _fees.remove(c)),
                        ),
                      ],
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Ajouter une ville'),
                      onPressed: _addCity,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'Contact',
                icon: Icons.chat_outlined,
                children: [
                  MmTextField(
                    label: 'Numéro WhatsApp de la boutique',
                    hint: '+22670000000',
                    controller: _whatsapp,
                    keyboardType: TextInputType.phone,
                    showLabelAbove: true,
                  ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'Annulation par le client',
                icon: Icons.cancel_outlined,
                children: [
                  RadioGroup<CancelRule>(
                    groupValue: _cancel,
                    onChanged: (v) => setState(() => _cancel = v ?? _cancel),
                    child: Column(
                      children: [
                        for (final r in CancelRule.values)
                          RadioListTile<CancelRule>(
                            contentPadding: EdgeInsets.zero,
                            value: r,
                            activeColor: MmColors.primary,
                            title: Text(r.label),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'Numéro de commande',
                icon: Icons.tag,
                children: [
                  MmTextField(
                    label: 'Préfixe',
                    controller: _prefix,
                    showLabelAbove: true,
                    onChanged: (_) => setState(() {}),
                  ),
                  Row(
                    children: [
                      Expanded(child: Text('Chiffres : $_digits', style: text.bodyLarge)),
                      IconButton(
                        tooltip: 'Moins de chiffres',
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: _digits > 4 ? () => setState(() => _digits--) : null,
                      ),
                      IconButton(
                        tooltip: 'Plus de chiffres',
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: _digits < 10 ? () => setState(() => _digits++) : null,
                      ),
                    ],
                  ),
                  Text('Exemple : $example (les numéros déjà attribués ne changent pas).', style: muted),
                ],
              ),
              const SizedBox(height: MmSpace.s5),
              Text('Boutique en ligne', style: text.titleLarge),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'Affichage des promotions',
                icon: Icons.sell_outlined,
                children: [
                  RadioGroup<bool>(
                    groupValue: _asAmount,
                    onChanged: (v) => setState(() => _asAmount = v ?? _asAmount),
                    child: const Column(
                      children: [
                        RadioListTile<bool>(
                          key: ValueKey('discount-amount'),
                          contentPadding: EdgeInsets.zero,
                          value: true,
                          activeColor: MmColors.primary,
                          title: Text('Montant de la réduction (−1 000 F)'),
                        ),
                        RadioListTile<bool>(
                          key: ValueKey('discount-percent'),
                          contentPadding: EdgeInsets.zero,
                          value: false,
                          activeColor: MmColors.primary,
                          title: Text('Pourcentage (−20 %)'),
                        ),
                      ],
                    ),
                  ),
                  Text('Cartes de l’accueil (avant le nom), fiche article, recherche.', style: muted),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'Nombre de ventes',
                icon: Icons.bar_chart,
                children: [
                  MmTextField(
                    key: const ValueKey('sales-min'),
                    label: 'Afficher « N vendus » à partir de (ventes)',
                    controller: _salesMin,
                    keyboardType: TextInputType.number,
                    showLabelAbove: true,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sur la fiche article'),
                    value: _salesProduct,
                    activeTrackColor: MmColors.success,
                    onChanged: (v) => setState(() => _salesProduct = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sur les cartes'),
                    value: _salesCards,
                    activeTrackColor: MmColors.success,
                    onChanged: (v) => setState(() => _salesCards = v),
                  ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'Partage d’un article',
                icon: Icons.share_outlined,
                children: [
                  MmTextField(
                    label: 'Message ({nom}, {prix}, {ancien_prix}, {lien})',
                    controller: _shareMessage,
                    maxLines: 2,
                    showLabelAbove: true,
                    onChanged: (_) => setState(() {}),
                  ),
                  MmTextField(
                    label: 'Lien de l’application (vide = sans lien)',
                    hint: ShopDisplay.defaultAppUrl,
                    controller: _appUrl,
                    keyboardType: TextInputType.url,
                    showLabelAbove: true,
                    onChanged: (_) => setState(() {}),
                  ),
                  Text(
                    'Aperçu : ${ShopDisplay(shareMessage: _shareMessage.text, appUrl: _appUrl.text).shareText(name: 'T-shirt Burkina Fière', price: '4 000 FCFA', oldPrice: '5 000 FCFA')}',
                    style: muted,
                  ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'Quantité',
                icon: Icons.shopping_cart_outlined,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Limiter la quantité au stock disponible'),
                    value: _limitStock,
                    activeTrackColor: MmColors.success,
                    onChanged: (v) => setState(() => _limitStock = v),
                  ),
                  MmTextField(
                    label: 'Maximum par commande et par article (0 = sans maximum)',
                    controller: _maxQty,
                    keyboardType: TextInputType.number,
                    showLabelAbove: true,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Indiquer « Plus que N en stock » sous le seuil d’alerte'),
                    value: _lowNote,
                    activeTrackColor: MmColors.success,
                    onChanged: (v) => setState(() => _lowNote = v),
                  ),
                ],
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(MmSizes.pageGutter),
            child: MmButton(label: 'Enregistrer les paramètres', loading: _saving, onPressed: _saving ? null : _save),
          ),
        ),
      ],
    );
  }
}

class _CityFeeSheet extends StatefulWidget {
  const _CityFeeSheet({required this.cities});

  final List<String> cities;

  @override
  State<_CityFeeSheet> createState() => _CityFeeSheetState();
}

class _CityFeeSheetState extends State<_CityFeeSheet> {
  String? _city;
  final _fee = TextEditingController();

  @override
  void dispose() {
    _fee.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final amount = int.tryParse(_fee.text.replaceAll(RegExp(r'\s'), ''));
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MmSizes.pageGutter,
        0,
        MmSizes.pageGutter,
        MediaQuery.viewInsetsOf(context).bottom + MmSpace.s4,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Frais d’une ville', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: MmSpace.s3),
          DropdownButtonFormField<String>(
            initialValue: _city,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Ville'),
            items: [for (final c in widget.cities) DropdownMenuItem(value: c, child: Text(c))],
            onChanged: (v) => setState(() => _city = v),
          ),
          const SizedBox(height: MmSpace.s3),
          TextField(
            key: const ValueKey('city-fee'),
            controller: _fee,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'Frais (FCFA)'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: MmSpace.s3),
          MmButton(
            label: 'Ajouter',
            onPressed: _city == null || amount == null ? null : () => Navigator.pop(context, (_city!, amount)),
          ),
        ],
      ),
    );
  }
}
