import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import '../../returns/return_widgets.dart' show ReturnHero;
import '../../shops/presentation/shop_widgets.dart' show ShopNote;
import '../data/admin_users_repository.dart';

/// Inviter l'équipe depuis l'application (maquettes V5-A-Inviter, V5-A-Prevenir et V5-A-Invitation validées le
/// 26/12/2026). Droit « Équipe », vérifié par la base à chaque appel.

final adminUsersRepositoryProvider = Provider<AdminUsersRepository>(
  (ref) => AdminUsersRepository(ref.watch(supabaseClientProvider)),
);

final teamRolesProvider = FutureProvider.autoDispose<TeamRoles>(
  (ref) => ref.watch(adminUsersRepositoryProvider).teamRoles(),
);

final teamInvitationsProvider = FutureProvider.autoDispose<List<SentInvitation>>(
  (ref) => ref.watch(adminUsersRepositoryProvider).invitations(),
);

const _teamRoute = '/admin/utilisateurs';

void _backToTeam(BuildContext context) => context.canPop() ? context.pop() : context.go(_teamRoute);

/// Envoie (ou renvoie) puis ouvre « Prévenez ». Rend un message d'erreur, ou null.
Future<String?> _send(
  BuildContext context,
  WidgetRef ref, {
  required String email,
  required Set<String> codes,
  required TeamRoles data,
}) async {
  if (codes.isEmpty) return 'Choisissez au moins un rôle.';
  final refused = data.roles.where((r) => codes.contains(r.code) && !r.grantable).firstOrNull;
  if (refused != null) return 'Vous ne pouvez pas donner le rôle ${refused.name} : décochez-le.';
  final repo = ref.read(adminUsersRepositoryProvider);
  try {
    await repo.invite(email, codes.toList()..sort());
  } on AdminFailure catch (e) {
    return e.message;
  }
  // L'invitation est partie : si la relecture échoue, on revient à la liste.
  String? id;
  try {
    final list = await ref.refresh(teamInvitationsProvider.future);
    id = list.where((i) => i.email == email.toLowerCase()).firstOrNull?.id;
  } catch (_) {}
  if (!context.mounted) return null;
  if (id == null) {
    MmToast.show(context, 'Invitation envoyée.', kind: MmBannerKind.success);
    _backToTeam(context);
  } else {
    context.pushReplacement(TeamNotifyPage.routeFor(id));
  }
  return null;
}

/// « Inviter une personne » : adresse et rôles.
class TeamInvitePage extends ConsumerStatefulWidget {
  const TeamInvitePage({super.key, this.email});

  static const route = '$_teamRoute/inviter';

  /// Adresse déjà connue (fiche d'un client).
  final String? email;

  @override
  ConsumerState<TeamInvitePage> createState() => _TeamInvitePageState();
}

class _TeamInvitePageState extends ConsumerState<TeamInvitePage> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.email);
  final _codes = <String>{};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit(TeamRoles data) async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await _send(context, ref, email: _email.text.trim(), codes: _codes, data: data);
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) => _RolesGate(
    title: 'Inviter une personne',
    builder: (data) => Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Inviter une personne')),
      body: Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              MmTile(
                title: 'Qui ?',
                icon: Icons.mail_outline,
                children: [
                  MmTextField(
                    key: const ValueKey('invite-email'),
                    label: 'Adresse e-mail',
                    hint: 'nom@exemple.bf',
                    controller: _email,
                    showLabelAbove: true,
                    keyboardType: TextInputType.emailAddress,
                    validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim())
                        ? null
                        : 'Indiquez une adresse e-mail complète.',
                  ),
                  const Text(
                    'La personne se connecte à BurkiBuy avec cette adresse.',
                    style: TextStyle(fontSize: 13, height: 1.4, color: MmColors.inkMuted),
                  ),
                ],
              ),
              _RolesTile(
                roles: data.roles,
                selected: _codes,
                onChanged: _busy ? null : (code) => setState(() => _toggle(_codes, code)),
              ),
              ShopNote(
                icon: Icons.schedule,
                text:
                    'L’invitation dure ${_days(data.invitationDays)}. '
                    'Rien ne change pour la personne avant qu’elle accepte.',
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          if (_error != null) ...[MmBanner(kind: MmBannerKind.error, message: _error!), const SizedBox(height: 10)],
          MmButton(
            key: const ValueKey('invite-send'),
            label: 'Envoyer l’invitation',
            loading: _busy,
            onPressed: _busy ? null : () => _submit(data),
          ),
        ],
      ),
    ),
  );
}

/// « Invitation envoyée » : le message à transmettre à la personne.
class TeamNotifyPage extends ConsumerWidget {
  const TeamNotifyPage({super.key, required this.id});

  static const route = '$_teamRoute/invitations/:id/prevenir';
  static String routeFor(String id) => '$_teamRoute/invitations/$id/prevenir';

  final String id;

  Future<void> _whatsapp(BuildContext context, WidgetRef ref, String message) async {
    var ok = false;
    try {
      ok = await ref.read(externalLinkLauncherProvider)(Uri.https('wa.me', '/', {'text': message}));
    } catch (_) {}
    if (!ok && context.mounted) {
      MmToast.show(context, 'WhatsApp ne s’ouvre pas. Copiez le message.', kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => _InvitationGate(
    title: 'Invitation envoyée',
    id: id,
    builder: (i, data) => Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Invitation envoyée')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            ReturnHero(
              title: 'Prévenez ${i.email}',
              text: 'La personne accepte dans l’application, page Compte, avant le ${mmDate(i.expiresAt)}.',
            ),
            if (_mailNote(i) case final note?) ShopNote(icon: Icons.mail_outline, text: note),
            MmTile(
              title: 'Votre message',
              icon: Icons.chat_bubble_outline,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: MmColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(MmRadius.lg),
                  ),
                  child: SelectableText(i.message, style: const TextStyle(height: 1.5)),
                ),
                MmButton(
                  key: const ValueKey('notify-whatsapp'),
                  label: 'Envoyer par WhatsApp',
                  icon: Icons.chat_bubble_outline,
                  onPressed: () => _whatsapp(context, ref, i.message),
                ),
                MmButton(
                  key: const ValueKey('notify-copy'),
                  label: 'Copier le message',
                  icon: Icons.copy,
                  variant: MmButtonVariant.secondary,
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: i.message));
                    if (context.mounted) MmToast.show(context, 'Message copié.', kind: MmBannerKind.success);
                  },
                ),
              ],
            ),
            MmTile(
              children: [
                _Line(i.roles.length > 1 ? 'Rôles' : 'Rôle', data.names(i.roles)),
                if (i.invitedBy case final by?) _Line('Invitée par', by),
                _Line('Valable jusqu’au', mmDate(i.expiresAt)),
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          MmButton(
            key: const ValueKey('notify-done'),
            label: 'Terminé',
            variant: MmButtonVariant.secondary,
            onPressed: () => _backToTeam(context),
          ),
        ],
      ),
    ),
  );
}

/// Une invitation : ses dates et ses rôles ; la renvoyer ou l'annuler.
class TeamInvitationPage extends ConsumerWidget {
  const TeamInvitationPage({super.key, required this.id});

  static const route = '$_teamRoute/invitations/:id';
  static String routeFor(String id) => '$_teamRoute/invitations/$id';

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _InvitationGate(
    title: 'Invitation',
    id: id,
    builder: (i, data) => _InvitationForm(key: ValueKey(i.id), invitation: i, data: data),
  );
}

class _InvitationForm extends ConsumerStatefulWidget {
  const _InvitationForm({super.key, required this.invitation, required this.data});

  final SentInvitation invitation;
  final TeamRoles data;

  @override
  ConsumerState<_InvitationForm> createState() => _InvitationFormState();
}

class _InvitationFormState extends ConsumerState<_InvitationForm> {
  late final Set<String> _codes = {
    for (final c in widget.invitation.roles)
      if (widget.data.roles.any((r) => r.code == c)) c,
  };

  /// Les rôles de l'invitation d'abord.
  late final List<TeamRole> _roles = [
    ...widget.data.roles.where((r) => _codes.contains(r.code)),
    ...widget.data.roles.where((r) => !_codes.contains(r.code)),
  ];
  bool _busy = false;
  String? _error;

  Future<void> _resend() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await _send(context, ref, email: widget.invitation.email, codes: _codes, data: widget.data);
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Annuler l’invitation ?'),
        content: Text('${widget.invitation.email} ne pourra plus l’accepter.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Garder')),
          TextButton(
            key: const ValueKey('invitation-cancel-confirm'),
            style: TextButton.styleFrom(foregroundColor: MmColors.error),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Annuler l’invitation'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(adminUsersRepositoryProvider).cancelInvitation(widget.invitation.id);
      if (!mounted) return;
      MmToast.show(context, 'Invitation annulée.', kind: MmBannerKind.success);
      _backToTeam(context);
    } on AdminFailure catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.invitation;
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Invitation')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            MmTile(
              children: [
                Row(
                  spacing: 12,
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: i.expired ? MmColors.surfaceMuted : const Color(0xFFFEF3C7),
                      child: Icon(
                        Icons.mail_outline,
                        size: 20,
                        color: i.expired ? MmColors.inkMuted : const Color(0xFF92400E),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Text(i.email, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          MmStatusPill(
                            label: i.expired ? 'Expirée' : 'Invitation envoyée',
                            kind: i.expired ? MmPillKind.mute : MmPillKind.warn,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 1),
                _Line('Envoyée le', mmDateTime(i.createdAt)),
                _Line(i.expired ? 'Expirée le' : 'Valable jusqu’au', mmDateTime(i.expiresAt)),
                if (i.invitedBy case final by?) _Line('Invitée par', by),
                if (i.emailLabel case final mail?) _Line('E-mail', mail.replaceFirst('E-mail ', '')),
              ],
            ),
            _RolesTile(
              roles: _roles,
              selected: _codes,
              onChanged: _busy ? null : (code) => setState(() => _toggle(_codes, code)),
            ),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(MmRadius.lg),
              ),
              child: Row(
                spacing: 12,
                children: [
                  const Icon(Icons.schedule, size: 18, color: Color(0xFF92400E)),
                  Expanded(
                    child: Text(
                      i.expired
                          ? 'Renvoyer donne ${_days(widget.data.invitationDays)} de plus, avec les rôles cochés.'
                          : 'Renvoyer donne ${_days(widget.data.invitationDays)} à partir d’aujourd’hui, '
                                'avec les rôles cochés.',
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Color(0xFF92400E)),
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              key: const ValueKey('invitation-cancel'),
              style: TextButton.styleFrom(
                foregroundColor: MmColors.error,
                minimumSize: const Size.fromHeight(MmSizes.touchTarget),
              ),
              onPressed: _busy ? null : _cancel,
              child: const Text('Annuler l’invitation'),
            ),
          ],
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          if (_error != null) ...[MmBanner(kind: MmBannerKind.error, message: _error!), const SizedBox(height: 10)],
          MmButton(
            key: const ValueKey('invitation-resend'),
            label: 'Renvoyer l’invitation',
            loading: _busy,
            onPressed: _busy ? null : _resend,
          ),
        ],
      ),
    );
  }
}

/// Ce qui est arrivé à l'e-mail d'invitation ; null quand l'envoi par e-mail est coupé.
String? _mailNote(SentInvitation i) => switch (i.emailStatus) {
  'sent' => 'Un e-mail lui a aussi été envoyé.',
  'pending' => 'Un e-mail part aussi vers cette adresse.',
  'failed' => 'L’e-mail n’a pas pu partir : envoyez-lui ce message.',
  _ => null,
};

String _days(int n) => n > 1 ? '$n jours' : '$n jour';

void _toggle(Set<String> codes, String code) => codes.contains(code) ? codes.remove(code) : codes.add(code);

/// Rôles à cocher. Un rôle qu'on ne peut pas donner reste visible, avec un cadenas et la raison.
class _RolesTile extends StatelessWidget {
  const _RolesTile({required this.roles, required this.selected, required this.onChanged});

  final List<TeamRole> roles;
  final Set<String> selected;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) =>
      MmTile(title: 'Ses rôles', icon: Icons.person_outline, children: [for (final r in roles) _role(r)]);

  Widget _role(TeamRole r) {
    final on = selected.contains(r.code);
    // Un rôle interdit déjà coché peut encore être retiré.
    final enabled = onChanged != null && (r.grantable || on);
    final hint = r.grantable
        ? r.description
        : r.locked
        ? 'Seul un administrateur peut donner ce rôle'
        : 'Ce rôle a des droits que vous n’avez pas';
    void tap() => onChanged!(r.code);
    return Material(
      color: on ? MmColors.iconTint : MmColors.tile,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MmRadius.lg),
        side: BorderSide(color: on ? MmColors.primary : const Color(0xFFD1D5DB), width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: MergeSemantics(
        child: InkWell(
          key: ValueKey('role-${r.code}'),
          onTap: enabled ? tap : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 14, 6),
            child: Row(
              children: [
                Checkbox(
                  value: on,
                  activeColor: MmColors.primary,
                  checkColor: MmColors.onPrimary,
                  onChanged: enabled ? (_) => tap() : null,
                ),
                const SizedBox(width: 2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: r.grantable ? MmColors.ink : MmColors.inkMuted,
                        ),
                      ),
                      if (hint != null && hint.isNotEmpty)
                        Text(hint, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                    ],
                  ),
                ),
                if (!r.grantable) const Icon(Icons.lock_outline, size: 18, color: MmColors.inkMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    spacing: 12,
    children: [
      Text(label, style: const TextStyle(color: MmColors.inkMuted)),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
    ],
  );
}

/// Attend les rôles et la durée réglée avant d'ouvrir l'écran.
class _RolesGate extends ConsumerWidget {
  const _RolesGate({required this.title, required this.builder});

  final String title;
  final Widget Function(TeamRoles data) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(teamRolesProvider)) {
    AsyncValue(value: final v?) => builder(v),
    AsyncError(:final error) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: MmErrorState(
        message: mmErrorMessage(error, 'Chargement impossible.'),
        offline: mmIsOffline(error),
        onRetry: () => ref.invalidate(teamRolesProvider),
      ),
    ),
    _ => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: const MmListSkeleton(rows: 5, thumbnail: false),
    ),
  };
}

/// Attend aussi l'invitation ; elle a pu être acceptée, refusée ou annulée entre-temps.
class _InvitationGate extends ConsumerWidget {
  const _InvitationGate({required this.title, required this.id, required this.builder});

  final String title;
  final String id;
  final Widget Function(SentInvitation invitation, TeamRoles data) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _RolesGate(
    title: title,
    builder: (data) {
      final invitations = ref.watch(teamInvitationsProvider);
      final found = invitations.value?.where((i) => i.id == id).firstOrNull;
      if (found != null) return builder(found, data);
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: switch (invitations) {
          AsyncValue(hasValue: true, isLoading: false) => MmEmptyState(
            icon: Icons.mail_outline,
            title: 'Invitation introuvable',
            message: 'Elle a été acceptée, refusée ou annulée.',
            actionLabel: 'Retour à l’équipe',
            onAction: () => _backToTeam(context),
          ),
          AsyncError(:final error) => MmErrorState(
            message: mmErrorMessage(error, 'Chargement impossible.'),
            offline: mmIsOffline(error),
            onRetry: () => ref.invalidate(teamInvitationsProvider),
          ),
          _ => const MmListSkeleton(rows: 5, thumbnail: false),
        },
      );
    },
  );
}
