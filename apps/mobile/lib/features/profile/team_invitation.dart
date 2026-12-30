import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_button.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart' show mmErrorMessage;
import '../../design_system/tokens.g.dart';
import '../admin/data/admin_users_repository.dart' show mapAdminError;

/// Invitation reçue dans l'équipe de BurkiBuy (B20) : null quand il n'y en a pas.
typedef TeamInvitation = ({String id, List<String> roles});

class TeamInvitationRepository {
  TeamInvitationRepository(this._ref);
  final Ref _ref;

  Future<TeamInvitation?> mine() async {
    final client = _ref.read(supabaseClientProvider);
    final user = client.auth.currentUser;
    if (user == null || user.isAnonymous) return null;
    final j = await client.rpc<dynamic>('my_team_invitation');
    if (j is! Map) return null;
    return (id: j['id'] as String, roles: List<String>.from(j['roles'] as List? ?? const []));
  }

  Future<void> answer(String id, {required bool accept}) async {
    try {
      await _ref
          .read(supabaseClientProvider)
          .rpc<dynamic>('answer_team_invitation', params: {'p_id': id, 'p_accept': accept});
    } catch (e) {
      throw mapAdminError(e);
    }
  }
}

final teamInvitationRepositoryProvider = Provider<TeamInvitationRepository>(TeamInvitationRepository.new);

final teamInvitationProvider = FutureProvider.autoDispose<TeamInvitation?>(
  (ref) => ref.watch(teamInvitationRepositoryProvider).mine(),
);

/// Mon compte : répondre à une invitation. Rien pendant le chargement, hors connexion ou sans invitation.
class TeamInvitationCard extends ConsumerStatefulWidget {
  const TeamInvitationCard({super.key, required this.onAccepted});

  /// Recharge les droits : l'entrée « Console d'administration » apparaît.
  final VoidCallback onAccepted;

  @override
  ConsumerState<TeamInvitationCard> createState() => _TeamInvitationCardState();
}

class _TeamInvitationCardState extends ConsumerState<TeamInvitationCard> {
  bool _busy = false;

  Future<void> _answer(String id, {required bool accept}) async {
    setState(() => _busy = true);
    try {
      await ref.read(teamInvitationRepositoryProvider).answer(id, accept: accept);
      if (!mounted) return;
      ref.invalidate(teamInvitationProvider);
      if (accept) widget.onAccepted();
      MmToast.show(
        context,
        accept ? 'Bienvenue dans l’équipe BurkiBuy.' : 'Invitation refusée.',
        kind: MmBannerKind.success,
      );
    } catch (e) {
      if (!mounted) return;
      ref.invalidate(teamInvitationProvider);
      MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final invitation = ref.watch(teamInvitationProvider).value;
    if (invitation == null) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('team-invitation'),
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Rejoignez l’équipe BurkiBuy',
            style: TextStyle(
              fontFamily: MmFonts.heading,
              fontWeight: FontWeight.w700,
              fontSize: 16,
              color: MmColors.highlight,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            invitation.roles.length > 1
                ? 'Vos rôles : ${invitation.roles.join(', ')}'
                : 'Votre rôle : ${invitation.roles.join()}',
            style: const TextStyle(color: MmColors.onPrimary),
          ),
          const SizedBox(height: 12),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: MmButton(
                  key: const ValueKey('invitation-refuse'),
                  label: 'Refuser',
                  variant: MmButtonVariant.secondary,
                  onPressed: _busy ? null : () => _answer(invitation.id, accept: false),
                ),
              ),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('invitation-accept'),
                  style: FilledButton.styleFrom(
                    backgroundColor: MmColors.brandYellow,
                    foregroundColor: MmColors.ink,
                    minimumSize: const Size.fromHeight(MmSizes.touchTarget),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md)),
                  ),
                  onPressed: _busy ? null : () => _answer(invitation.id, accept: true),
                  child: const Text('Accepter', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
