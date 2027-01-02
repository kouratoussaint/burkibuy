import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format/date_time.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_tabs.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import '../catalog/presentation/shop/product_page.dart' show ProductPage;
import '../catalog/presentation/shop/shop_providers.dart';
import '../catalog/presentation/shop/shop_widgets.dart';
import '../orders/presentation/order_parts.dart' show mmF;
import '../shops/presentation/options/option_parts.dart' show OptionBody;
import 'offers.dart';

const _muted = TextStyle(fontSize: 13, color: MmColors.inkMuted, height: 1.35);

/// « 02/01/2027 » : un bon vaut jusqu'à la fin de ce jour.
String _day(DateTime d) => mmDateTime(d).split(' ').first;

/// Un bon d'achat ; [onUse] le pose sur la commande en cours.
class VoucherCard extends StatelessWidget {
  const VoucherCard(this.v, {super.key, this.onUse, this.busy = false});

  final Voucher v;
  final VoidCallback? onUse;
  final bool busy;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF8DB),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: MmColors.brandYellow),
    ),
    child: Row(
      children: [
        const Icon(Icons.redeem_rounded, color: MmColors.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${mmF(v.amount)} offerts', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text('Dès ${mmF(v.min)} d’achat, jusqu’au ${_day(v.endsAt)}', style: _muted),
            ],
          ),
        ),
        if (onUse != null)
          FilledButton(
            key: ValueKey('voucher-${v.code}'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: busy ? null : onUse,
            child: const Text('Utiliser'),
          ),
      ],
    ),
  );
}

/// Compte › Mes bons et parrainage.
class OffersPage extends ConsumerWidget {
  const OffersPage({super.key});

  static const route = '/profil/offres';

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    backgroundColor: MmColors.surfaceMuted,
    appBar: AppBar(title: const Text('Bons et parrainage')),
    body: OptionBody(
      value: ref.watch(myOffersProvider),
      retry: () => ref.invalidate(myOffersProvider),
      builder: (o) => MmTabList(
        children: [
          MmPanel(
            title: 'Mes bons',
            children: [
              if (o.vouchers.isEmpty)
                const Text('Aucun bon pour le moment.', style: _muted)
              else ...[
                for (final v in o.vouchers) Padding(padding: const EdgeInsets.only(bottom: 8), child: VoucherCard(v)),
                const Text('Votre bon se pose sur la commande, dans le récapitulatif.', style: _muted),
              ],
            ],
          ),
          if (o.referral case final r?) _ReferralPanel(r),
          if (o.visits case final v?)
            MmPanel(
              title: 'Points de visite',
              children: [
                Text(
                  'Ouvrez l’application chaque jour : ${v.points} point${v.points > 1 ? 's' : ''} par visite, '
                  '${v.monthly} par mois au plus.',
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: v.monthly == 0 ? 0 : (v.month / v.monthly).clamp(0, 1),
                    minHeight: 10,
                    color: MmColors.primary,
                    backgroundColor: MmColors.iconTint,
                  ),
                ),
                const SizedBox(height: 6),
                Text('${v.month} sur ${v.monthly} ce mois-ci', style: _muted),
              ],
            ),
        ],
      ),
    ),
  );
}

class _ReferralPanel extends ConsumerStatefulWidget {
  const _ReferralPanel(this.r);

  final Referral r;

  @override
  ConsumerState<_ReferralPanel> createState() => _ReferralPanelState();
}

class _ReferralPanelState extends ConsumerState<_ReferralPanel> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _enter() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await ref.read(offersRepositoryProvider).useReferral(_code.text.trim());
      if (!mounted) return;
      if (ok) {
        ref.invalidate(myOffersProvider);
        MmToast.show(context, 'Code enregistré.', kind: MmBannerKind.success);
      } else {
        setState(() => _error = 'Code inconnu. Vérifiez-le avec votre proche.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = mmErrorMessage(e, 'Enregistrement impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    final gains = [
      if (r.referrer > 0) '${mmF(r.referrer)} pour vous',
      if (r.referred > 0) '${mmF(r.referred)} pour lui',
    ].join(' et ');
    return MmPanel(
      title: 'Parrainage',
      children: [
        Text(
          'Donnez votre code à un proche : $gains, en bons d’achat, après sa première commande livrée '
          'de ${mmF(r.min)} ou plus et la fin du délai de retour.',
          style: const TextStyle(height: 1.4),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
          decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Expanded(
                child: SelectableText(
                  r.code,
                  key: const ValueKey('referral-code'),
                  style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 22, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'Copier le code',
                icon: const Icon(Icons.copy_rounded, color: MmColors.primary),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: r.code));
                  MmToast.show(context, 'Code copié.', kind: MmBannerKind.success);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          key: const ValueKey('referral-share'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
          onPressed: () => SharePlus.instance.share(
            ShareParams(
              text:
                  'Achetez et vendez en toute sérénité sur BurkiBuy. Mon code de parrainage : ${r.code}\n'
                  'https://burkibuy.com/app/compte/offres?code=${r.code}',
            ),
          ),
          icon: const Icon(Icons.share_outlined, size: 20),
          label: const Text('Envoyer mon code'),
        ),
        const SizedBox(height: 12),
        Text(
          r.joined == 0
              ? 'Personne n’a encore utilisé votre code.'
              : '${r.joined} inscrit${r.joined > 1 ? 's' : ''}, ${r.rewarded} récompensé${r.rewarded > 1 ? 's' : ''}',
          style: _muted,
        ),
        if (r.entered) const Text('Vous avez utilisé le code d’un proche.', style: _muted),
        if (r.canEnter) ...[
          const Divider(height: 28),
          const Text('Un proche vous a donné son code ?', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('referral-enter'),
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(labelText: 'Son code', errorText: _error, errorMaxLines: 3),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: TextButton(
                  key: const ValueKey('referral-save'),
                  onPressed: _busy || _code.text.trim().length < 3 ? null : _enter,
                  child: const Text('Valider'),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Accueil : la vente de saison en cours, puis le bon qui se termine le plus tôt. Rien quand il n'y en a pas.
class HomeOffers extends ConsumerWidget {
  const HomeOffers({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final season = ref.watch(seasonNowProvider).value;
    final voucher = ref.watch(myOffersProvider).value?.vouchers.firstOrNull;
    Widget card({
      required Key key,
      required IconData icon,
      required String title,
      required String text,
      required Color color,
      required Color ink,
      required VoidCallback onTap,
    }) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: key,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(
              children: [
                Icon(icon, color: ink, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontFamily: MmFonts.heading,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: ink,
                        ),
                      ),
                      Text(text, style: TextStyle(fontSize: 13, color: ink)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: ink),
              ],
            ),
          ),
        ),
      ),
    );
    return Column(
      children: [
        if (season != null)
          card(
            key: const ValueKey('home-season'),
            icon: Icons.celebration_outlined,
            title: season.name,
            text: '${season.message.isEmpty ? 'Des prix baissés' : season.message}, jusqu’au ${_day(season.endsAt)}',
            color: MmColors.primary,
            ink: MmColors.highlight,
            onTap: () => context.push(SeasonPage.route),
          ),
        if (voucher != null)
          card(
            key: const ValueKey('home-voucher'),
            icon: Icons.redeem_rounded,
            title: '${mmF(voucher.amount)} offerts',
            text: 'Dès ${mmF(voucher.min)} d’achat, jusqu’au ${_day(voucher.endsAt)}',
            color: MmColors.highlight,
            ink: MmColors.ink,
            onTap: () => context.push(OffersPage.route),
          ),
      ],
    );
  }
}

/// Page de la vente de saison : compte à rebours jusqu'à sa vraie fin, articles en promotion.
class SeasonPage extends ConsumerWidget {
  const SeasonPage({super.key});

  static const route = '/vente-de-saison';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(seasonPageProvider);
    final catalog = ref.watch(shopCatalogProvider);
    final sale = page.value?.sale;
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(
        title: Text(
          sale?.name ?? 'Vente de saison',
          style: const TextStyle(
            fontFamily: MmFonts.heading,
            fontWeight: FontWeight.w600,
            fontSize: 19,
            color: MmColors.highlight,
          ),
        ),
        backgroundColor: MmColors.primary,
        surfaceTintColor: Colors.transparent,
        foregroundColor: MmColors.onPrimary,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      body: OptionBody(
        value: page,
        retry: () => ref.invalidate(seasonPageProvider),
        builder: (p) {
          final s = p.sale;
          final c = catalog.value;
          if (s == null) {
            return const MmEmptyState(
              icon: Icons.celebration_outlined,
              title: 'Aucune vente en ce moment',
              message: 'La prochaine s’affichera sur l’accueil.',
            );
          }
          if (c == null) return const Center(child: CircularProgressIndicator(color: MmColors.primary));
          final items = [for (final id in s.products) ?c.productById(id)];
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PromoCountdownStrip(endsAt: s.endsAt),
                    if (s.message.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                        child: Text(s.message, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                      ),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                sliver: SliverGrid.builder(
                  gridDelegate: ProductGridDelegate(scaler: MediaQuery.textScalerOf(context)),
                  itemCount: items.length,
                  itemBuilder: (_, i) =>
                      ProductCard(product: items[i], onTap: () => context.push(ProductPage.routeFor(items[i].id))),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Choix de la vente de saison dans une nouvelle promotion ; rien quand aucune n'est ouverte.
class SeasonPicker extends ConsumerWidget {
  const SeasonPicker({super.key, required this.value, required this.onChanged});

  final SeasonSale? value;
  final ValueChanged<SeasonSale?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(seasonsToJoinProvider).value ?? const <SeasonSale>[];
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Vente de saison', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(label: const Text('Aucune'), selected: value == null, onSelected: (_) => onChanged(null)),
            for (final s in list)
              ChoiceChip(
                key: ValueKey('season-${s.id}'),
                label: Text(s.name),
                selected: value?.id == s.id,
                onSelected: (_) => onChanged(s),
              ),
          ],
        ),
        if (value case final s?)
          Text('Du ${_day(s.startsAt)} au ${_day(s.endsAt)} : vos articles seront dans sa page.', style: _muted),
        const SizedBox(height: 14),
      ],
    );
  }
}
