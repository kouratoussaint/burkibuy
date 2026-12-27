import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../data/admin_email_repository.dart';
import '../data/client_email_repository.dart';
import '../../../design_system/components/mm_v2.dart';

/// Paramètres › E-mails aux clients (D96, maquette EC-M-Console) : envoi, quota Brevo du jour, e-mails activés,
/// modèles, e-mails de compte.
class ClientEmailSettingsView extends ConsumerWidget {
  const ClientEmailSettingsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(clientEmailProvider)) {
    AsyncData(:final value) => _ClientEmailForm(initial: value),
    AsyncError(:final error) => Padding(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      child: MmBanner(kind: MmBannerKind.error, message: mmErrorMessage(error, 'Chargement impossible.')),
    ),
    _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
  };
}

class _ClientEmailForm extends ConsumerStatefulWidget {
  const _ClientEmailForm({required this.initial});

  final ClientEmailSettings initial;

  @override
  ConsumerState<_ClientEmailForm> createState() => _ClientEmailFormState();
}

class _ClientEmailFormState extends ConsumerState<_ClientEmailForm> {
  late bool _enabled = widget.initial.enabled;
  late bool _attach = widget.initial.attachReceipt;
  late final _replyTo = TextEditingController(text: widget.initial.replyTo ?? '');
  late final _buttonLabel = TextEditingController(text: widget.initial.buttonLabel);
  late final _buttonUrl = TextEditingController(text: widget.initial.buttonUrl ?? '');
  late final _limit = TextEditingController(text: '${widget.initial.dailyLimit}');
  late final _events = {for (final e in widget.initial.events) e.code: e.enabled};
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _replyTo.dispose();
    _buttonLabel.dispose();
    _buttonUrl.dispose();
    _limit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final limit = int.tryParse(_limit.text.trim()) ?? 0;
    if (limit < 1) {
      setState(() => _error = 'E-mails par jour : un nombre entier positif.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(clientEmailRepositoryProvider)
          .save(
            enabled: _enabled,
            replyTo: _replyTo.text,
            attachReceipt: _attach,
            buttonUrl: _buttonUrl.text,
            buttonLabel: _buttonLabel.text,
            dailyLimit: limit,
            events: _events,
          );
      ref.invalidate(clientEmailProvider);
      ref.invalidate(clientEmailTemplatesProvider);
      if (mounted) MmToast.show(context, 'Réglages des e-mails aux clients enregistrés.', kind: MmBannerKind.success);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.initial;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: MmColors.inkMuted);
    final u = s.usage;
    double share(int n) => s.dailyLimit <= 0 ? 0 : (n / s.dailyLimit).clamp(0, 1).toDouble();
    Widget group(String code, String title, String pill, Color bg, Color fg) => MmTile(
      children: [
        Row(
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(width: 8),
            _Pill(pill, bg: bg, fg: fg),
          ],
        ),
        for (final e in s.events.where((e) => e.group == code))
          SwitchListTile(
            key: ValueKey('cmail-event-${e.code}'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              e.code == 'payment.received' && _attach ? '${e.label} (reçu PDF joint)' : e.label,
              style: const TextStyle(fontSize: 14),
            ),
            value: _events[e.code] ?? true,
            activeThumbColor: Colors.white,
            activeTrackColor: MmColors.success,
            onChanged: (v) => setState(() => _events[e.code] = v),
          ),
      ],
    );
    return ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        if (!s.configured) ...[
          const MmBanner(
            kind: MmBannerKind.info,
            message:
                'Envoi pas encore activé : la clé API Brevo doit être ajoutée au secret GitHub « BREVO_API_KEY ». '
                'Les réglages peuvent être faits dès maintenant.',
          ),
          const SizedBox(height: MmSpace.s3),
        ],
        MmTile(
          children: [
            SwitchListTile(
              key: const ValueKey('cmail-enabled'),
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.send_outlined),
              title: const Text('Envoyer des e-mails aux clients', style: TextStyle(fontWeight: FontWeight.w700)),
              value: _enabled,
              activeThumbColor: Colors.white,
              activeTrackColor: MmColors.success,
              onChanged: (v) => setState(() => _enabled = v),
            ),
            Text('Expéditeur : ${s.sender == null ? '—' : 'BurkiBuy <${s.sender}>'}', style: muted),
            const SizedBox(height: MmSpace.s2),
            TextField(
              key: const ValueKey('cmail-reply'),
              controller: _replyTo,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Répondre à (facultatif)', hintText: 'contact@burkibuy.com'),
            ),
            const SizedBox(height: MmSpace.s2),
            TextField(
              key: const ValueKey('cmail-button-label'),
              controller: _buttonLabel,
              maxLength: 40,
              decoration: const InputDecoration(labelText: 'Texte du bouton', counterText: ''),
            ),
            const SizedBox(height: MmSpace.s2),
            TextField(
              key: const ValueKey('cmail-button-url'),
              controller: _buttonUrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Lien du bouton', hintText: 'https://…'),
            ),
            Text(
              'Par défaut, le téléchargement de l’APK Android. Vide : le lien de l’application (Partage).',
              style: muted,
            ),
          ],
        ),
        const SizedBox(height: MmSpace.s3),
        MmTile(
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Quota Brevo du jour', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                ),
                _Pill(
                  s.dailyLimit == 300 ? 'Offre gratuite' : '${s.dailyLimit} par jour',
                  bg: const Color(0xFFE8F0FE),
                  fg: const Color(0xFF1D4ED8),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${s.usedToday}',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                  ),
                  TextSpan(text: ' / ${s.dailyLimit}', style: muted),
                ],
              ),
              key: const ValueKey('cmail-quota'),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 8,
                child: Row(
                  children: [
                    for (final (n, c) in [
                      (u.account, MmColors.ink),
                      (u.orders, MmColors.primary),
                      (u.promotions, const Color(0xFF6D28D9)),
                      (u.team, const Color(0xFF1D4ED8)),
                    ])
                      if (n > 0)
                        Expanded(
                          flex: (share(n) * 1000).round().clamp(1, 1000),
                          child: ColoredBox(color: c),
                        ),
                    Expanded(
                      flex: ((1 - share(s.usedToday)) * 1000).round().clamp(1, 1000),
                      child: const ColoredBox(color: MmColors.surfaceMuted),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Compte ${u.account} · Commandes ${u.orders} · Promotions ${u.promotions} · Équipe ${u.team}',
              style: muted,
            ),
            Text('Promotions reportées au lendemain si le quota est atteint.', style: muted),
            const SizedBox(height: MmSpace.s2),
            TextField(
              key: const ValueKey('cmail-limit'),
              controller: _limit,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'E-mails par jour',
                helperText: 'À changer si vous passez à une offre Brevo payante.',
              ),
            ),
          ],
        ),
        const SizedBox(height: MmSpace.s3),
        group('orders', 'Commandes', 'activé par défaut', const Color(0xFFDCFCE7), const Color(0xFF14532D)),
        const SizedBox(height: MmSpace.s3),
        group('promotions', 'Promotions', 'coupé par défaut', const Color(0xFFFEF3C7), const Color(0xFF92400E)),
        const SizedBox(height: MmSpace.s3),
        MmTile(
          children: [
            SwitchListTile(
              key: const ValueKey('cmail-attach'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Joindre le reçu PDF à « Paiement reçu »'),
              value: _attach,
              activeThumbColor: Colors.white,
              activeTrackColor: MmColors.success,
              onChanged: (v) => setState(() => _attach = v),
            ),
            ListTile(
              key: const ValueKey('cmail-templates'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.edit_note),
              title: const Text('Modifier les modèles', style: TextStyle(fontWeight: FontWeight.w700)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(EmailKind.client.route),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.lock_outline),
              title: const Text('E-mails de compte', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                'Confirmation d’adresse, mot de passe : en français avec le logo, envoyés par Brevo quand le SMTP '
                'Brevo est réglé dans Supabase.',
                style: muted,
              ),
              trailing: s.accountSmtp
                  ? const _Pill('Brevo', bg: Color(0xFFDCFCE7), fg: Color(0xFF14532D))
                  : const _Pill('Clé SMTP à ajouter', bg: Color(0xFFFEF3C7), fg: Color(0xFF92400E)),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: MmSpace.s3),
          MmBanner(kind: MmBannerKind.error, message: _error!),
        ],
        const SizedBox(height: MmSpace.s3),
        MmButton(
          key: const ValueKey('cmail-save'),
          label: 'Enregistrer',
          icon: Icons.check,
          loading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {required this.bg, required this.fg});

  final String text;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
    child: Text(
      text,
      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg),
    ),
  );
}
