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

/// Rôle proposé à une personne invitée.
class TeamRole {
  const TeamRole({
    required this.code,
    required this.name,
    this.description,
    this.locked = false,
    this.grantable = true,
    this.rights = 0,
  });

  final String code;
  final String name;
  final String? description;

  /// Administrateur : seul un administrateur le donne.
  final bool locked;

  /// On ne donne qu'un rôle dont on a tous les droits (règle vérifiée aussi par la base).
  final bool grantable;

  /// Nombre de droits : les rôles s'affichent du plus simple au plus étendu.
  final int rights;
}

/// Rôles actifs et durée d'une invitation (RPC admin_roles).
class TeamRoles {
  const TeamRoles({required this.roles, this.invitationDays = 7});

  factory TeamRoles.fromJson(Map<String, dynamic> j) {
    final admin = j['is_admin'] == true;
    final mine = {
      for (final p in (j['permissions'] as List? ?? const []).cast<Map<String, dynamic>>())
        if (p['mine'] == true) p['code'] as String,
    };
    final roles = [
      for (final r in (j['roles'] as List? ?? const []).cast<Map<String, dynamic>>())
        if (r['active'] == true)
          TeamRole(
            code: r['code'] as String,
            name: r['name'] as String,
            description: r['description'] as String?,
            locked: r['locked'] == true,
            grantable:
                admin ||
                (r['locked'] != true && List<String>.from(r['permissions'] as List? ?? const []).every(mine.contains)),
            rights: (r['permissions'] as List? ?? const []).length,
          ),
    ];
    roles.sort((a, b) {
      if (a.locked != b.locked) return a.locked ? 1 : -1;
      return a.rights == b.rights ? a.name.compareTo(b.name) : a.rights.compareTo(b.rights);
    });
    return TeamRoles(roles: roles, invitationDays: (j['invitation_days'] as num?)?.toInt() ?? 7);
  }

  final List<TeamRole> roles;
  final int invitationDays;

  String names(List<String> codes) =>
      [for (final c in codes) roles.where((r) => r.code == c).firstOrNull?.name ?? c].join(', ');
}

/// Invitation en attente de réponse, ou expirée (RPC admin_team_invitations).
class SentInvitation {
  const SentInvitation({
    required this.id,
    required this.email,
    required this.roles,
    required this.createdAt,
    required this.expiresAt,
    required this.message,
    this.expired = false,
    this.invitedBy,
    this.emailStatus,
  });

  factory SentInvitation.fromJson(Map<String, dynamic> j) => SentInvitation(
    id: j['id'] as String,
    email: j['email'] as String,
    roles: List<String>.from(j['roles'] as List? ?? const []),
    createdAt: DateTime.parse(j['created_at'] as String),
    expiresAt: DateTime.parse(j['expires_at'] as String),
    expired: j['expired'] == true,
    invitedBy: j['invited_by'] as String?,
    message: j['message'] as String? ?? '',
    emailStatus: j['email_status'] as String?,
  );

  final String id;
  final String email;
  final List<String> roles;
  final DateTime createdAt;
  final DateTime expiresAt;
  final bool expired;
  final String? invitedBy;

  /// Texte à envoyer à la personne (réglable : Place de marché, Équipe).
  final String message;

  /// E-mail d'invitation : pending, sent, failed ; null quand l'envoi par e-mail est coupé.
  final String? emailStatus;

  /// « E-mail envoyé », « E-mail en cours d'envoi »… ; null sans e-mail.
  String? get emailLabel => switch (emailStatus) {
    'sent' => 'E-mail envoyé',
    'pending' => 'E-mail en cours d’envoi',
    'failed' => 'E-mail non envoyé',
    _ => null,
  };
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

  Future<TeamRoles> teamRoles() =>
      _guard(() async => TeamRoles.fromJson(await _client.rpc<Map<String, dynamic>>('admin_roles')));

  Future<List<SentInvitation>> invitations() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('admin_team_invitations');
    return [for (final r in rows.cast<Map<String, dynamic>>()) SentInvitation.fromJson(r)];
  });

  /// Invite, ou renvoie l'invitation de cette adresse avec ces rôles et une nouvelle durée.
  Future<void> invite(String email, List<String> roleCodes) => _guard(
    () async => _client.rpc<dynamic>('invite_team_member', params: {'p_email': email, 'p_role_codes': roleCodes}),
  );

  Future<void> cancelInvitation(String id) =>
      _guard(() async => _client.rpc<dynamic>('cancel_team_invitation', params: {'p_id': id}));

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
