import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../data/pricing_repository.dart' show fcfa;
import '../data/quote_repository.dart';

final quoteRepositoryProvider = Provider<QuoteRepository>((ref) => QuoteRepository(ref.watch(supabaseClientProvider)));

const sampleTariffMessage = 'Tarifs fictifs (grille d’essai) : ce prix sert aux tests et n’est pas un prix de vente.';

/// Détail d'un devis serveur : l'application affiche, le serveur calcule.
class QuoteBreakdown extends StatelessWidget {
  const QuoteBreakdown({super.key, required this.quote, this.showSample = true});

  final Quote quote;

  /// Avertissement « tarifs fictifs » (le panier l'affiche une seule fois, sous le total).
  final bool showSample;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    Widget row(String label, String value, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
    final q = quote;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (q.isSample && showSample) ...[
          const MmBanner(kind: MmBannerKind.warning, message: sampleTariffMessage),
          const SizedBox(height: MmSpace.s3),
        ],
        row('${q.quantity} article${q.quantity > 1 ? 's' : ''}', fcfa(q.articlesFcfa)),
        if (q.setupFcfa > 0) row('Préparation', fcfa(q.setupFcfa)),
        if (q.discountFcfa > 0) row('Remise quantité (−${_percent(q.discountPercent)} %)', '−${fcfa(q.discountFcfa)}'),
        if (q.minimumAdjustmentFcfa > 0) row('Complément au montant minimal', fcfa(q.minimumAdjustmentFcfa)),
        const Divider(height: MmSpace.s4),
        row('Total', fcfa(q.totalFcfa), style: text.titleMedium),
        if (q.quantity > 1) Text('soit environ ${fcfa(q.unitFcfa)} par article', style: muted),
        Text('Livraison calculée à la commande.', style: muted),
      ],
    );
  }

  static String _percent(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString().replaceAll('.', ',');
}

/// Sélecteur de quantité (− n +), borné.
class QuantityStepper extends StatelessWidget {
  const QuantityStepper({super.key, required this.value, required this.onChanged, this.min = 1, this.max = 9999});

  final int value;
  final ValueChanged<int>? onChanged;
  final int min;
  final int max;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Diminuer la quantité',
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: change == null || value <= min ? null : () => change(value - 1),
        ),
        SizedBox(
          width: 40,
          child: Text('$value', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
        ),
        IconButton(
          tooltip: 'Augmenter la quantité',
          icon: const Icon(Icons.add_circle_outline),
          onPressed: change == null || value >= max ? null : () => change(value + 1),
        ),
      ],
    );
  }
}

/// Prix estimé d'une création dans l'aperçu (lot 6.2) : calculé par le serveur sur le dernier
/// état synchronisé, pour la variante de la création et une quantité choisie.
class CreationPriceTile extends ConsumerStatefulWidget {
  const CreationPriceTile({
    super.key,
    required this.productId,
    required this.variantId,
    required this.creationId,
    this.beforeQuote,
    this.onAdd,
  });

  final String productId;
  final String variantId;
  final String creationId;

  /// Envoie la création au serveur avant le calcul (sauvegarde automatique).
  final Future<void> Function()? beforeQuote;

  /// « Ajouter au panier » avec la quantité choisie (enregistre une version de la création).
  final Future<void> Function(int quantity)? onAdd;

  @override
  ConsumerState<CreationPriceTile> createState() => _CreationPriceTileState();
}

class _CreationPriceTileState extends ConsumerState<CreationPriceTile> {
  int _quantity = 1;
  Future<Quote>? _quote;
  bool _adding = false;

  Future<void> _add() async {
    setState(() => _adding = true);
    try {
      await widget.onAdd!(_quantity);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _quote = _load();
  }

  Future<Quote> _load() async {
    await widget.beforeQuote?.call();
    return ref
        .read(quoteRepositoryProvider)
        .compute(
          productId: widget.productId,
          lines: [(variantId: widget.variantId, quantity: _quantity)],
          creationId: widget.creationId,
        );
  }

  void _setQuantity(int q) => setState(() {
    _quantity = q;
    _quote = _load();
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MmTile(
      title: 'Prix estimé',
      icon: Icons.sell_outlined,
      trailing: QuantityStepper(value: _quantity, onChanged: _setQuantity),
      children: [
        FutureBuilder<Quote>(
          future: _quote,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              // Texte fixe (pas d'animation) : le calcul attend la synchronisation de la création.
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: MmSpace.s3),
                child: Text('Calcul du prix…', style: text.bodyMedium?.copyWith(color: MmColors.inkMuted)),
              );
            }
            if (snap.hasError) {
              final e = snap.error;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MmBanner(
                    kind: MmBannerKind.info,
                    message: e is CatalogFailure
                        ? e.message
                        : 'Le prix s’affiche quand la création est synchronisée (connexion nécessaire).',
                  ),
                  TextButton(onPressed: () => setState(() => _quote = _load()), child: const Text('Réessayer')),
                ],
              );
            }
            return QuoteBreakdown(quote: snap.data!);
          },
        ),
        if (widget.onAdd != null) ...[
          const SizedBox(height: MmSpace.s3),
          MmButton(
            label: 'Ajouter au panier',
            icon: Icons.shopping_bag_outlined,
            loading: _adding,
            onPressed: _adding ? null : _add,
          ),
        ],
        const SizedBox(height: MmSpace.s2),
        Text(
          'Prix calculé par MON MOOD. selon la grille tarifaire en vigueur.',
          style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
        ),
      ],
    );
  }
}
