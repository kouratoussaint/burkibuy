import 'package:flutter_test/flutter_test.dart';
import 'package:burkibuy/core/errors/error_reporter.dart';

void main() {
  test('erreurs envoyées une fois chacune, dix au plus par lancement, échec d\'envoi sans conséquence', () async {
    final sent = <String>[];
    final reporter = ErrorReporter((m, s, f) async {
      sent.add(m);
      if (m.contains('réseau')) throw Exception('hors connexion');
    });
    await reporter.report(StateError('a'), StackTrace.current);
    await reporter.report(StateError('a'), StackTrace.current);
    await reporter.report(Exception('réseau'), null);
    for (var i = 0; i < 20; i++) {
      await reporter.report(StateError('e$i'), null);
    }
    expect(sent.first, 'Bad state: a');
    expect(sent.where((m) => m == 'Bad state: a'), hasLength(1));
    expect(sent, hasLength(ErrorReporter.maxPerLaunch));
  });
}
