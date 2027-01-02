import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../loyalty/presentation/admin_loyalty.dart';
import '../../shops/admin/admin_market_settings_page.dart';
import 'admin_guide_page.dart';
import 'admin_rules_pages.dart';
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
import 'admin_email_settings.dart';
import 'client_email_settings.dart';
import '../data/settings_repository.dart';

import 'package:go_router/go_router.dart';

import '../../catalog/presentation/shop/home_v2_widgets.dart' show GuaranteesStrip;
import '../../payments/admin_mobile_money_settings_page.dart';
import '../../daily/admin_daily_page.dart';
import '../../taste/taste_pages.dart';
import '../../offers/admin_offers_pages.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(supabaseClientProvider)),
);
final adminSettingsProvider = FutureProvider.autoDispose<ShopSettings>(
  (ref) => ref.watch(settingsRepositoryProvider).get(),
);

/// Sections des Paramètres (lot F2, ordre du lot C2, maquette C2-3) ; mêmes réglages que la console Web.
/// « Market place » vient en tête, avant ces sections (page à part).
enum SettingsSection {
  orders('Commandes et livraison', 'Délais, retours, frais, retrait, annulation', Icons.inventory_2_outlined),
  payments('Paiements', 'Orange Money, Moov Money, captures', Icons.account_balance_wallet_outlined),
  shop('Site et application', 'Remise, ventes, partage, quantité', Icons.visibility_outlined),
  catalog('Catalogue et clients', 'Teintes, clients, rapport', Icons.shopping_bag_outlined),
  texts('Textes et messages', 'Messages rapides, garanties, fiche', Icons.chat_bubble_outline),
  loyalty('Fidélité', 'Points gagnés, réductions, expiration, simulateur', Icons.stars_outlined),
  emails('E-mails à l’administrateur', 'Adresses, actions reçues par e-mail', Icons.alternate_email),
  clientEmails('E-mails aux clients', 'Ce qu’ils reçoivent, modèles, quota Brevo', Icons.mark_email_read_outlined),
  identity('Identité de BurkiBuy', 'Nom, adresse, RCCM, IFU, reçus, WhatsApp', Icons.badge_outlined);

  const SettingsSection(this.title, this.subtitle, this.icon);
  final String title;
  final String subtitle;
  final IconData icon;
}

/// Administration → Paramètres : Market place, puis une entrée par section.
class AdminSettingsPage extends ConsumerWidget {
  const AdminSettingsPage({super.key});

  static const route = '/admin/parametres';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    Widget entry(IconData icon, String title, String subtitle, VoidCallback onTap, {Key? key}) => ListTile(
      key: key,
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, color: MmColors.ink),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right, color: MmColors.inkMuted),
      onTap: onTap,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Paramètres')),
      body: !perms.contains('settings.manage')
          ? const Padding(
              padding: EdgeInsets.all(MmSizes.pageGutter),
              child: MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Paramètres ».'),
            )
          : ListView(
              padding: const EdgeInsets.all(10),
              children: [
                Material(
                  color: MmColors.tile,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      entry(
                        Icons.storefront_outlined,
                        'Market place',
                        'Boutiques, paiement à la livraison, argent des vendeurs, livraison des vendeurs, retours, articles',
                        key: const ValueKey('settings-market'),
                        () => context.push(AdminMarketSettingsPage.route),
                      ),
                      entry(
                        Icons.local_shipping_outlined,
                        AdminDeliveryRulesPage.title,
                        'Livraison offerte, commande minimum, heures de service, jours fériés',
                        key: const ValueKey('settings-delivery-rules'),
                        () => context.push(AdminDeliveryRulesPage.route),
                      ),
                      entry(
                        Icons.campaign_outlined,
                        AdminNoticePage.title,
                        'Message en haut de l’accueil, fermeture aux clients',
                        key: const ValueKey('settings-notice'),
                        () => context.push(AdminNoticePage.route),
                      ),
                      entry(
                        Icons.notifications_none_rounded,
                        AdminDailyPage.title,
                        'Une notification par jour, son heure, son sujet, ses résultats',
                        key: const ValueKey('settings-daily'),
                        () => context.push(AdminDailyPage.route),
                      ),
                      entry(
                        Icons.auto_awesome_outlined,
                        AdminTastePage.title,
                        'Ce que chaque client voit d’abord, le mélange sur 10 articles',
                        key: const ValueKey('settings-taste'),
                        () => context.push(AdminTastePage.route),
                      ),
                      entry(
                        Icons.redeem_rounded,
                        AdminOffersPage.title,
                        'Bon de bienvenue, parrainage, points de visite, panier oublié',
                        key: const ValueKey('settings-offers'),
                        () => context.push(AdminOffersPage.route),
                      ),
                      entry(
                        Icons.celebration_outlined,
                        AdminSeasonsPage.title,
                        'Tabaski, fête des mères, rentrée, Noël',
                        key: const ValueKey('settings-seasons'),
                        () => context.push(AdminSeasonsPage.route),
                      ),
                      entry(
                        Icons.lightbulb_outline_rounded,
                        AdminGuidePage.title,
                        'Commande pas à pas, protection de l’acheteur, bulles sur l’accueil',
                        key: const ValueKey('settings-guide'),
                        () => context.push(AdminGuidePage.route),
                      ),
                      entry(
                        Icons.percent_rounded,
                        'Commission',
                        'Taux général et taux par catégorie',
                        key: const ValueKey('settings-commission'),
                        () => context.push(AdminCommissionPage.route),
                      ),
                      entry(
                        Icons.notifications_active_outlined,
                        AdminTeamAlertsPage.title,
                        'Qui reçoit quoi, résumé du soir',
                        key: const ValueKey('settings-alerts'),
                        () => context.push(AdminTeamAlertsPage.route),
                      ),
                      for (final s in SettingsSection.values)
                        entry(
                          s.icon,
                          s.title,
                          s.subtitle,
                          key: ValueKey('settings-${s.name}'),
                          () =>
                              Navigator.of(context)
                                  .push(MaterialPageRoute<void>(builder: (_) => AdminSettingsSectionPage(section: s))),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

/// Une section des Paramètres (chargée à l'ouverture, enregistrée en une fois).
class AdminSettingsSectionPage extends ConsumerWidget {
  const AdminSettingsSectionPage({super.key, required this.section});

  final SettingsSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (section == SettingsSection.emails) {
      return Scaffold(
        appBar: AppBar(title: Text(section.title)),
        body: const AdminEmailSettingsView(),
      );
    }
    if (section == SettingsSection.clientEmails) {
      return Scaffold(
        appBar: AppBar(title: Text(section.title)),
        body: const ClientEmailSettingsView(),
      );
    }
    if (section == SettingsSection.payments) {
      return Scaffold(
        appBar: AppBar(title: Text(section.title)),
        body: const AdminPaymentSettingsView(),
      );
    }
    if (section == SettingsSection.loyalty) {
      return Scaffold(
        appBar: AppBar(title: Text(section.title)),
        body: const AdminLoyaltySettingsView(),
      );
    }
    final settings = ref.watch(adminSettingsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(section.title)),
      body: switch (settings) {
        AsyncData(:final value) => _SettingsForm(initial: value, section: section),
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
  const _SettingsForm({required this.initial, required this.section});

  final ShopSettings initial;
  final SettingsSection section;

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
  late bool _blink = widget.initial.display.promoBlink;
  late bool _download = widget.initial.display.imageDownload;
  // Lot F2 (maquettes F2-M).
  late final Map<String, int> _lead = {...widget.initial.leadHours};
  late final _defaultLead = TextEditingController(text: '${widget.initial.defaultLeadHours}');
  late bool _returns = widget.initial.display.returnsEnabled;
  late final _returnDays = TextEditingController(text: '${widget.initial.display.returnDays}');
  late final _returnCond = TextEditingController(text: widget.initial.display.returnConditions);
  late final bool _proofs = widget.initial.display.proofsEnabled;
  late final List<TextEditingController> _quick = [
    for (final m in widget.initial.quickMessages) TextEditingController(text: m),
  ];
  late final List<({TextEditingController text, String icon, bool enabled})> _guar = [
    for (final g in widget.initial.display.guarantees)
      (text: TextEditingController(text: g.text), icon: g.icon, enabled: g.enabled),
  ];
  late final List<({TextEditingController title, TextEditingController subtitle})> _reass = [
    for (final r in widget.initial.display.reassurance)
      (title: TextEditingController(text: r.title), subtitle: TextEditingController(text: r.subtitle)),
  ];
  late final List<String> _sizes = [...widget.initial.sizes];
  late final List<String> _palette = [...widget.initial.palette];
  late final _loyal = TextEditingController(text: '${widget.initial.loyalMin}');
  late final _relaunch = TextEditingController(text: '${widget.initial.relaunchDays}');
  late final _weekly = TextEditingController(text: '${widget.initial.announcementsWeekly}');
  late final _growth = TextEditingController(text: '${widget.initial.growthThreshold}');
  late final _cancelRate = TextEditingController(text: '${widget.initial.cancelThreshold}');
  late final _marginDrop = TextEditingController(text: '${widget.initial.marginDropPts}');
  late final _idName = TextEditingController(text: widget.initial.identity.name);
  late final _idAddress = TextEditingController(text: widget.initial.identity.address);
  late final _idCity = TextEditingController(text: widget.initial.identity.city);
  late final _idPhone = TextEditingController(text: widget.initial.identity.phone);
  late final _idEmail = TextEditingController(text: widget.initial.identity.email);
  late final _idRccm = TextEditingController(text: widget.initial.identity.rccm);
  late final _idIfu = TextEditingController(text: widget.initial.identity.ifu);
  late final _idFooter = TextEditingController(text: widget.initial.identity.receiptFooter);
  late bool _idWhatsapp = widget.initial.identity.showWhatsapp;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [
      _place,
      _whatsapp,
      _defaultFee,
      _prefix,
      _salesMin,
      _shareMessage,
      _appUrl,
      _maxQty,
      _defaultLead,
      _returnDays,
      _returnCond,
      _loyal,
      _relaunch,
      _weekly,
      _growth,
      _cancelRate,
      _marginDrop,
      _idName,
      _idAddress,
      _idCity,
      _idPhone,
      _idEmail,
      _idRccm,
      _idIfu,
      _idFooter,
      ..._quick,
      for (final g in _guar) g.text,
      for (final r in _reass) ...[r.title, r.subtitle],
    ]) {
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
    final ints = {
      'Délai des autres villes': _amount(_defaultLead.text),
      'Délai de retour': _amount(_returnDays.text),
      'Seuil « Fidèle »': _amount(_loyal.text),
      'Seuil « À relancer »': _amount(_relaunch.text),
      'Annonces par semaine': _amount(_weekly.text),
      'Forte hausse': _amount(_growth.text),
      'Annulations à surveiller': _amount(_cancelRate.text),
      'Baisse de marge à surveiller': _amount(_marginDrop.text),
    };
    final badInt = ints.entries.where((e) => e.value == null).firstOrNull?.key;
    final invalid = badInt != null
        ? '$badInt : un nombre entier.'
        : salesMin == null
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
                promoBlink: _blink,
                imageDownload: _download,
                returnsEnabled: _returns,
                returnDays: ints['Délai de retour']!,
                returnConditions: _returnCond.text,
                proofsEnabled: _proofs,
                guarantees: [for (final g in _guar) (icon: g.icon, text: g.text.text, enabled: g.enabled)],
                reassurance: [for (final r in _reass) (title: r.title.text, subtitle: r.subtitle.text)],
              ),
              leadHours: _lead,
              defaultLeadHours: ints['Délai des autres villes']!,
              quickMessages: [for (final c in _quick) c.text],
              sizes: _sizes,
              palette: _palette,
              loyalMin: ints['Seuil « Fidèle »']!,
              relaunchDays: ints['Seuil « À relancer »']!,
              announcementsWeekly: ints['Annonces par semaine']!,
              growthThreshold: ints['Forte hausse']!,
              cancelThreshold: ints['Annulations à surveiller']!,
              marginDropPts: ints['Baisse de marge à surveiller']!,
              identity: ShopIdentity(
                name: _idName.text,
                address: _idAddress.text,
                city: _idCity.text,
                phone: _idPhone.text,
                email: _idEmail.text,
                rccm: _idRccm.text,
                ifu: _idIfu.text,
                receiptFooter: _idFooter.text,
                showWhatsapp: _idWhatsapp,
              ),
            ),
          );
      ref.invalidate(adminSettingsProvider);
      if (mounted) MmToast.show(context, 'Paramètres enregistrés.', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ------------------------------------------------------------------ Sections ajoutées au lot F2
  Widget _num(String label, TextEditingController c, {Key? key, String? hint}) => MmTextField(
    key: key,
    label: label,
    hint: hint,
    controller: c,
    keyboardType: TextInputType.number,
    showLabelAbove: true,
  );

  Widget _switch(String title, bool value, ValueChanged<bool> onChanged, {Key? key}) => SwitchListTile(
    key: key,
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    value: value,
    activeTrackColor: MmColors.success,
    onChanged: onChanged,
  );

  Future<void> _addLead() async {
    final result = await showModalBottomSheet<(String, int)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _CityFeeSheet(
        cities: widget.initial.cities.where((c) => !_lead.containsKey(c)).toList(),
        title: 'Délai d’une ville',
        valueLabel: 'Délai (heures)',
      ),
    );
    if (result != null) setState(() => _lead[result.$1] = result.$2);
  }

  List<Widget> _deliveryAndReturns(TextTheme text, TextStyle? muted) {
    final cities = _lead.keys.toList()..sort();
    return [
      MmTile(
        title: 'Délais de livraison',
        icon: Icons.schedule_outlined,
        children: [
          Text('Affichés au client : fiche article, date estimée selon sa ville, suivi.', style: muted),
          for (final c in cities)
            Row(
              children: [
                Expanded(child: Text(c, style: text.bodyLarge)),
                Text('${_lead[c]} h', style: text.titleSmall),
                IconButton(
                  tooltip: 'Retirer le délai de $c',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _lead.remove(c)),
                ),
              ],
            ),
          _num('Autres villes (heures)', _defaultLead, key: const ValueKey('default-lead')),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Ajouter un délai'),
              onPressed: _addLead,
            ),
          ),
        ],
      ),
      const SizedBox(height: MmSpace.s3),
      MmTile(
        title: 'Retours et échanges',
        icon: Icons.assignment_return_outlined,
        children: [
          _switch('Retours acceptés', _returns, (v) => setState(() => _returns = v)),
          _num('Délai de retour (jours après réception)', _returnDays, key: const ValueKey('return-days')),
          MmTextField(
            label: 'Conditions montrées au client',
            controller: _returnCond,
            maxLines: 2,
            showLabelAbove: true,
          ),
          Text('Le délai se met à jour partout ; une demande hors délai est refusée.', style: muted),
        ],
      ),
    ];
  }

  List<Widget> _texts(TextTheme text, TextStyle? muted) => [
    MmTile(
      title: 'Messages rapides',
      icon: Icons.quickreply_outlined,
      children: [
        Text('Proposés à l’équipe au changement d’étape d’une commande.', style: muted),
        for (var i = 0; i < _quick.length; i++)
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey('quick-$i'),
                  controller: _quick[i],
                  maxLength: 200,
                  decoration: const InputDecoration(counterText: '', isDense: true),
                ),
              ),
              IconButton(
                tooltip: 'Monter le message ${i + 1}',
                icon: const Icon(Icons.arrow_upward),
                onPressed: i == 0 ? null : () => setState(() => _quick.insert(i - 1, _quick.removeAt(i))),
              ),
              IconButton(
                tooltip: 'Retirer le message ${i + 1}',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _quick.removeAt(i).dispose()),
              ),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('quick-add'),
            icon: const Icon(Icons.add),
            label: const Text('Ajouter un message'),
            onPressed: () => setState(() => _quick.add(TextEditingController())),
          ),
        ),
      ],
    ),
    const SizedBox(height: MmSpace.s3),
    MmTile(
      title: 'Garanties de l’accueil',
      icon: Icons.verified_user_outlined,
      children: [
        Text('{jours_retour} reprend le délai de retour.', style: muted),
        for (var i = 0; i < _guar.length; i++)
          Row(
            children: [
              PopupMenuButton<String>(
                tooltip: 'Icône de la garantie ${i + 1}',
                icon: Icon(GuaranteesStrip.iconFor(_guar[i].icon), color: MmColors.successInk),
                onSelected: (v) => setState(() => _guar[i] = (text: _guar[i].text, icon: v, enabled: _guar[i].enabled)),
                itemBuilder: (_) => [
                  for (final k in const ['cash', 'return', 'truck', 'shield', 'star', 'chat', 'gift', 'clock'])
                    PopupMenuItem(value: k, child: Icon(GuaranteesStrip.iconFor(k))),
                ],
              ),
              Expanded(
                child: TextField(
                  controller: _guar[i].text,
                  maxLength: 40,
                  decoration: const InputDecoration(counterText: '', isDense: true),
                ),
              ),
              Switch(
                value: _guar[i].enabled,
                activeTrackColor: MmColors.success,
                onChanged: (v) => setState(() => _guar[i] = (text: _guar[i].text, icon: _guar[i].icon, enabled: v)),
              ),
            ],
          ),
      ],
    ),
    const SizedBox(height: MmSpace.s3),
    MmTile(
      title: 'Rassurer sur la fiche article',
      icon: Icons.shopping_bag_outlined,
      children: [
        for (final (i, label) in const ['Paiement', 'Retours', 'Protection'].indexed)
          if (i < _reass.length) ...[
            MmTextField(label: '$label : titre', controller: _reass[i].title, showLabelAbove: true),
            MmTextField(label: '$label : détail', controller: _reass[i].subtitle, showLabelAbove: true),
          ],
      ],
    ),
  ];

  List<Widget> _catalog(TextTheme text, TextStyle? muted) {
    Color hex(String h) => Color(int.parse('FF${h.substring(1)}', radix: 16));
    return [
      MmTile(
        title: 'Teintes proposées',
        icon: Icons.palette_outlined,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final c in _palette)
                Tooltip(
                  message: 'Retirer $c',
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _palette.remove(c)),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: hex(c),
                        shape: BoxShape.circle,
                        border: Border.all(color: MmColors.border),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Text('Toucher une teinte pour la retirer. Toute autre teinte reste possible sur un article.', style: muted),
        ],
      ),
      const SizedBox(height: MmSpace.s3),
      MmTile(
        title: 'Clients',
        icon: Icons.people_outline,
        children: [
          _num('« Fidèle » à partir de (commandes)', _loyal, key: const ValueKey('loyal')),
          _num('« À relancer » après (jours sans commande)', _relaunch),
          _num('Annonces aux clients par semaine (au plus)', _weekly),
        ],
      ),
      const SizedBox(height: MmSpace.s3),
      MmTile(
        title: 'Rapport de la boutique',
        icon: Icons.insights_outlined,
        children: [
          _num('Article en forte hausse à partir de (%)', _growth),
          _num('Annulations à surveiller à partir de (%)', _cancelRate),
          _num('Baisse de marge brute à surveiller (points)', _marginDrop),
        ],
      ),
    ];
  }

  List<Widget> _identity(TextTheme text, TextStyle? muted) => [
    MmTile(
      title: 'Identité de BurkiBuy',
      icon: Icons.badge_outlined,
      children: [
        Text('Reçus, page « Aide et contact » et pages publiques. Un champ vide n’y paraît pas.', style: muted),
        MmTextField(label: 'Nom', controller: _idName, showLabelAbove: true),
        MmTextField(label: 'Téléphone', controller: _idPhone, keyboardType: TextInputType.phone, showLabelAbove: true),
        MmTextField(
          label: 'E-mail',
          controller: _idEmail,
          keyboardType: TextInputType.emailAddress,
          showLabelAbove: true,
        ),
        MmTextField(label: 'Adresse', controller: _idAddress, showLabelAbove: true),
        MmTextField(label: 'Ville', controller: _idCity, showLabelAbove: true),
        MmTextField(key: const ValueKey('rccm'), label: 'RCCM', controller: _idRccm, showLabelAbove: true),
        MmTextField(label: 'IFU', controller: _idIfu, showLabelAbove: true),
        MmTextField(label: 'Mention en bas des reçus', controller: _idFooter, maxLines: 2, showLabelAbove: true),
        _switch('WhatsApp de la boutique repris sur les reçus', _idWhatsapp, (v) => setState(() => _idWhatsapp = v)),
      ],
    ),
    const SizedBox(height: MmSpace.s3),
  ];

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
              if (widget.section == SettingsSection.orders) ...[
                ..._deliveryAndReturns(text, muted),
                const SizedBox(height: MmSpace.s3),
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
                      key: const ValueKey('pickup-place'),
                      label: 'Lieu de retrait (montré au client)',
                      hint: 'Ex. Boutique BurkiBuy, Gounghin',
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
              ],
              if (widget.section == SettingsSection.shop) ...[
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
                      label: 'Afficher « N vendus » à partir de (0 : toujours)',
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
                    SwitchListTile(
                      key: const ValueKey('promo-blink'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Faire clignoter « Promo »'),
                      value: _blink,
                      activeTrackColor: MmColors.success,
                      onChanged: (v) => setState(() => _blink = v),
                    ),
                    SwitchListTile(
                      key: const ValueKey('image-download'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Téléchargement des images d’un article'),
                      subtitle: const Text('Avec le nom BurkiBuy et celui de la boutique'),
                      value: _download,
                      activeTrackColor: MmColors.success,
                      onChanged: (v) => setState(() => _download = v),
                    ),
                  ],
                ),
              ],
              if (widget.section == SettingsSection.texts) ..._texts(text, muted),
              if (widget.section == SettingsSection.catalog) ..._catalog(text, muted),
              if (widget.section == SettingsSection.identity) ...[
                ..._identity(text, muted),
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
              ],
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
  const _CityFeeSheet({required this.cities, this.title = 'Frais d’une ville', this.valueLabel = 'Frais (FCFA)'});

  final List<String> cities;
  final String title;
  final String valueLabel;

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
          Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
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
            decoration: InputDecoration(labelText: widget.valueLabel),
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
