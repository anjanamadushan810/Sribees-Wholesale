import 'package:flutter_test/flutter_test.dart';
import 'package:sribees_wholesale/main.dart';

void main() {
  testWidgets('shows the app name', (tester) async {
    await tester.pumpWidget(const SribeesWholesaleApp());

    expect(find.text('Sribees Wholesale'), findsOneWidget);
  });
}
