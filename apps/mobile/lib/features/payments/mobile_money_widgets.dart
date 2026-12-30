import '../profile/presentation/profile_providers.dart' show shoppingPreferencesProvider;
import '../catalog/presentation/shop/shop_providers.dart' show shopDisplay;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import '../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import 'mobile_money.dart';
import 'payment_logos.dart';

/// Paiement mobile par capture, côté client (lot 10.5, maquette V2-Confirmation).

/// Prise de la capture (remplaçable dans les tests).
typedef PickedProof = ({Uint8List bytes, String extension});
final proofPickerProvider = Provider<Future<PickedProof?> Function({required bool camera})>(
  (ref) => ({required camera}) async {
    final f = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (f == null) return null;
    return (bytes: await f.readAsBytes(), extension: f.name.split('.').last);
  },
);

Color mobileMoneyColor(String code) => code == 'orange_money' ? MmColors.primary : const Color(0xFF0057B8);

String _fcfa(int v) => '${mmAmount(v)}\u00A0F';

String _amount(int v) => _fcfa(v);

/// Bloc « Payer par mobile money » : une carte par moyen activé, avec le numéro à copier, le code à composer et
/// l'envoi de la capture. Rien si la boutique n'a activé aucun moyen ou s'il ne reste rien à payer.
class MobileMoneyPayment extends ConsumerWidget {
  const MobileMoneyPayment({
    super.key,
    required this.orderId,
    required this.amountFcfa,
    required this.orderNumber,
    this.courierFcfa = 0,
    this.wholeOrder = false,
    this.partIds,
    this.title,
    this.subtitle,
  });

  final String orderId;
  final int amountFcfa;
  final String orderNumber;

  /// Livraison à payer en espèces au livreur, hors de ce paiement.
  final int courierFcfa;

  /// Un seul paiement pour plusieurs vendeurs de la commande.
  final bool wholeOrder;

  /// Parties payées par cette capture commune (celles payées à la commande) ; l'équipe choisit en vérifiant.
  final List<String>? partIds;

  /// « Payer Awa Mode » : une partie précise (maquette P-Capture, 29/12/2026).
  final String? title;
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final methods = (ref.watch(mobileMoneyMethodsProvider).value ?? const []).where((m) => m.enabled).toList();
    if (methods.isEmpty || amountFcfa <= 0) return const SizedBox.shrink();
    // Envoi des captures réglé dans la console (Paramètres › Paiements, lot F2).
    final proofs = shopDisplay(ref).proofsEnabled;
    return Container(
      key: const ValueKey('mobile-money'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text(
            title ?? 'Payer maintenant par mobile money',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontFamily: MmFonts.heading),
          ),
          Text(
            subtitle ?? 'Ou payez à la réception. Montant à payer : ${_amount(amountFcfa)}.',
            style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
          ),
          if (courierFcfa > 0)
            Text(
              'Livraison non comprise : ${_amount(courierFcfa)} en espèces au livreur, à la réception.',
              key: const ValueKey('courier-apart'),
              style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
            ),
          for (final m in methods) _MethodCard(method: m, amountFcfa: amountFcfa, proofs: proofs),
          if (proofs) ...[
            FilledButton.icon(
              key: const ValueKey('send-proof'),
              style: FilledButton.styleFrom(
                backgroundColor: MmColors.primary,
                foregroundColor: MmColors.onPrimary,
                minimumSize: const Size.fromHeight(48),
              ),
              icon: const Icon(Icons.receipt_long),
              label: const Text('J\'ai payé : envoyer la capture', style: TextStyle(fontWeight: FontWeight.w700)),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                backgroundColor: MmColors.tile,
                builder: (_) => ProofSheet(
                  orderId: orderId,
                  methods: methods,
                  amountFcfa: amountFcfa,
                  wholeOrder: wholeOrder,
                  partIds: partIds,
                ),
              ),
            ),
            const Text(
              'BurkiBuy vérifie la capture et vous envoie le reçu. Ne communiquez jamais votre code secret.',
              style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
            ),
          ] else
            const Text(
              'BurkiBuy vérifie votre paiement et vous envoie le reçu. Ne communiquez jamais votre code secret.',
              style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
            ),
        ],
      ),
    );
  }
}

class _MethodCard extends ConsumerWidget {
  const _MethodCard({required this.method, required this.amountFcfa, this.proofs = true});

  final MobileMoneyMethod method;
  final int amountFcfa;
  final bool proofs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = mobileMoneyColor(method.code);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: MmColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              MobileMoneyLogo(code: method.code, size: 44, full: true),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(method.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (method.holder != null)
                      Text(
                        'au nom de ${method.holder}',
                        style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                      ),
                  ],
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  method.localNumber,
                  style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 20, fontWeight: FontWeight.w700),
                ),
              ),
              TextButton.icon(
                key: ValueKey('copy-${method.code}'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: method.localNumber.replaceAll(' ', '')));
                  if (context.mounted) MmToast.show(context, 'Numéro copié.', kind: MmBannerKind.success);
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('Copier'),
              ),
            ],
          ),
          if (method.dialCode(amountFcfa) case final code?)
            FilledButton.icon(
              key: ValueKey('dial-${method.code}'),
              style: FilledButton.styleFrom(
                backgroundColor: color,
                foregroundColor: MmColors.onPrimary,
                minimumSize: const Size.fromHeight(48),
              ),
              icon: const Icon(Icons.phone_forwarded),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Payer ${_amount(amountFcfa)} avec ${method.label}',
                  maxLines: 1,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              onPressed: () async {
                final ok = await ref.read(externalLinkLauncherProvider)(Uri(scheme: 'tel', path: code));
                if (!ok && context.mounted) {
                  MmToast.show(context, 'Composez $code depuis votre téléphone.', kind: MmBannerKind.warning);
                }
              },
            ),
          if (method.dialCode(amountFcfa) case final code?)
            SelectableText('Code : $code', style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
          Text(
            'Le code compose le transfert vers le ${method.localNumber} : vérifiez le nom ${method.holder ?? ''} '
            'affiché, validez avec votre code secret${proofs ? ', puis envoyez la capture' : ''}.',
            style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
          ),
        ],
      ),
    );
  }
}

/// Envoi de la capture : moyen utilisé, montant payé, photo ou image de la galerie, aperçu.
class ProofSheet extends ConsumerStatefulWidget {
  const ProofSheet({
    super.key,
    required this.orderId,
    required this.methods,
    required this.amountFcfa,
    this.wholeOrder = false,
    this.partIds,
    this.onSend,
  });

  final String orderId;

  /// Autre envoi que celui d'une commande (somme due par un vendeur, lot V3).
  final Future<void> Function(String method, int amountFcfa, PickedProof image)? onSend;
  final List<MobileMoneyMethod> methods;
  final int amountFcfa;
  final bool wholeOrder;
  final List<String>? partIds;

  @override
  ConsumerState<ProofSheet> createState() => _ProofSheetState();
}

class _ProofSheetState extends ConsumerState<ProofSheet> {
  // Moyen préféré du client d'abord (lot 5).
  late String _method =
      widget.methods.where((m) => m.code == ref.read(shoppingPreferencesProvider).value?.payment).firstOrNull?.code ??
      widget.methods.first.code;
  late final _amount = TextEditingController(text: '${widget.amountFcfa}');
  PickedProof? _image;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pick({required bool camera}) async {
    try {
      final p = await ref.read(proofPickerProvider)(camera: camera);
      if (p != null) setState(() => _image = p);
    } catch (_) {
      setState(() => _error = camera ? 'Appareil photo indisponible.' : 'Galerie indisponible.');
    }
  }

  Future<void> _send() async {
    final amount = int.tryParse(_amount.text.replaceAll(RegExp(r'[^0-9]'), ''));
    if (amount == null || amount <= 0) return setState(() => _error = 'Indiquez le montant payé.');
    if (amount > widget.amountFcfa) {
      return setState(() => _error = 'Le montant dépasse le reste à payer (${_fcfa(widget.amountFcfa)}).');
    }
    if (_image == null) return setState(() => _error = 'Ajoutez la capture de la transaction.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.onSend case final send?) {
        await send(_method, amount, _image!);
      } else {
        await ref
            .read(mobileMoneyRepositoryProvider)
            .submit(
              orderId: widget.orderId,
              method: _method,
              amountFcfa: amount,
              bytes: _image!.bytes,
              extension: _image!.extension,
              wholeOrder: widget.wholeOrder,
              partIds: widget.partIds,
            );
        ref.invalidate(paymentProofsProvider(widget.orderId));
      }
      if (!mounted) return;
      Navigator.pop(context);
      MmToast.show(context, 'Capture envoyée. BurkiBuy la vérifie.', kind: MmBannerKind.success);
    } catch (e) {
      setState(() => _error = mmErrorMessage(e, 'Envoi impossible. Réessayez.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text('Envoyer la capture', style: Theme.of(context).textTheme.titleLarge),
          if (widget.methods.length > 1)
            SegmentedButton<String>(
              segments: [for (final m in widget.methods) ButtonSegment(value: m.code, label: Text(m.label))],
              selected: {_method},
              onSelectionChanged: (s) => setState(() => _method = s.first),
            ),
          TextField(
            key: const ValueKey('proof-amount'),
            controller: _amount,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Montant payé',
              suffixText: 'FCFA',
              border: OutlineInputBorder(),
            ),
          ),
          if (_image != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(_image!.bytes, height: 220, fit: BoxFit.contain),
            ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('proof-camera'),
                  onPressed: _busy ? null : () => _pick(camera: true),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Prendre une photo'),
                ),
              ),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('proof-gallery'),
                  onPressed: _busy ? null : () => _pick(camera: false),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Choisir une image'),
                ),
              ),
            ],
          ),
          if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
          FilledButton(
            key: const ValueKey('proof-send'),
            style: FilledButton.styleFrom(
              backgroundColor: MmColors.primary,
              foregroundColor: MmColors.onPrimary,
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: _busy ? null : _send,
            child: _busy
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Envoyer la capture', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    ),
  );
}

/// Captures envoyées pour une commande, avec leur état.
class PaymentProofsList extends ConsumerWidget {
  const PaymentProofsList({super.key, required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final proofs = ref.watch(paymentProofsProvider(orderId)).value ?? const <PaymentProof>[];
    if (proofs.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          const Text('Captures envoyées', style: TextStyle(fontWeight: FontWeight.w700)),
          for (final p in proofs)
            Row(
              children: [
                MobileMoneyLogo(code: p.method, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${_amount(p.amountFcfa)} · ${p.method == 'orange_money' ? 'Orange Money' : 'Moov Money'}'),
                      if (p.rejectReason != null)
                        Text(
                          'Motif : ${p.rejectReason}',
                          style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                        ),
                    ],
                  ),
                ),
                MmStatusPill(
                  label: switch (p.status) {
                    'validated' => 'Validée',
                    'rejected' => 'Refusée',
                    _ => 'En vérification',
                  },
                  kind: switch (p.status) {
                    'validated' => MmPillKind.ok,
                    'rejected' => MmPillKind.bad,
                    _ => MmPillKind.warn,
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }
}
