import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/providers.dart';
import '../catalog/data/catalog_repository.dart';

/// Question d'un client sur un article et sa réponse, visibles de tous (maquettes QA-1 et QA-2, 02/01/2027).
class ProductQuestion {
  const ProductQuestion({
    required this.id,
    required this.question,
    required this.author,
    required this.at,
    this.answer,
    this.answeredAt,
    this.answerBy,
    this.productId,
    this.product,
    this.thumb,
    this.shop,
    this.hidden = false,
    this.hiddenReason,
    this.reported = false,
  });

  factory ProductQuestion.fromJson(Map<String, dynamic> j) => ProductQuestion(
    id: j['id'] as String,
    question: j['question'] as String,
    author: j['author'] as String? ?? 'Client',
    at: DateTime.parse(j['created_at'] as String).toLocal(),
    answer: j['answer'] as String?,
    answeredAt: DateTime.tryParse(j['answered_at'] as String? ?? '')?.toLocal(),
    answerBy: j['answer_by'] as String?,
    productId: j['product_id'] as String?,
    product: j['product'] as String?,
    thumb: j['thumb'] as String?,
    shop: j['shop'] as String?,
    hidden: j['status'] == 'hidden',
    hiddenReason: j['hidden_reason'] as String?,
    reported: j['reported_at'] != null,
  );

  final String id;
  final String question;
  final String author;
  final DateTime at;
  final String? answer;
  final DateTime? answeredAt;
  final String? answerBy;

  /// Listes du vendeur et de l'équipe seulement.
  final String? productId;
  final String? product;
  final String? thumb;
  final String? shop;
  final bool hidden;
  final String? hiddenReason;
  final bool reported;
}

class ProductQuestions {
  const ProductQuestions({this.enabled = false, this.count = 0, this.mine = const [], this.items = const []});

  factory ProductQuestions.fromJson(Map<String, dynamic>? j) => j == null
      ? const ProductQuestions()
      : ProductQuestions(
          enabled: j['enabled'] == true,
          count: (j['count'] as num?)?.toInt() ?? 0,
          mine: _items(j['mine']),
          items: _items(j['items']),
        );

  final bool enabled;
  final int count;

  /// Mes questions encore sans réponse : moi seul les vois.
  final List<ProductQuestion> mine;
  final List<ProductQuestion> items;
}

/// Questions d'une boutique (vendeur) ou de tout BurkiBuy (équipe).
class QuestionInbox {
  const QuestionInbox({this.counts = const {}, this.items = const []});

  factory QuestionInbox.fromJson(Map<String, dynamic> j) => QuestionInbox(
    counts: {
      for (final e in (j['counts'] as Map<String, dynamic>? ?? const {}).entries) e.key: (e.value as num).toInt(),
    },
    items: _items(j['items']),
  );

  final Map<String, int> counts;
  final List<ProductQuestion> items;
}

List<ProductQuestion> _items(Object? v) => [
  for (final q in (v as List? ?? const []).cast<Map<String, dynamic>>()) ProductQuestion.fromJson(q),
];

class QuestionsRepository {
  const QuestionsRepository(this._client);

  final SupabaseClient _client;

  Future<T> _rpc<T>(String name, [Map<String, dynamic>? params]) async {
    try {
      return await _client.rpc<dynamic>(name, params: params) as T;
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002', '42501'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<ProductQuestions> forProduct(String id, {int limit = 50}) async => ProductQuestions.fromJson(
    await _rpc<Map<String, dynamic>?>('product_questions_list', {'p_product_id': id, 'p_limit': limit}),
  );

  Future<void> ask(String productId, String question) =>
      _rpc<Object?>('ask_question', {'p_product_id': productId, 'p_question': question});
  Future<void> deleteMine(String id) => _rpc<Object?>('delete_my_question', {'p_id': id});

  Future<QuestionInbox> inbox({required bool team, required String filter}) async => QuestionInbox.fromJson(
    await _rpc<Map<String, dynamic>>(team ? 'admin_list_questions' : 'my_shop_questions', {
      'p_filter': filter,
      'p_limit': 100,
    }),
  );

  /// Texte vide : la réponse est retirée.
  Future<void> answer(String id, String text) => _rpc<Object?>('answer_question', {'p_id': id, 'p_answer': text});
  Future<void> report(String id) => _rpc<Object?>('report_question', {'p_id': id});
  Future<void> setVisible(String id, {required bool visible, String? reason}) =>
      _rpc<Object?>('admin_set_question_visibility', {'p_id': id, 'p_visible': visible, 'p_reason': reason});
}

final questionsRepositoryProvider = Provider((ref) => QuestionsRepository(ref.watch(supabaseClientProvider)));

final productQuestionsProvider = FutureProvider.autoDispose.family<ProductQuestions, String>((ref, id) {
  ref.watch(currentUserIdProvider);
  return ref.watch(questionsRepositoryProvider).forProduct(id);
}, retry: (_, _) => null);

final questionInboxProvider = FutureProvider.autoDispose.family<QuestionInbox, ({bool team, String filter})>(
  (ref, k) => ref.watch(questionsRepositoryProvider).inbox(team: k.team, filter: k.filter),
  retry: (_, _) => null,
);
