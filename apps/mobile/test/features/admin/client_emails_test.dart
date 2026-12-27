import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/admin/data/admin_email_repository.dart';
import 'package:burkibuy/features/admin/data/client_email_repository.dart';
import 'package:burkibuy/features/admin/presentation/admin_email_templates_page.dart';
import 'package:burkibuy/features/admin/presentation/client_email_settings.dart';
import 'package:burkibuy/features/customers/presentation/customer_emails_tile.dart';
import 'package:burkibuy/features/orders/data/admin_orders_repository.dart';

class _Settings extends Mock implements ClientEmailRepository {}

class _Templates extends Mock implements EmailTemplateRepository {}

ClientEmailSettings _settings() => ClientEmailSettings.fromJson({
  'enabled': false,
  'sender': 'notifications@burkibuy.com',
  'reply_to': null,
  'attach_receipt': true,
  'button_url': 'https://exemple.bf/burkibuy.apk',
  'button_label': 'Télécharger l’application',
  'daily_limit': 300,
  'usage': {'limit': 300, 'team': 0, 'orders': 61, 'promotions': 25, 'account': 26},
  'account_smtp': false,
  'configured': true,
  'events': [
    {'code': 'order.received', 'label': 'Commande reçue', 'group': 'orders', 'enabled': true},
    {'code': 'payment.received', 'label': 'Paiement reçu', 'group': 'orders', 'enabled': true},
    {'code': 'promo.announcement', 'label': 'Annonces de la boutique', 'group': 'promotions', 'enabled': false},
  ],
  'pending': 0,
});

void main() {
  tearDown(MmToast.hide);

  test('commande saisie (C1) : e-mail facultatif envoyé avec le client', () {
    const line = NewOrderLine(productId: 'p1', productName: 'T-shirt', variantId: 'v1', quantity: 1, totalFcfa: 5000);
    final d = const NewOrderDraft(
      phone: '76123456',
      lastName: 'Sawadogo',
    ).copyWith(lines: [line], email: ' fatou@test.bf ');
    expect(d.toParams()['p_customer'], {
      'phone': '76123456',
      'last_name': 'Sawadogo',
      'first_name': '',
      'email': 'fatou@test.bf',
    });
    final known = d.copyWith(customerId: () => 'c1', email: '');
    expect(known.toParams()['p_customer'], {'user_id': 'c1'});
    expect(FoundCustomer.fromJson({'id': 'c1', 'email': 'awa@test.bf'}).email, 'awa@test.bf');
  });

  testWidgets('console : quota du jour, envoi activé, annonces, enregistrement', (tester) async {
    final repo = _Settings();
    when(
      () => repo.save(
        enabled: any(named: 'enabled'),
        replyTo: any(named: 'replyTo'),
        attachReceipt: any(named: 'attachReceipt'),
        buttonUrl: any(named: 'buttonUrl'),
        buttonLabel: any(named: 'buttonLabel'),
        dailyLimit: any(named: 'dailyLimit'),
        events: any(named: 'events'),
      ),
    ).thenAnswer((_) async {});
    when(repo.get).thenAnswer((_) async => _settings());
    tester.view.physicalSize = const Size(1080, 5000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [clientEmailRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: Scaffold(body: ClientEmailSettingsView())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('112', findRichText: true), findsWidgets);
    expect(find.text('Compte 26 · Commandes 61 · Promotions 25 · Équipe 0'), findsOneWidget);
    expect(find.text('Paiement reçu (reçu PDF joint)'), findsOneWidget);
    expect(find.text('Clé SMTP à ajouter'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cmail-enabled')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('cmail-event-promo.announcement')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('cmail-reply')), 'contact@burkibuy.com');
    expect(find.text('https://exemple.bf/burkibuy.apk'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('cmail-button-label')), 'Télécharger BurkiBuy');
    await tester.tap(find.byKey(const ValueKey('cmail-save')));
    await tester.pumpAndSettle();
    verify(
      () => repo.save(
        enabled: true,
        replyTo: 'contact@burkibuy.com',
        attachReceipt: true,
        buttonUrl: 'https://exemple.bf/burkibuy.apk',
        buttonLabel: 'Télécharger BurkiBuy',
        dailyLimit: 300,
        events: {'order.received': true, 'payment.received': true, 'promo.announcement': true},
      ),
    ).called(1);
  });

  testWidgets('modèles des clients : bouton « Ouvrir l’application », e-mail coupé depuis le modèle', (tester) async {
    final repo = _Templates();
    when(repo.list).thenAnswer(
      (_) async => EmailTemplates.fromJson({
        'footer': '{{boutique.nom}}',
        'templates': [
          {
            'event': 'order.received',
            'label': 'Commande reçue',
            'group': 'Commandes',
            'enabled': true,
            'subject': 'Votre commande {{commande.numero}} est bien reçue',
            'body': 'Bonjour {{client.prenom}},',
            'show_button': true,
            'modified': false,
            'tags': [
              {'tag': 'client.prenom', 'family': 'client', 'label': 'Prénom'},
            ],
          },
        ],
      }),
    );
    when(() => repo.preview(any(), any(), any())).thenAnswer(
      (_) async => EmailPreview.fromJson({
        'subject': 'Votre commande BB-000131 est bien reçue',
        'body': 'Bonjour \uE000Awa\uE001,',
        'footer': 'BurkiBuy',
        'articles': null,
        'values': {'client.prenom': 'Awa'},
        'notice': 'Vous recevez cet e-mail parce que vous avez passé une commande.',
        'unsubscribe': false,
      }),
    );
    when(() => repo.setEnabled(any(), any())).thenAnswer((_) async {});
    tester.view.physicalSize = const Size(1080, 5000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [clientEmailTemplateRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(
          home: AdminEmailTemplatePage(event: 'order.received', kind: EmailKind.client),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bouton « Ouvrir l’application »'), findsOneWidget);
    expect(find.text('Ouvrir l’application'), findsOneWidget, reason: 'aperçu');
    expect(find.textContaining('parce que vous avez passé une commande'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tpl-enabled')));
    await tester.pumpAndSettle();
    verify(() => repo.setEnabled('order.received', false)).called(1);
  });

  testWidgets('fiche client : adresse, choix, e-mails envoyés ou non', (tester) async {
    final repo = _Settings();
    when(() => repo.customer('c1')).thenAnswer(
      (_) async => CustomerEmails.fromJson({
        'email': 'awa@test.bf',
        'source': 'compte',
        'orders': true,
        'promotions': false,
        'can_edit': false,
        'items': [
          {
            'created_at': '2026-12-17T09:42:00Z',
            'sent_at': '2026-12-17T09:42:00Z',
            'subject': 'Votre commande BB-000131 est bien reçue',
            'status': 'sent',
          },
          {
            'created_at': '2026-12-15T18:02:00Z',
            'label': 'De retour en stock',
            'status': 'skipped',
            'reason': 'Promotions coupées par le client',
          },
        ],
      }),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [clientEmailRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: CustomerEmailsTile(userId: 'c1')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('awa@test.bf · Commandes : oui · Promotions : non'), findsOneWidget);
    expect(find.text('Envoyé'), findsOneWidget);
    expect(find.text('Non envoyé : promotions coupées par le client'), findsOneWidget);
    expect(find.byKey(const ValueKey('customer-email-edit')), findsNothing);
  });
}
