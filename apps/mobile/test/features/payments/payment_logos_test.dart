import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:burkibuy/features/payments/payment_logos.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('logos officiels déclarés et présents', () async {
    expect(PaymentLogos.of('orange_money'), PaymentLogos.orangeIcon);
    expect(PaymentLogos.of('moov_money', full: true), PaymentLogos.moovFull);
    expect(PaymentLogos.of('cash'), isNull);
    for (final p in [PaymentLogos.orangeIcon, PaymentLogos.orangeFull, PaymentLogos.moovIcon, PaymentLogos.moovFull]) {
      expect((await rootBundle.load(p)).lengthInBytes, greaterThan(1000), reason: p);
    }
  });

  testWidgets('logo lu par TalkBack', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MobileMoneyLogo(code: 'moov_money')));
    expect(find.bySemanticsLabel('Moov Money'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });
}
