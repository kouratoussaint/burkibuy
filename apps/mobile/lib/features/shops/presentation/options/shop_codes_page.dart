import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/format/date_time.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_tabs.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../banners/banner_editor.dart' show pickMoment;
import '../../../orders/presentation/order_parts.dart' show mmF;
import '../../shop_options.dart';
import '../../shops.dart';
import 'option_parts.dart';

/// Codes de réduction (maquette L4-15) : payés par le vendeur, commission calculée sur le prix réduit.
class ShopCodesPage extends ConsumerWidget {
  const ShopCodesPage({super.key});

  static const route = '/ma-boutique/codes';

  void _open(BuildContext context, ShopCode? c) =>
      showOptionSheet<void>(context, c == null ? 'Nouveau code' : 'Code ${c.code}', (_) => _CodeForm(code: c));

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Codes de réduction')),
    body: OptionBody(
      value: ref.watch(shopCodesProvider),
      retry: () => ref.invalidate(shopCodesProvider),
      builder: (list) => Column(
        children: [
          Expanded(
            child: list.isEmpty
                ? const MmEmptyState(
                    icon: Icons.confirmation_number_outlined,
                    title: 'Aucun code',
                    message: 'Donnez un code à vos clients : ils l’entrent au moment de commander chez vous.',
                  )
                : MmTabList(children: [for (final c in list) _card(context, ref, c)]),
          ),
          BottomAction(
            key: const ValueKey('code-new'),
            label: 'Nouveau code',
            icon: Icons.add,
            onPressed: () => _open(context, null),
          ),
        ],
      ),
    ),
  );

  Widget _card(BuildContext context, WidgetRef ref, ShopCode c) {
    final uses =
        '${c.uses} utilisation${c.uses > 1 ? 's' : ''}'
        '${c.maxUses == null ? '' : ' sur ${c.maxUses}'}'
        '${c.endsAt == null ? '' : ', jusqu’au ${mmDateTime(c.endsAt!)}'}';
    final over = c.state == 'ended' || c.state == 'used';
    return MmPanel(
      children: [
        InkWell(
          key: ValueKey('code-${c.code}'),
          onTap: () => _open(context, c),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.code,
                      style: const TextStyle(
                        fontFamily: MmFonts.heading,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .5,
                      ),
                    ),
                    Text('${discountLabel(c.kind, c.value, mmF)}${c.minOrder > 0 ? ' dès ${mmF(c.minOrder)}' : ''}'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Copier ${c.code}',
                icon: const Icon(Icons.copy, size: 20),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: c.code));
                  if (context.mounted) MmToast.show(context, 'Code copié.', kind: MmBannerKind.success);
                },
              ),
              if (!over)
                Switch(
                  value: c.active,
                  activeTrackColor: MmColors.primary,
                  onChanged: (v) async {
                    await runOption(
                      context,
                      ref,
                      () => ref.read(shopOptionsRepositoryProvider).saveCode(_with(c, active: v)),
                      v ? '${c.code} est actif.' : '${c.code} est coupé.',
                    );
                    ref.invalidate(shopCodesProvider);
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(uses, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
            ),
            const SizedBox(width: 8),
            switch (c.state) {
              'active' => const MmStatusPill(label: 'Actif', kind: MmPillKind.ok),
              'off' => const MmStatusPill(label: 'Coupé', kind: MmPillKind.mute),
              'used' => const MmStatusPill(label: 'Tout utilisé', kind: MmPillKind.mute),
              'scheduled' => const MmStatusPill(label: 'À venir', kind: MmPillKind.info),
              _ => const MmStatusPill(label: 'Terminé', kind: MmPillKind.mute),
            },
          ],
        ),
      ],
    );
  }
}

ShopCode _with(ShopCode c, {bool? active}) => (
  id: c.id,
  code: c.code,
  kind: c.kind,
  value: c.value,
  minOrder: c.minOrder,
  maxUses: c.maxUses,
  oncePerCustomer: c.oncePerCustomer,
  endsAt: c.endsAt,
  active: active ?? c.active,
  state: c.state,
  uses: c.uses,
  discountFcfa: c.discountFcfa,
);

/// « FSSHOP-7K2P » : le nom de la boutique, puis quatre signes faciles à lire.
String suggestCode(String shop, [Random? random]) {
  final r = random ?? Random();
  const signs = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final base = shop.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  final tail = List.generate(4, (_) => signs[r.nextInt(signs.length)]).join();
  return '${base.length < 3 ? 'PROMO' : base.substring(0, min(base.length, 10))}-$tail';
}

class _CodeForm extends ConsumerStatefulWidget {
  const _CodeForm({required this.code});

  final ShopCode? code;

  @override
  ConsumerState<_CodeForm> createState() => _CodeFormState();
}

class _CodeFormState extends ConsumerState<_CodeForm> {
  late final ShopCode? c = widget.code;
  late final _code = TextEditingController(text: c?.code);
  late final _value = TextEditingController(text: '${c?.value ?? 10}');
  late final _min = TextEditingController(text: (c?.minOrder ?? 0) == 0 ? '' : '${c!.minOrder}');
  late final _uses = TextEditingController(text: c?.maxUses?.toString());
  late String _kind = c?.kind ?? 'percent';
  late bool _once = c?.oncePerCustomer ?? true;
  late DateTime? _end = c?.endsAt;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final x in [_code, _value, _min, _uses]) {
      x.dispose();
    }
    super.dispose();
  }

  int _n(TextEditingController x) => int.tryParse(x.text.replaceAll(RegExp(r'\s'), '')) ?? 0;

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(shopOptionsRepositoryProvider).saveCode((
        id: c?.id,
        code: _code.text.trim().toUpperCase(),
        kind: _kind,
        value: _n(_value),
        minOrder: _n(_min),
        maxUses: _n(_uses) == 0 ? null : _n(_uses),
        oncePerCustomer: _once,
        endsAt: _end,
        active: c?.active ?? true,
        state: '',
        uses: 0,
        discountFcfa: 0,
      ));
      ref
        ..invalidate(shopCodesProvider)
        ..invalidate(shopOptionsProvider);
      if (!mounted) return;
      MmToast.show(context, 'Code enregistré.', kind: MmBannerKind.success);
      Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = mmErrorMessage(e, 'Enregistrement impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget number(TextEditingController x, String key, String label, String suffix) => TextField(
      key: ValueKey(key),
      controller: x,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        floatingLabelBehavior: FloatingLabelBehavior.always,
      ),
      onChanged: (_) => setState(() {}),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        TextField(
          key: const ValueKey('code-name'),
          controller: _code,
          maxLength: 20,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9_-]'))],
          decoration: InputDecoration(
            labelText: 'Code',
            suffixIcon: TextButton(
              onPressed: () =>
                  setState(() => _code.text = suggestCode(ref.read(myShopProvider).value?.name ?? 'PROMO')),
              child: const Text('Proposer'),
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'percent', label: Text('En %')),
            ButtonSegment(value: 'amount', label: Text('En francs')),
          ],
          selected: {_kind},
          onSelectionChanged: (s) => setState(() => _kind = s.first),
        ),
        Row(
          spacing: 10,
          children: [
            Expanded(child: number(_value, 'code-value', 'Réduction', _kind == 'percent' ? '%' : 'F')),
            Expanded(child: number(_min, 'code-min', 'Dès un achat de', 'F')),
          ],
        ),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: InkWell(
                key: const ValueKey('code-end'),
                onTap: () async {
                  final d = await pickMoment(context, initial: _end);
                  if (d != null && mounted) setState(() => _end = d);
                },
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Fin'),
                  child: Text(_end == null ? 'Sans fin' : mmDateTimeShort(_end!).replaceFirst(' · ', ' à ')),
                ),
              ),
            ),
            Expanded(child: number(_uses, 'code-uses', 'Utilisations', 'au plus')),
          ],
        ),
        SwitchRow(label: 'Une fois par client', value: _once, onChanged: (v) => setState(() => _once = v)),
        const Text(
          'La réduction est à votre charge et la commission est calculée sur le prix réduit. Elle ne s’ajoute pas à une '
          'promotion : le client garde la plus forte des deux.',
          style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
        ),
        if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
        MmButton(
          key: const ValueKey('code-save'),
          label: c == null ? 'Créer le code' : 'Enregistrer',
          loading: _busy,
          onPressed: _code.text.trim().length >= 4 && _n(_value) > 0 ? _save : null,
        ),
      ],
    );
  }
}
