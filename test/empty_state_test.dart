import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_search_app/ui/common.dart';

void main() {
  testWidgets('빈 화면을 Scaffold body에 바로 놓아도 가로 가운데에 온다', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: EmptyState(icon: Icons.delete_outline, message: '비어 있습니다.'),
        ),
      ),
    );

    final screen = tester.getSize(find.byType(Scaffold)).width;
    expect(tester.getCenter(find.byIcon(Icons.delete_outline)).dx, screen / 2);
    expect(tester.getCenter(find.text('비어 있습니다.')).dx, screen / 2);
  });
}
