import 'package:flutter_test/flutter_test.dart';
import 'package:campus_fall_detection/app.dart';

void main() {
  testWidgets('登入頁正常顯示', (tester) async {
    await tester.pumpWidget(const CampusFallDetectionApp());

    expect(find.text('校園跌倒警報系統'), findsOneWidget);
    expect(find.text('登入'), findsOneWidget);
  });
}
