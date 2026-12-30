import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_pinned_search.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/tokens.g.dart';
import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../shops/admin/market_widgets.dart' show MarketCard;
import '../data/admin_users_repository.dart';
import 'team_invite_pages.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../orders/presentation/admin/console_v3_widgets.dart' show initialsOf;

/// « Équipe et rôles » (maquette V5-A-Equipe validée le 26/12/2026) : invitations en attente, membres, clients,
/// rôles cumulables, suspension. Mêmes RPC et mêmes contrôles que l'admin Web.
class AdminUsersPage extends ConsumerStatefulWidget {
  const AdminUsersPage({super.key});

  @override
  ConsumerState<AdminUsersPage> createState() => _AdminUsersPageState();
}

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
    ref.invalidate(teamInvitationsProvider);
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
    // true : enregistré ; une adresse : inviter cette personne.
    final changed = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EditUserSheet(user: user, roles: _roles, repo: _repo),
    );
    if (!mounted) return;
    if (changed is String) return _openInvite(changed);
    if (changed == true) {
      ref.invalidate(myPermissionsProvider);
      await _reload();
    }
  }

  Future<void> _openInvite([String? email]) async {
    await context.push(TeamInvitePage.route, extra: email);
    if (mounted) await _reload();
  }

  List<Widget> _invitations() {
    final q = _search.text.trim().toLowerCase();
    final list = [
      for (final i in ref.watch(teamInvitationsProvider).value ?? const <SentInvitation>[])
        if (i.email.contains(q)) i,
    ];
    if (list.isEmpty) return const [];
    return [
      const _Heading('En attente de réponse'),
      for (final i in list)
        MarketCard(
          key: ValueKey('invitation-${i.id}'),
          leading: CircleAvatar(
            radius: 22,
            backgroundColor: i.expired ? MmColors.surfaceMuted : const Color(0xFFFEF3C7),
            child: Icon(Icons.mail_outline, size: 20, color: i.expired ? MmColors.inkMuted : const Color(0xFF92400E)),
          ),
          onTap: () async {
            await context.push(TeamInvitationPage.routeFor(i.id));
            if (mounted) await _reload();
          },
          child: _PersonText(
            name: i.email,
            detail: i.roles.map(_roleName).join(', '),
            pill: i.expired
                ? const MmStatusPill(label: 'Expirée', kind: MmPillKind.mute)
                : const MmStatusPill(label: 'Invitation envoyée', kind: MmPillKind.warn),
            note: [
              i.expired ? 'Envoyée le ${mmDate(i.createdAt)}' : 'Valable jusqu’au ${mmDate(i.expiresAt)}',
              ?i.emailLabel,
            ].join('\n'),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final o = _overview;
    final staff = _filter == _UsersFilter.staff;
    final invitations = staff ? _invitations() : const <Widget>[];
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      bottomNavigationBar: MmActionBar(
        children: [
          MmButton(
            key: const ValueKey('team-invite'),
            label: 'Inviter une personne',
            icon: Icons.add,
            onPressed: _openInvite,
          ),
        ],
      ),
      appBar: AppBar(title: Text('Équipe et rôles', style: text.titleLarge)),
      body: MmPinnedSearch(
        search: TextField(
          controller: _search,
          onChanged: _onSearchChanged,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Rechercher une personne',
            prefixIcon: Icon(Icons.search, color: MmColors.inkMuted),
            isDense: true,
          ),
        ),
        child: RefreshIndicator(
          color: MmColors.primary,
          onRefresh: _reload,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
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
              for (final w in invitations) ...[w, const SizedBox(height: 10)],
              if (!_loading && _users.isEmpty && invitations.isEmpty && _error == null)
                const MmEmptyState(icon: Icons.people_outline, title: 'Aucune personne ne correspond.'),
              if (staff && _users.isNotEmpty) ...[const _Heading('Membres'), const SizedBox(height: 10)],
              for (final u in _users) ...[
                MarketCard(
                  key: ValueKey('user-${u.id}'),
                  leading: CircleAvatar(
                    radius: 22,
                    backgroundColor: MmColors.iconTint,
                    child: Text(
                      initialsOf(u.displayName),
                      style: const TextStyle(color: MmColors.primary, fontWeight: FontWeight.w700),
                    ),
                  ),
                  onTap: () => _edit(u),
                  child: _PersonText(
                    name: u.displayName,
                    detail: u.roles.isNotEmpty ? u.roles.map(_roleName).join(', ') : (u.whatsapp ?? u.email),
                    pill: MmStatusPill(
                      label: u.active ? 'Actif' : 'Suspendu',
                      kind: u.active ? MmPillKind.ok : MmPillKind.bad,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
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
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Semantics(
      header: true,
      child: Text(
        label,
        style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
  );
}

/// Nom ou adresse, rôles, état et précision d'une ligne.
class _PersonText extends StatelessWidget {
  const _PersonText({required this.name, required this.pill, this.detail, this.note});

  final String name;
  final String? detail;
  final Widget pill;
  final String? note;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 3,
    children: [
      Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
      if (detail != null) Text(detail!, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
      pill,
      if (note != null) Text(note!, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
    ],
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
              MmButton(
                key: const ValueKey('user-invite'),
                label: 'Inviter dans l’équipe',
                icon: Icons.add,
                onPressed: _saving || widget.user.email == null || !widget.user.active
                    ? null
                    : () => Navigator.of(context).pop(widget.user.email),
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
