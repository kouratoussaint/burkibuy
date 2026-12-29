import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../payments/payment_logos.dart' show MobileMoneyLogo;

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/order_parts.dart';
import '../seller_money.dart';
import '../shops.dart';
import 'badge_page.dart' show DocumentRow;
import 'seller_payouts_page.dart';
import 'shop_widgets.dart';

/// Demande de retrait (maquettes V3-M-PremierVersement puis V3-M-DemanderVersement).
class PayoutRequestPage extends ConsumerWidget {
  const PayoutRequestPage({super.key});

  static const route = '/ma-boutique/retrait';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final money = ref.watch(sellerMoneyProvider);
    final shop = ref.watch(myShopProvider);
    if (money.value case final m? when shop.value != null) {
      return m.identityNeeded ? _Identity(shopId: shop.value!.id) : _Request(money: m);
    }
    final failed = money.hasError || shop.hasError || (shop.hasValue && shop.value == null);
    return Scaffold(
      appBar: AppBar(title: const Text('Demande de retrait')),
      body: failed
          ? MmErrorState(
              message: mmErrorMessage(money.error ?? shop.error ?? '', 'Chargement impossible.'),
              onRetry: () => ref
                ..invalidate(sellerMoneyProvider)
                ..invalidate(myShopProvider),
            )
          : const MmListSkeleton(rows: 3, thumbnail: false),
    );
  }
}

/// Pièce d'identité, une seule fois (B19).
class _Identity extends ConsumerStatefulWidget {
  const _Identity({required this.shopId});

  final String shopId;

  @override
  ConsumerState<_Identity> createState() => _IdentityState();
}

class _IdentityState extends ConsumerState<_Identity> {
  final _photos = <ShopDocument, PickedPhoto>{};
  bool _busy = false;
  String? _error;

  Future<void> _pick(ShopDocument d, String title) async {
    final p = await pickShopPhoto(context, ref, title);
    if (p != null && mounted) setState(() => _photos[d] = p);
  }

  Future<void> _send() async {
    final front = _photos[ShopDocument.idFront];
    final back = _photos[ShopDocument.idBack];
    if (front == null || back == null) return setState(() => _error = 'Ajoutez le recto et le verso.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sellerMoneyRepositoryProvider).saveIdentity(widget.shopId, front, back);
      ref.invalidate(sellerMoneyProvider);
    } catch (e) {
      if (mounted) setState(() => _error = mmErrorMessage(e, 'Envoi impossible. Réessayez.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget doc(ShopDocument d, String title) =>
        DocumentRow(document: d, title: title, photo: _photos[d], onTap: _busy ? null : () => _pick(d, title));
    return Scaffold(
      appBar: AppBar(title: const Text('Votre premier retrait')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.tile)),
              child: const Row(
                children: [
                  Icon(Icons.verified_outlined, size: 44, color: MmColors.highlight),
                  SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Une seule fois',
                          style: TextStyle(
                            fontFamily: MmFonts.heading,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: MmColors.highlight,
                          ),
                        ),
                        Text(
                          'Votre pièce d’identité protège votre argent.',
                          style: TextStyle(color: MmColors.onPrimary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            MmTile(
              title: 'Votre pièce d’identité',
              icon: Icons.person_outline,
              children: [doc(ShopDocument.idFront, 'Recto'), doc(ShopDocument.idBack, 'Verso')],
            ),
            const ShopNote(
              icon: Icons.lock_outline,
              text:
                  'BurkiBuy la contrôle avant d’envoyer l’argent. Seules les personnes chargées du contrôle peuvent '
                  'l’ouvrir. Elle est effacée à la fermeture de votre boutique.',
            ),
            if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
          ],
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          MmButton(key: const ValueKey('identity-send'), label: 'Continuer', loading: _busy, onPressed: _send),
        ],
      ),
    );
  }
}

class _Request extends ConsumerStatefulWidget {
  const _Request({required this.money});

  final SellerMoney money;

  @override
  ConsumerState<_Request> createState() => _RequestState();
}

class _RequestState extends ConsumerState<_Request> {
  late final _amount = TextEditingController(text: mmAmount(widget.money.availableFcfa));
  late final Map<String, PayoutAccount> _accounts = {for (final a in widget.money.accounts) a.method: a};
  late String? _method = widget.money.accounts.firstOrNull?.method;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  int get _value => int.tryParse(_amount.text.replaceAll(RegExp(r'\D'), '')) ?? 0;

  Future<void> _edit(String method) async {
    final a = await showModalBottomSheet<PayoutAccount>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _AccountSheet(method: method, account: _accounts[method]),
    );
    if (a != null && mounted) {
      setState(() {
        _accounts[method] = a;
        _method = method;
      });
    }
  }

  Future<void> _send() async {
    final m = widget.money;
    final account = _accounts[_method];
    if (_value < m.minAmountFcfa || _value > m.availableFcfa) {
      return setState(() => _error = 'Demandez entre ${mmF(m.minAmountFcfa)} et ${mmF(m.availableFcfa)}.');
    }
    if (account == null) return setState(() => _error = 'Ajoutez le numéro où recevoir l’argent.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(sellerMoneyRepositoryProvider)
          .request(amountFcfa: _value, method: account.method, phone: account.phone, holder: account.holder);
      if (!mounted) return;
      MmToast.show(context, 'Demande envoyée.', kind: MmBannerKind.success);
      context.pushReplacement(SellerPayoutsPage.route);
    } catch (e) {
      if (mounted) setState(() => _error = mmErrorMessage(e, 'Envoi impossible. Réessayez.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.money;
    return Scaffold(
      appBar: AppBar(title: const Text('Demande de retrait')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            MmTile(
              title: 'Montant',
              icon: Icons.account_balance_wallet_outlined,
              children: [
                MmTextField(
                  key: const ValueKey('payout-amount'),
                  label: 'Montant demandé',
                  controller: _amount,
                  hint: '',
                  showLabelAbove: true,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() => _error = null),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Entre ${mmF(m.minAmountFcfa)} et ${mmF(m.availableFcfa)}',
                        style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('payout-all'),
                      onPressed: () => setState(() => _amount.text = mmAmount(m.availableFcfa)),
                      child: const Text('Tout demander', style: TextStyle(decoration: TextDecoration.underline)),
                    ),
                  ],
                ),
              ],
            ),
            MmTile(
              title: 'Recevoir sur',
              icon: Icons.phone_android,
              children: [
                for (final method in const ['orange_money', 'moov_money'])
                  _AccountRow(
                    method: method,
                    account: _accounts[method],
                    selected: _method == method && _accounts[method] != null,
                    onSelect: () => _accounts[method] == null ? _edit(method) : setState(() => _method = method),
                    onEdit: () => _edit(method),
                  ),
              ],
            ),
            MmTile(
              children: [
                AmountLine('Montant demandé', _value),
                const Row(
                  children: [
                    Expanded(
                      child: Text('Frais de l’opérateur', style: TextStyle(color: MmColors.inkMuted)),
                    ),
                    Text('À votre charge', style: TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
                const Divider(height: 1, color: MmColors.border),
                Row(
                  children: [
                    const Icon(Icons.schedule, size: 20, color: MmColors.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Envoyé en ${m.delayHours} h au plus',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const ShopNote(
              icon: Icons.warning_amber_rounded,
              text: 'Vérifiez le numéro : l’argent y est envoyé directement.',
            ),
          ],
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          if (_error != null) ...[MmBanner(kind: MmBannerKind.error, message: _error!), const SizedBox(height: 10)],
          MmButton(key: const ValueKey('payout-send'), label: 'Envoyer la demande', loading: _busy, onPressed: _send),
        ],
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.method,
    required this.account,
    required this.selected,
    required this.onSelect,
    required this.onEdit,
  });

  final String method;
  final PayoutAccount? account;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final a = account;
    final name = moneyMethodLabel(method);
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? MmColors.iconTint : MmColors.tile,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MmRadius.lg),
          side: BorderSide(color: selected ? MmColors.primary : MmColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('account-$method'),
          onTap: onSelect,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
            child: Row(
              children: [
                Icon(
                  selected ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: selected ? MmColors.primary : MmColors.inkMuted,
                ),
                const SizedBox(width: 10),
                MobileMoneyLogo(code: method, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a == null ? name : '$name, ${localPhone(a.phone)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        a == null ? 'Ajouter un numéro' : 'Au nom de ${a.holder}',
                        style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                      ),
                    ],
                  ),
                ),
                if (a != null)
                  IconButton(
                    key: ValueKey('edit-$method'),
                    tooltip: 'Changer le numéro $name',
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 20, color: MmColors.inkMuted),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Numéro et nom du compte mobile money.
class _AccountSheet extends StatefulWidget {
  const _AccountSheet({required this.method, this.account});

  final String method;
  final PayoutAccount? account;

  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  late final _phone = TextEditingController(text: widget.account == null ? '' : localPhone(widget.account!.phone));
  late final _holder = TextEditingController(text: widget.account?.holder ?? '');
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _holder.dispose();
    super.dispose();
  }

  void _save() {
    var digits = _phone.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 11 && digits.startsWith('226')) digits = digits.substring(3);
    final holder = _holder.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (digits.length != 8) return setState(() => _error = 'Numéro invalide : 8 chiffres attendus.');
    if (holder.length < 2) return setState(() => _error = 'Indiquez le nom du compte.');
    Navigator.pop<PayoutAccount>(context, (method: widget.method, phone: '+226$digits', holder: holder));
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            spacing: 10,
            children: [
              MobileMoneyLogo(code: widget.method, size: 36),
              Text(moneyMethodLabel(widget.method), style: Theme.of(context).textTheme.titleLarge),
            ],
          ),
          MmTextField(
            key: const ValueKey('account-phone'),
            label: 'Numéro',
            hint: '70 00 00 00',
            controller: _phone,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumberNational],
            showLabelAbove: true,
          ),
          MmTextField(
            key: const ValueKey('account-holder'),
            label: 'Nom du compte',
            hint: 'Le même que sur votre pièce d’identité',
            controller: _holder,
            showLabelAbove: true,
          ),
          if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
          MmButton(key: const ValueKey('account-save'), label: 'Valider', onPressed: _save),
        ],
      ),
    ),
  );
}
