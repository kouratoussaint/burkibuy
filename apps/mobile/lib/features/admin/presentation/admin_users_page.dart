import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../data/admin_users_repository.dart';

final adminUsersRepositoryProvider = Provider<AdminUsersRepository>(
  (ref) => AdminUsersRepository(ref.watch(supabaseClientProvider)),
);

/// « Utilisateurs & Rôles » sur Android (planche 05, ADM-12) : recherche,
/// rôles cumulables, suspension. Mêmes RPC et mêmes contrôles que l'admin Web.
class AdminUsersPage extends ConsumerStatefulWidget {
  const AdminUsersPage({super.key});

  @override
  ConsumerState<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends ConsumerState<AdminUsersPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  bool _staffOnly = true;
  int _page = 0;
  bool _loading = true;
  bool _hasMore = false;
  String? _error;
  List<AdminUser> _users = const [];
  List<AdminRole> _roles = const [];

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

  Future<void> _reload() async {
    _page = 0;
    await _load(append: false);
  }

  Future<void> _load({required bool append}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _repo.listUsers(search: _search.text.trim(), staffOnly: _staffOnly, page: _page);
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
    return Scaffold(
      appBar: AppBar(title: Text('Utilisateurs & Rôles', style: text.titleLarge)),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: _reload,
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            // Règle UI-01 : recherche et filtres sur une tuile blanche.
            MmTile(
              children: [
                TextField(
                  controller: _search,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: 'Rechercher un utilisateur…',
                    prefixIcon: Icon(Icons.search, color: MmColors.inkMuted),
                  ),
                ),
                Wrap(
                  spacing: MmSpace.s2,
                  children: [
                    FilterChip(
                      label: const Text('Équipe uniquement'),
                      selected: _staffOnly,
                      selectedColor: MmColors.primary.withValues(alpha: 0.2),
                      checkmarkColor: MmColors.ink,
                      onSelected: (v) {
                        setState(() => _staffOnly = v);
                        _reload();
                      },
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: MmSpace.s3),
            if (_error != null) ...[
              MmBanner(kind: MmBannerKind.error, message: _error!),
              const SizedBox(height: MmSpace.s3),
            ],
            if (!_loading && _users.isEmpty && _error == null)
              Padding(
                padding: const EdgeInsets.all(MmSpace.s6),
                child: Text('Aucun utilisateur ne correspond.', textAlign: TextAlign.center, style: text.bodyMedium),
              ),
            for (final u in _users) ...[
              _UserTile(user: u, roleName: _roleName, onTap: () => _edit(u)),
              const SizedBox(height: MmSpace.s3),
            ],
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(MmSpace.s4),
                child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
              )
            else if (_hasMore)
              MmButton(
                label: 'Charger plus',
                variant: MmButtonVariant.secondary,
                onPressed: () {
                  _page++;
                  _load(append: true);
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _UserTile extends StatelessWidget {
  const _UserTile({required this.user, required this.roleName, required this.onTap});

  final AdminUser user;
  final String Function(String) roleName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // Règle UI-01 : tuile blanche (rayon, ombre et marge des tokens « tile »).
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(MmRadius.tile), boxShadow: MmShadows.light),
      child: Material(
        color: MmColors.tile,
        borderRadius: BorderRadius.circular(MmRadius.tile),
        child: InkWell(
          borderRadius: BorderRadius.circular(MmRadius.tile),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(MmSpace.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(user.displayName, style: text.titleMedium, overflow: TextOverflow.ellipsis),
                    ),
                    _StatusBadge(active: user.active),
                  ],
                ),
                if (user.email != null) Text(user.email!, style: text.bodySmall),
                const SizedBox(height: MmSpace.s2),
                Wrap(
                  spacing: MmSpace.s1,
                  runSpacing: MmSpace.s1,
                  children: user.roles.isEmpty
                      ? [Text('Client', style: text.bodySmall)]
                      : [for (final r in user.roles) _Badge(label: roleName(r), color: MmColors.border)],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context) => _Badge(
    label: active ? 'Actif' : 'Suspendu',
    color: (active ? MmColors.success : MmColors.error).withValues(alpha: 0.18),
  );
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2, vertical: 2),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999)),
    child: Text(
      label,
      style: const TextStyle(fontSize: MmFontSizes.caption, fontWeight: FontWeight.w600, color: MmColors.ink),
    ),
  );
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
            Text('Rôles (cumulables)', style: text.titleMedium),
            for (final r in widget.roles)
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
