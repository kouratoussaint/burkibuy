import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/tokens.g.dart';
import '../data/admin_users_repository.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../customers/presentation/admin_customer_page.dart' show relativeDay;
import '../../orders/presentation/admin/console_v3_widgets.dart' show initialsOf;

final adminUsersRepositoryProvider = Provider<AdminUsersRepository>(
  (ref) => AdminUsersRepository(ref.watch(supabaseClientProvider)),
);

/// « Équipe et rôles » sur Android (planche 05, ADM-12 ; maquette ADM4-Equipe) : compteurs par rôle, recherche,
/// rôles cumulables, suspension. Mêmes RPC et mêmes contrôles que l'admin Web.
class AdminUsersPage extends ConsumerStatefulWidget {
  const AdminUsersPage({super.key});

  @override
  ConsumerState<AdminUsersPage> createState() => _AdminUsersPageState();
}

/// Couleur et icône de chaque rôle (mêmes repères que la maquette des rôles).
const roleLooks = <String, (Color, Color, IconData)>{
  'super_admin': (MmColors.iconTint, MmColors.ink, Icons.shield_outlined),
  'manager': (Color(0xFFFFF7ED), Color(0xFFC2410C), Icons.storefront_outlined),
  'vendeur': (Color(0xFFE8F0FE), Color(0xFF1D4ED8), Icons.inventory_2_outlined),
  'caissier': (Color(0xFFE7F8F1), Color(0xFF047857), Icons.account_balance_wallet_outlined),
  'livraison': (Color(0xFFF3E8FF), Color(0xFF7E22CE), Icons.local_shipping_outlined),
};

enum _UsersFilter {
  staff('Équipe'),
  clients('Clients'),
  suspended('Suspendus');

  const _UsersFilter(this.label);
  final String label;
}

class _AdminUsersPageState extends ConsumerState<AdminUsersPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  _UsersFilter _filter = _UsersFilter.staff;
  int _page = 0;
  bool _loading = true;
  bool _hasMore = false;
  String? _error;
  List<AdminUser> _users = const [];
  List<AdminRole> _roles = const [];
  TeamOverview? _overview;

  AdminUsersRepository get _repo => ref.read(adminUsersRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _reload();
    _repo.listRoles().then((r) => mounted ? setState(() => _roles = r) : null, onError: (_) {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadOverview() async {
    try {
      final o = await _repo.teamOverview();
      if (mounted) setState(() => _overview = o);
    } catch (_) {
      // Compteurs facultatifs : la liste reste utilisable.
    }
  }

  Future<void> _reload() async {
    _page = 0;
    unawaited(_loadOverview());
    await _load(append: false);
  }

  Future<void> _load({required bool append}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _repo.listUsers(
        search: _search.text.trim(),
        staffOnly: _filter == _UsersFilter.staff,
        page: _page,
        filter: switch (_filter) {
          _UsersFilter.staff => null,
          _UsersFilter.clients => 'clients',
          _UsersFilter.suspended => 'suspended',
        },
      );
      setState(() {
        _users = append ? [..._users, ...rows] : rows;
        final total = rows.isNotEmpty ? rows.first.totalCount : _users.length;
        _hasMore = _users.length < total;
      });
    } on AdminFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    // Recherche différée : une seule requête après la frappe, utile sur réseau lent.
    _debounce = Timer(const Duration(milliseconds: 400), _reload);
  }

  String _roleName(String code) => _roles.where((r) => r.code == code).firstOrNull?.name ?? code;

  Future<void> _edit(AdminUser user) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EditUserSheet(user: user, roles: _roles, repo: _repo),
    );
    if (changed ?? false) {
      ref.invalidate(myPermissionsProvider);
      await _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final o = _overview;
    return Scaffold(
      appBar: AppBar(title: Text('Équipe et rôles', style: text.titleLarge)),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: _reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
          children: [
            if (o != null && _roles.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final r in _roles)
                      Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(12)),
                        child: Row(
                          children: [
                            _RoleBubble(code: r.code),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${o.roles[r.code] ?? 0}',
                                  style: const TextStyle(
                                    fontFamily: MmFonts.heading,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                                Text(r.name, style: const TextStyle(fontSize: 11, color: MmColors.inkMuted)),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            TextField(
              controller: _search,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Rechercher un utilisateur…',
                prefixIcon: Icon(Icons.search, color: MmColors.inkMuted),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: [
                for (final f in _UsersFilter.values)
                  ChoiceChip(
                    label: Text(switch ((f, o)) {
                      (_, null) => f.label,
                      (_UsersFilter.staff, final o?) => '${f.label} ${o.staff}',
                      (_UsersFilter.clients, final o?) => '${f.label} ${o.clients}',
                      (_UsersFilter.suspended, final o?) => '${f.label} ${o.suspended}',
                    }),
                    selected: _filter == f,
                    showCheckmark: false,
                    selectedColor: MmColors.ink,
                    labelStyle: TextStyle(
                      color: _filter == f ? Colors.white : MmColors.ink,
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: (_) {
                      setState(() => _filter = f);
                      _reload();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (_error != null) ...[
              MmBanner(kind: MmBannerKind.error, message: _error!),
              const SizedBox(height: MmSpace.s3),
            ],
            if (!_loading && _users.isEmpty && _error == null)
              const MmEmptyState(icon: Icons.people_outline, title: 'Aucun utilisateur ne correspond.'),
            if (_users.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
                child: Column(
                  children: [
                    for (final (i, u) in _users.indexed)
                      _UserTile(user: u, roleName: _roleName, first: i == 0, onTap: () => _edit(u)),
                  ],
                ),
              ),
            if (_filter == _UsersFilter.staff && !_loading) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
                child: const Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: Color(0xFFE8F0FE),
                      child: Icon(Icons.person_add_alt, size: 18, color: Color(0xFF1D4ED8)),
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: 'Ajouter un membre\n',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            TextSpan(
                              text:
                                  'Invitez-la depuis la console Web, page « Équipe et rôles ». Elle accepte dans '
                                  'l’application, avec un compte à cette adresse.',
                              style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(MmSpace.s4),
                child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
              )
            else if (_hasMore) ...[
              const SizedBox(height: 10),
              MmButton(
                label: 'Charger plus',
                variant: MmButtonVariant.secondary,
                onPressed: () {
                  _page++;
                  _load(append: true);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RoleBubble extends StatelessWidget {
  const _RoleBubble({required this.code});

  static const size = 30.0;
  final String code;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = roleLooks[code] ?? (MmColors.background, MmColors.ink, Icons.badge_outlined);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(9)),
      child: Icon(icon, size: size * .55, color: fg),
    );
  }
}

class RolePill extends StatelessWidget {
  const RolePill({super.key, required this.code, required this.name});

  final String code;
  final String name;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = roleLooks[code] ?? (MmColors.background, MmColors.ink, Icons.badge_outlined);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4),
          Text(
            name,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
          ),
        ],
      ),
    );
  }
}

class _UserTile extends StatelessWidget {
  const _UserTile({required this.user, required this.roleName, required this.onTap, this.first = false});

  final AdminUser user;
  final String Function(String) roleName;
  final VoidCallback onTap;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final look = user.roles.isEmpty ? null : roleLooks[user.roles.first];
    final seen = user.lastSignInAt;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: first ? null : const Border(top: BorderSide(color: MmColors.background)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: look?.$1 ?? MmColors.background,
              child: Text(
                initialsOf(user.displayName),
                style: TextStyle(color: look?.$2 ?? MmColors.ink, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          user.displayName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                      ),
                      MmStatusPill(
                        label: user.active ? 'Actif' : 'Suspendu',
                        kind: user.active ? MmPillKind.ok : MmPillKind.bad,
                      ),
                    ],
                  ),
                  Text(
                    [?(user.whatsapp ?? user.email), if (seen != null) 'vu ${relativeDay(seen)}'].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: user.roles.isEmpty
                        ? [MmStatusPill(label: user.isGuest ? 'Invité' : 'Client', kind: MmPillKind.mute)]
                        : [for (final r in user.roles) RolePill(code: r, name: roleName(r))],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Feuille de modification : rôles cumulables, suspension / réactivation.
class _EditUserSheet extends ConsumerStatefulWidget {
  const _EditUserSheet({required this.user, required this.roles, required this.repo});

  final AdminUser user;
  final List<AdminRole> roles;
  final AdminUsersRepository repo;

  @override
  ConsumerState<_EditUserSheet> createState() => _EditUserSheetState();
}

class _EditUserSheetState extends ConsumerState<_EditUserSheet> {
  late final Set<String> _selected = {...widget.user.roles};

  /// On entre dans l'équipe par une invitation acceptée (B20) : pas de premier rôle donné ici.
  bool get _member => widget.user.roles.isNotEmpty;
  bool _saving = false;
  String? _error;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop(true);
    } on AdminFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final me = ref.watch(supabaseClientProvider).auth.currentUser?.id;
    final isSelf = me == widget.user.id;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(MmSpace.s6, 0, MmSpace.s6, MmSpace.s6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.user.displayName, style: text.titleLarge),
            if (widget.user.email != null) Text(widget.user.email!, style: text.bodySmall),
            const SizedBox(height: MmSpace.s4),
            if (!_member)
              const MmBanner(
                kind: MmBannerKind.info,
                message: 'Pour lui donner un rôle, envoyez-lui une invitation depuis la console Web.',
              )
            else
              Text('Rôles (cumulables)', style: text.titleMedium),
            for (final r in _member ? widget.roles : const <AdminRole>[])
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _selected.contains(r.code),
                title: Text(r.name),
                subtitle: r.description == null ? null : Text(r.description!, style: text.bodySmall),
                onChanged: _saving
                    ? null
                    : (v) => setState(() => (v ?? false) ? _selected.add(r.code) : _selected.remove(r.code)),
              ),
            if (_error != null) ...[
              const SizedBox(height: MmSpace.s2),
              MmBanner(kind: MmBannerKind.error, message: _error!),
            ],
            const SizedBox(height: MmSpace.s4),
            if (_member)
              MmButton(
                label: 'Enregistrer',
                loading: _saving,
                onPressed: () => _run(() => widget.repo.setUserRoles(widget.user.id, _selected.toList()..sort())),
              ),
            if (!isSelf) ...[
              const SizedBox(height: MmSpace.s3),
              MmButton(
                label: widget.user.active ? 'Suspendre le compte' : 'Réactiver le compte',
                variant: MmButtonVariant.danger,
                onPressed: _saving
                    ? null
                    : () => _run(() => widget.repo.setActive(widget.user.id, active: !widget.user.active)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
