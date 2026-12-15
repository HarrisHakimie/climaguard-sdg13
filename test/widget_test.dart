import 'package:flutter_test/flutter_test.dart';
import 'package:climaguard/main.dart';

void main() {
  testWidgets('ClimaGuard smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const ClimaGuardApp());
    expect(find.text('ClimaGuard • SDG 13'), findsOneWidget);
  });
}
