import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/main.dart';

void main() {
  testWidgets('the first screen says Sanguity', (tester) async {
    await tester.pumpWidget(const SanguityApp());
    expect(find.text('Sanguity'), findsOneWidget);
  });
}
