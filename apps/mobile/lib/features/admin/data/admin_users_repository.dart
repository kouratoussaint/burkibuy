import 'package:supabase_flutter/supabase_flutter.dart';

/// Compte listé dans « Utilisateurs & Rôles » (RPC admin_list_users).
class AdminUser {
  const AdminUser({
    required this.id,
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.whatsapp,
    required this.active,
    required this.roles,
    required this.totalCount,
    this.lastSignInAt,
    this.isGuest = false,
  });

  factory AdminUser.fromJson(Map<String, dynamic> json) => AdminUser(
    id: json['user_id'] as String,
    email: json['email'] as String?,
    firstName: json['first_name'] as String?,
    lastName: json['last_name'] as String?,
    whatsapp: json['whatsapp_e164'] as String?,
    active: switch (json['status']) {
      'active' => true,
      'suspended' => false,
      final other => throw FormatException('Statut inconnu : $other'),
    },
    roles: List<String>.from(json['roles'] as List<dynamic>? ?? const []),
    totalCount: (json['total_count'] as num?)?.toInt() ?? 0,
    lastSignInAt: DateTime.tryParse(json['last_sign_in_at'] as String? ?? '')?.toLocal(),
    isGuest: json['is_anonymous'] as bool? ?? false,
  );

  final String id;
  final String? email;
  final String? firstName;
  final String? lastName;
  final String? whatsapp;
  final bool active;
  final List<String> roles;
  final int totalCount;
  final DateTime? lastSignInAt;
  final bool isGuest;

  String get displayName {
    final name = [lastName, firstName].whereType<String>().where((s) => s.isNotEmpty).join(' ');
    return name.isNotEmpty ? name : (email ?? '—');
  }
}

typedef TeamOverview = ({Map<String, int> roles, int staff, int clients, int guests, int suspended});

class AdminRole {
  const AdminRole({required this.code, required this.name, this.description});

  factory AdminRole.fromJson(Map<String, dynamic> json) => AdminRole(
    code: json['code'] as String,
    name: json['name'] as String,
    description: json['description'] as String?,
  );

  final String code;
  final String name;
  final String? description;
}

/// Erreur présentée à l'équipe, en français, sans détail technique.
class AdminFailure implements Exception {
  const AdminFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Même règle que l'admin Web : les RPC lèvent des messages métier en français
/// (codes 22023 et P0002) ; les refus de droit et les autres erreurs restent génériques.
AdminFailure mapAdminError(Object error) {
  if (error is PostgrestException) {
    if (error.code == '42501') return const AdminFailure('Vous n\'avez pas la permission d\'effectuer cette action.');
    if (error.code == '22023' || error.code == 'P0002') return AdminFailure(error.message);
  }
  return const AdminFailure('Une erreur est survenue. Vérifiez votre connexion et réessayez.');
}

/// Accès aux RPC d'administration. Toutes les vérifications de droits sont faites en base.
class AdminUsersRepository {
  AdminUsersRepository(this._client);

  final SupabaseClient _client;
  static const pageSize = 25;

  /// [filter] : null (tous), 'clients' ou 'suspended' ; [staffOnly] : équipe seulement.
  Future<List<AdminUser>> listUsers({
    required String search,
    required bool staffOnly,
    required int page,
    String? filter,
  }) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'admin_list_users',
      params: {
        'p_search': search.isEmpty ? null : search,
        'p_staff_only': staffOnly,
        'p_limit': pageSize,
        'p_offset': page * pageSize,
        'p_filter': filter,
      },
    );
    return rows.map((r) => AdminUser.fromJson(Map<String, dynamic>.from(r as Map))).toList();
  });

  /// Compteurs de l'écran Équipe et rôles : par code de rôle, équipe, clients, invités, suspendus.
  Future<TeamOverview> teamOverview() => _guard(() async {
    final j = await _client.rpc<Map<String, dynamic>>('admin_team_overview');
    int n(String k) => (j[k] as num? ?? 0).toInt();
    return (
      roles: {for (final e in ((j['roles'] as Map?) ?? const {}).entries) e.key as String: (e.value as num).toInt()},
      staff: n('staff'),
      clients: n('clients'),
      guests: n('guests'),
      suspended: n('suspended'),
    );
  });

  Future<List<AdminRole>> listRoles() => _guard(() async {
    final rows = await _client
        .from('roles')
        .select('code, name, description')
        .eq('active', true)
        .order('name', ascending: true);
    return rows.map(AdminRole.fromJson).toList();
  });

  Future<void> setUserRoles(String userId, List<String> roleCodes) => _guard(() async {
    await _client.rpc<dynamic>('set_user_roles', params: {'p_user_id': userId, 'p_role_codes': roleCodes});
  });

  Future<void> setActive(String userId, {required bool active}) => _guard(() async {
    await _client.rpc<dynamic>(
      'set_profile_status',
      params: {'p_user_id': userId, 'p_status': active ? 'active' : 'suspended'},
    );
  });

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (e) {
      throw mapAdminError(e);
    }
  }
}
