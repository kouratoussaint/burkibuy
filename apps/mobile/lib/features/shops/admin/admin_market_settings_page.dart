import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_setting_row.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../shops.dart';
import 'market_admin.dart';
import 'market_widgets.dart';

/// Réglages de la place de marché (maquette V1-A-ReglagesPlaceDeMarche) : les mêmes options que sur le Web (B21).
class AdminMarketSettingsPage extends ConsumerWidget {
  const AdminMarketSettingsPage({super.key});

  static const route = '/admin/place-de-marche';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('settings.manage')) {
      return const MarketGate(title: 'Place de marché', right: 'Paramètres', allowed: false, child: SizedBox.shrink());
    }
    final settings = ref.watch(marketSettingsProvider);
    return switch (settings) {
      AsyncValue(value: final v?) => _Form(initial: v, canRate: perms.contains('shops.commission')),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(title: const Text('Place de marché')),
        body: MmErrorState(
          message: mmErrorMessage(error, 'Chargement impossible.'),
          onRetry: () => ref.invalidate(marketSettingsProvider),
        ),
      ),
      _ => Scaffold(
        appBar: AppBar(title: const Text('Place de marché')),
        body: const MmListSkeleton(rows: 5, thumbnail: false),
      ),
    };
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.initial, required this.canRate});

  final MarketSettings initial;
  final bool canRate;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final Map<String, bool> _on = {for (final k in MarketSettings.switches.keys) k: widget.initial.isOn(k)};
  late final Map<String, TextEditingController> _numbers = {
    for (final k in MarketSettings.numbers.keys) k: TextEditingController(text: '${widget.initial.number(k)}'),
  };
  final _rate = TextEditingController();

  /// Dernier taux enregistré : le taux n'est envoyé que s'il a changé.
  String _savedRate = '';
  late final List<String> _words = [...widget.initial.words];
  final _word = TextEditingController();
  late final _invitation = TextEditingController(text: widget.initial.invitation);
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final rate = widget.initial.rate;
    if (rate != null) _savedRate = rateLabel(rate).replaceAll(' %', '');
    _rate.text = _savedRate;
  }

  @override
  void dispose() {
    for (final c in _numbers.values) {
      c.dispose();
    }
    _rate.dispose();
    _word.dispose();
    _invitation.dispose();
    super.dispose();
  }

  void _addWord() {
    final w = _word.text.trim();
    if (w.isNotEmpty && !_words.any((x) => x.toLowerCase() == w.toLowerCase())) _words.add(w);
    setState(_word.clear);
  }

  Future<void> _save() async {
    final values = <String, dynamic>{..._on};
    for (final MapEntry(:key, value: (label, _, min, max)) in MarketSettings.numbers.entries) {
      final v = int.tryParse(_numbers[key]!.text.trim());
      if (v == null || v < min || v > max) return setState(() => _error = '$label : un nombre entre $min et $max.');
      values[key] = v;
    }
    final rateChanged = widget.canRate && _rate.text.trim() != _savedRate;
    final rate = parseRate(_rate.text);
    if (rateChanged && rate == null) {
      return setState(() => _error = 'Commission générale : un taux entre 0 et 100, avec deux décimales au plus.');
    }
    // Un mot tapé mais pas encore ajouté compte aussi.
    if (_word.text.trim().isNotEmpty) _addWord();
    values[MarketSettings.blockedWords] = _words;
    values[MarketSettings.invitationMessage] = _invitation.text.trim();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(marketAdminRepositoryProvider);
      await repo.saveSettings(values);
      if (rateChanged) await repo.setCommission(rate);
      _savedRate = _rate.text.trim();
      if (!mounted) return;
      ref
        ..invalidate(marketplaceInfoProvider)
        ..invalidate(adminShopProvider);
      MmToast.show(context, 'Réglages enregistrés.', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _switch(String key, String label, [String? hint]) => MmSettingSwitch(
    key: ValueKey(key),
    label: label,
    hint: hint,
    value: _on[key]!,
    onChanged: (v) => setState(() => _on[key] = v),
  );

  Widget _number(String key, String label, {String? hint, String? unit, bool enabled = true}) => MmSettingRow(
    label: label,
    hint: hint,
    enabled: enabled,
    child: MmNumberField(key: ValueKey(key), controller: _numbers[key]!, unit: unit, label: label),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Place de marché')),
    // Colonne entière : aucun champ n'est perdu en faisant défiler.
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.tile)),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Commission générale',
                        style: TextStyle(
                          fontFamily: MmFonts.heading,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: MmColors.onPrimary,
                        ),
                      ),
                      Text(
                        widget.canRate
                            ? 'Un taux propre se règle dans la fiche du vendeur.'
                            : 'Demande le droit « Régler la commission ».',
                        style: const TextStyle(fontSize: 13, color: MmColors.onPrimary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 74,
                  child: Semantics(
                    label: 'Commission générale en pourcentage',
                    child: TextField(
                      key: const ValueKey('general-rate'),
                      controller: _rate,
                      enabled: widget.canRate,
                      textAlign: TextAlign.right,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: MmColors.ink),
                      decoration: const InputDecoration(filled: true, fillColor: Colors.white, isDense: true),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  '%',
                  style: TextStyle(
                    fontFamily: MmFonts.heading,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: MmColors.highlight,
                  ),
                ),
              ],
            ),
          ),
          MmTile(
            title: 'Vendeurs',
            icon: Icons.storefront_outlined,
            children: [
              _switch(
                'marketplace.open_enabled',
                'Ouverture de nouvelles boutiques',
                'Coupée : les boutiques ouvertes continuent',
              ),
              const MmSettingDivider(),
              _switch('marketplace.badge_enabled', 'Demandes de badge'),
              const MmSettingDivider(),
              _switch('marketplace.pickup_enabled', 'Retrait chez le vendeur', 'Le vendeur choisit de le proposer'),
              const MmSettingDivider(),
              _number('marketplace.return_days_max', 'Délai de retour le plus long', unit: 'jours'),
            ],
          ),
          MmTile(
            title: 'Retours',
            icon: Icons.assignment_return_outlined,
            children: [
              _number('returns.seller_hours', 'Le vendeur répond en', hint: 'Ensuite, BurkiBuy décide', unit: 'h'),
              const MmSettingDivider(),
              _number('returns.remind_hours', 'Rappel au vendeur', hint: 'Avant la fin du délai', unit: 'h'),
              const MmSettingDivider(),
              _number('returns.contest_days', 'Contester un refus', hint: '0 : jamais', unit: 'jours'),
              const MmSettingDivider(),
              _switch('returns.client_pays', 'Transport payé par le client', 'Affiché au client et au vendeur'),
            ],
          ),
          MmTile(
            title: 'Articles des vendeurs',
            icon: Icons.checkroom_outlined,
            children: [
              _number('marketplace.max_products', 'Articles par boutique', hint: '0 : sans limite'),
              const MmSettingDivider(),
              _number('marketplace.max_photos', 'Photos par article'),
              const MmSettingDivider(),
              _switch(
                'marketplace.staff_edits_products',
                'L’équipe modifie leurs articles',
                'Coupé : elle peut seulement les retirer',
              ),
              const MmSettingDivider(),
              _switch('marketplace.review_replies', 'Ils répondent aux avis', 'Coupé : seule l’équipe BurkiBuy répond'),
              const MmSettingDivider(),
              _switch('marketplace.brand_proposals', 'Ils peuvent proposer une marque', 'Coupé : choix dans la liste'),
              const MmSettingDivider(),
              _switch('marketplace.brand_auto', 'Accepter les marques sans les vérifier'),
              const MmSettingDivider(),
              _number('marketplace.brand_pending_max', 'Marques en attente par boutique'),
              const MmSettingDivider(),
              _switch('site.empty_types', 'Montrer sur le site les types sans article'),
              const MmSettingDivider(),
              const Text('Mots refusés', style: TextStyle(fontWeight: FontWeight.w600)),
              const MmSettingNote('Un article qui contient un de ces mots ne peut pas être mis en vente.'),
              if (_words.isNotEmpty)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final w in _words)
                      InputChip(
                        label: Text(w),
                        deleteButtonTooltipMessage: 'Retirer « $w »',
                        onDeleted: () => setState(() => _words.remove(w)),
                      ),
                  ],
                ),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('blocked-word'),
                      controller: _word,
                      maxLength: 100,
                      decoration: const InputDecoration(hintText: 'Nouveau mot', counterText: ''),
                      onSubmitted: (_) => _addWord(),
                    ),
                  ),
                  MmButton(label: 'Ajouter', variant: MmButtonVariant.secondary, expand: false, onPressed: _addWord),
                ],
              ),
            ],
          ),
          MmTile(
            title: 'Signalements et documents',
            icon: Icons.outlined_flag,
            children: [
              _switch('marketplace.reports_enabled', 'Signalements par les clients'),
              const MmSettingDivider(),
              _number(
                'marketplace.reports_daily_max',
                'Par client et par jour',
                enabled: _on['marketplace.reports_enabled']!,
              ),
              const MmSettingDivider(),
              _number('marketplace.document_minutes', 'Lecture d’une pièce ouverte', unit: 'min'),
            ],
          ),
          MmTile(
            title: 'Équipe',
            icon: Icons.people_outline,
            children: [
              _number('team.invitation_days', 'Durée d’une invitation', unit: 'jours'),
              const MmSettingDivider(),
              _switch(
                'team.invitation_email',
                'Envoyer l’invitation par e-mail',
                'Coupé : à prévenir par WhatsApp ou en copiant le message',
              ),
              const MmSettingDivider(),
              const Text('Message à la personne invitée', style: TextStyle(fontWeight: FontWeight.w600)),
              TextField(
                key: const ValueKey('team.invitation_message'),
                controller: _invitation,
                minLines: 3,
                maxLines: 6,
                maxLength: 500,
                decoration: const InputDecoration(hintText: 'Vide : le texte de départ'),
              ),
              const MmSettingNote(
                '{{roles}}, {{email}} et {{date}} sont remplacés par ses rôles, son adresse et la date limite.',
              ),
            ],
          ),
        ],
      ),
    ),
    bottomNavigationBar: MmActionBar(
      children: [
        if (_error != null) ...[MmBanner(kind: MmBannerKind.error, message: _error!), const SizedBox(height: 10)],
        MmButton(key: const ValueKey('market-save'), label: 'Enregistrer', loading: _busy, onPressed: _save),
      ],
    ),
  );
}
