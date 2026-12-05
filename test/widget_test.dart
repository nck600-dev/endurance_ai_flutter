import 'package:flutter_test/flutter_test.dart';
import 'package:endurance_ai_flutter/main.dart';

void main() {
testWidgets('EnduranceAI smoke test', (WidgetTester tester) async {
await tester.pumpWidget(const EnduranceAiApp());
expect(find.text('運動動態'), findsOneWidget);
});
}