import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/cash/admin_cash_page.dart';
import 'package:burkibuy/features/cash/cash_repository.dart';

class _Repo extends Mock implements CashRepository {}

void main() {
  late _Repo repo;
  setUp(() {
    repo = _Repo();
    when(() => repo.overview(day: any(named: 'day'))).thenAnswer(
      (_) async => (
        canManage: true,
        people: [
          CashPerson.fromJson({
            'user_id': 'u1',
            'name': 'Kaboré Issa',
            'held_fcfa': 10000,
            'day_cash_fcfa': 10000,
            'day_mobile_fcfa': 5000,
            'day_handed_fcfa': 0,
          }),
        ],
        handovers: const <CashHandover>[],
      ),
    );
    when(() => repo.recordHandover(any(), any(), any())).thenAnswer((_) async {});
  });
  tearDown(MmToast.hide);

  testWidgets('gérant : remise partielle enregistrée', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cashRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => const {'payments.void', 'payments.record'}),
        ],
        child: const MaterialApp(home: AdminCashPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Kaboré Issa'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('handover-u1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('handover-amount')), '8000');
    await tester.tap(find.byKey(const ValueKey('handover-save')));
    await tester.pumpAndSettle();
    verify(() => repo.recordHandover('u1', 8000, '')).called(1);
  });
}
