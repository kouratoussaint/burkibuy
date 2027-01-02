import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/date_time.dart';
import '../../design_system/components/mm_tile.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_button.dart';
import '../../design_system/components/mm_tabs.dart';
import '../../design_system/components/mm_text_field.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import '../auth/presentation/guest_widgets.dart' show requireAccount;
import '../catalog/presentation/shop/product_page.dart' show ProductPage;
import '../orders/presentation/admin/console_v3_widgets.dart' show InitialsAvatar;
import '../shops/admin/market_widgets.dart' show MarketThumb;
import '../shops/presentation/options/option_parts.dart' show OptionBody, showOptionSheet;
import 'questions.dart';

const _muted = TextStyle(fontSize: 13, color: MmColors.inkMuted);

/// Une question ; sa réponse est décalée sur fond teinté.
class QuestionView extends StatelessWidget {
  const QuestionView(this.q, {super.key, this.trailing, this.waiting = false});

  final ProductQuestion q;
  final Widget? trailing;

  /// Ma question, encore sans réponse.
  final bool waiting;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InitialsAvatar(name: q.author, size: 32),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(q.question, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.35)),
                  const SizedBox(height: 2),
                  Text(
                    waiting ? 'En attente de réponse, vous seul la voyez.' : '${q.author}, ${mmDateTime(q.at)}',
                    style: _muted,
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
        if (q.answer case final a?)
          Container(
            margin: const EdgeInsets.only(left: 42),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(q.answerBy ?? 'BurkiBuy', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(a, style: const TextStyle(height: 1.4)),
                if (q.answeredAt case final d?) Text(mmDateTime(d), style: _muted),
              ],
            ),
          ),
      ],
    ),
  );
}

Future<void> _ask(BuildContext context, WidgetRef ref, String productId) async {
  if (!await requireAccount(context, ref, 'Créez un compte pour poser votre question et recevoir la réponse.')) return;
  if (!context.mounted) return;
  final sent = await showOptionSheet<bool>(
    context,
    'Votre question',
    (_) => _WriteSheet(
      hint: 'Ex. Est-ce que la taille 42 est disponible ?',
      note: 'Tout le monde verra la question et la réponse. Les numéros et les liens sont masqués.',
      max: 300,
      button: 'Envoyer',
      send: (t) => ref.read(questionsRepositoryProvider).ask(productId, t),
    ),
  );
  if (sent != true) return;
  ref.invalidate(productQuestionsProvider(productId));
  if (context.mounted) {
    MmToast.show(context, 'Question envoyée. Vous serez prévenu de la réponse.', kind: MmBannerKind.success);
  }
}

class _WriteSheet extends StatefulWidget {
  const _WriteSheet({
    required this.hint,
    required this.max,
    required this.button,
    required this.send,
    this.note,
    this.text = '',
    this.canClear = false,
  });

  final String hint;
  final String? note;
  final String text;
  final int max;
  final String button;
  final bool canClear;
  final Future<void> Function(String) send;

  @override
  State<_WriteSheet> createState() => _WriteSheetState();
}

class _WriteSheetState extends State<_WriteSheet> {
  late final _text = TextEditingController(text: widget.text);
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send(String t) async {
    setState(() => _busy = true);
    try {
      await widget.send(t);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      MmToast.show(context, mmErrorMessage(e, 'Envoi impossible.'), kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        key: const ValueKey('question-text'),
        controller: _text,
        autofocus: true,
        minLines: 4,
        maxLines: 8,
        maxLength: widget.max,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: widget.hint),
        onChanged: (_) => setState(() {}),
      ),
      if (widget.note case final n?) Text(n, style: _muted),
      const SizedBox(height: 12),
      MmButton(
        label: widget.button,
        loading: _busy,
        onPressed: _busy || _text.text.trim().length < 2 ? null : () => _send(_text.text.trim()),
      ),
      if (widget.canClear)
        TextButton(onPressed: _busy ? null : () => _send(''), child: const Text('Retirer la réponse')),
    ],
  );
}

/// Questions sur la page de l'article : les deux dernières réponses, toutes les voir, en poser une.
class ProductQuestionsSection extends ConsumerWidget {
  const ProductQuestionsSection({super.key, required this.productId, required this.mine});

  final String productId;

  /// C'est mon article : je réponds depuis « Ma boutique ».
  final bool mine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(productQuestionsProvider(productId)).value;
    if (q == null || !q.enabled || (mine && q.count == 0)) return const SizedBox.shrink();
    return Container(
      color: MmColors.tile,
      margin: const EdgeInsets.only(top: MmSpace.s2),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  q.count == 0 ? 'Questions' : 'Questions (${q.count})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (q.count > 2)
                TextButton(
                  key: const ValueKey('questions-all'),
                  onPressed: () => context.push(ProductQuestionsPage.routeFor(productId)),
                  child: const Text('Tout voir'),
                ),
            ],
          ),
          if (q.count == 0 && q.mine.isEmpty)
            const Text('Une précision à demander ? La boutique vous répond ici.', style: _muted),
          for (final m in q.mine.take(1)) QuestionView(m, waiting: true),
          for (final i in q.items.take(2)) QuestionView(i),
          if (!mine) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey('question-ask'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: () => _ask(context, ref, productId),
              icon: const Icon(Icons.help_outline, size: 20),
              label: const Text('Poser une question'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Toutes les questions d'un article.
class ProductQuestionsPage extends ConsumerWidget {
  const ProductQuestionsPage({super.key, required this.productId});

  static const route = '${ProductPage.route}/questions';
  static String routeFor(String id) => '${ProductPage.routeFor(id)}/questions';

  final String productId;

  Future<void> _delete(BuildContext context, WidgetRef ref, ProductQuestion q) async {
    try {
      await ref.read(questionsRepositoryProvider).deleteMine(q.id);
      ref.invalidate(productQuestionsProvider(productId));
      if (context.mounted) MmToast.show(context, 'Question supprimée.', kind: MmBannerKind.success);
    } catch (e) {
      if (context.mounted) {
        MmToast.show(context, mmErrorMessage(e, 'Suppression impossible.'), kind: MmBannerKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    backgroundColor: MmColors.surfaceMuted,
    appBar: AppBar(title: const Text('Questions')),
    bottomNavigationBar: MmActionBar(
      children: [MmButton(label: 'Poser une question', onPressed: () => _ask(context, ref, productId))],
    ),
    body: OptionBody(
      value: ref.watch(productQuestionsProvider(productId)),
      retry: () => ref.invalidate(productQuestionsProvider(productId)),
      builder: (q) => q.mine.isEmpty && q.items.isEmpty
          ? const MmEmptyState(
              icon: Icons.help_outline,
              title: 'Aucune question',
              message: 'Posez la première : la boutique vous répond ici.',
            )
          : MmTabList(
              children: [
                if (q.mine.isNotEmpty)
                  MmPanel(
                    title: 'Mes questions',
                    children: [
                      for (final m in q.mine)
                        QuestionView(
                          m,
                          waiting: true,
                          trailing: IconButton(
                            tooltip: 'Supprimer ma question',
                            icon: const Icon(Icons.delete_outline, color: MmColors.inkMuted),
                            onPressed: () => _delete(context, ref, m),
                          ),
                        ),
                    ],
                  ),
                if (q.items.isNotEmpty) MmPanel(children: [for (final i in q.items) QuestionView(i)]),
              ],
            ),
    ),
  );
}

/// Liste à traiter : celle du vendeur (ses articles) ou celle de l'équipe (articles de BurkiBuy, signalements).
class QuestionsInbox extends ConsumerStatefulWidget {
  const QuestionsInbox({super.key, required this.team});

  final bool team;

  @override
  ConsumerState<QuestionsInbox> createState() => _QuestionsInboxState();
}

class _QuestionsInboxState extends ConsumerState<QuestionsInbox> {
  String _filter = 'todo';

  QuestionsRepository get _repo => ref.read(questionsRepositoryProvider);

  Future<void> _run(Future<void> Function() action, String done) async {
    try {
      await action();
      ref.invalidate(questionInboxProvider);
      if (mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
    }
  }

  Future<void> _answer(ProductQuestion q) async {
    final sent = await showOptionSheet<bool>(
      context,
      'Votre réponse',
      (_) => _WriteSheet(
        hint: 'Écrivez votre réponse',
        note: 'Visible de tous sur la page de l’article. Les numéros et les liens sont masqués.',
        text: q.answer ?? '',
        max: 500,
        button: 'Publier la réponse',
        canClear: q.answer != null,
        send: (t) => _repo.answer(q.id, t),
      ),
    );
    if (sent != true) return;
    ref.invalidate(questionInboxProvider);
    if (mounted) MmToast.show(context, 'Réponse enregistrée.', kind: MmBannerKind.success);
  }

  Future<void> _report(ProductQuestion q) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Signaler cette question ?'),
        content: const Text('L’équipe BurkiBuy la vérifie et la masque si elle est déplacée.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Signaler')),
        ],
      ),
    );
    if (yes == true) await _run(() => _repo.report(q.id), 'Question signalée à l’équipe.');
  }

  Future<void> _visibility(ProductQuestion q) async {
    String? reason;
    if (!q.hidden) {
      reason = await showDialog<String>(context: context, builder: (_) => const _ReasonDialog());
      if (reason == null) return;
    }
    await _run(
      () => _repo.setVisible(q.id, visible: q.hidden, reason: reason),
      q.hidden ? 'Question remise en ligne.' : 'Question masquée.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final key = (team: widget.team, filter: _filter);
    final inbox = ref.watch(questionInboxProvider(key));
    final small = OutlinedButton.styleFrom(minimumSize: const Size(0, 42));
    return OptionBody(
      value: inbox,
      retry: () => ref.invalidate(questionInboxProvider(key)),
      builder: (v) => MmTabList(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 8,
              children: [
                for (final (id, label) in [
                  ('todo', 'À répondre'),
                  ('answered', 'Répondues'),
                  if (widget.team) ...[('reported', 'Signalées'), ('hidden', 'Masquées'), ('all', 'Toutes')],
                ])
                  ChoiceChip(
                    key: ValueKey('questions-$id'),
                    label: Text('$label ${v.counts[id] ?? 0}'),
                    selected: _filter == id,
                    onSelected: (_) => setState(() => _filter = id),
                  ),
              ],
            ),
          ),
          if (v.items.isEmpty)
            MmPanel(
              children: [
                Text(_filter == 'todo' ? 'Aucune question en attente.' : 'Aucune question ici.', style: _muted),
              ],
            ),
          for (final q in v.items)
            MmPanel(
              key: ValueKey('question-${q.id}'),
              children: [
                InkWell(
                  onTap: q.productId == null ? null : () => context.push(ProductPage.routeFor(q.productId!)),
                  child: Row(
                    children: [
                      MarketThumb(path: q.thumb, size: 40),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              q.product ?? '',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            if (widget.team && q.shop != null) Text(q.shop!, style: _muted),
                          ],
                        ),
                      ),
                      if (q.hidden)
                        const MmStatusPill(label: 'Masquée', kind: MmPillKind.mute)
                      else if (q.reported)
                        const MmStatusPill(label: 'Signalée', kind: MmPillKind.warn),
                    ],
                  ),
                ),
                QuestionView(q),
                if (q.hiddenReason case final r? when q.hidden) Text('Motif : $r', style: _muted),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    if (widget.team)
                      OutlinedButton(
                        style: small,
                        onPressed: () => _visibility(q),
                        child: Text(q.hidden ? 'Remettre en ligne' : 'Masquer'),
                      )
                    else if (q.reported)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('Signalée à l’équipe', style: _muted),
                      )
                    else
                      OutlinedButton(
                        key: ValueKey('report-${q.id}'),
                        style: small,
                        onPressed: () => _report(q),
                        child: const Text('Signaler'),
                      ),
                    if (!q.hidden)
                      FilledButton(
                        key: ValueKey('answer-${q.id}'),
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
                        onPressed: () => _answer(q),
                        child: Text(q.answer == null ? 'Répondre' : 'Modifier la réponse'),
                      ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog();

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Masquer la question'),
    content: MmTextField(label: 'Motif', controller: _reason, onChanged: (_) => setState(() {})),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      TextButton(
        onPressed: _reason.text.trim().isEmpty ? null : () => Navigator.pop(context, _reason.text.trim()),
        child: const Text('Masquer'),
      ),
    ],
  );
}

/// Ma boutique › Questions des clients (maquette QA-2).
class ShopQuestionsPage extends StatelessWidget {
  const ShopQuestionsPage({super.key});

  static const route = '/ma-boutique/questions';

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MmColors.surfaceMuted,
    appBar: AppBar(title: const Text('Questions des clients')),
    body: const QuestionsInbox(team: false),
  );
}
