import 'package:flutter_smart_unused_assets_check_example/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('example shows classification sections', (tester) async {
    await tester.pumpWidget(const UnusedAssetsCheckExampleApp());
    await tester.pump();
    expect(find.textContaining('USED'), findsOneWidget);
    expect(find.textContaining('UNUSED'), findsOneWidget);
  });
}
