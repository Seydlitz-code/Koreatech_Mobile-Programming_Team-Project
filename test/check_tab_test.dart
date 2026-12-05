import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_search_app/library.dart';
import 'package:pdf_search_app/store.dart';
import 'package:pdf_search_app/ui/check_tab.dart';

void main() {
  final now = DateTime(2026, 12, 7, 9);
  const docs = [
    PdfDoc(id: 1, title: '인공지능개론', filePath: '', pageCount: 1, indexedPages: 1),
    PdfDoc(
      id: 2,
      title: '모바일프로그래밍',
      filePath: '',
      pageCount: 1,
      indexedPages: 1,
    ),
  ];
  CheckEntry e(
    String label,
    Understanding s, {
    int? doc,
    int dueInDays = 0,
    String source = 'self',
  }) => CheckEntry(
    label,
    s,
    now,
    docId: doc,
    page: doc == null ? null : 42,
    dueAt: now.add(Duration(days: dueInDays)),
    source: source,
  );

  Future<List<(String, List<String>)>> pump(
    WidgetTester tester,
    List<CheckEntry> checks,
  ) async {
    final quizzes = <(String, List<String>)>[];
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CheckTab(
            checks: checks,
            docs: docs,
            now: now,
            onAsk: (_) {},
            onChange: (_, _) {},
            onQuiz: (title, entries) =>
                quizzes.add((title, [for (final x in entries) x.label])),
          ),
        ),
      ),
    );
    return quizzes;
  }

  testWidgets('오늘 복습할 개념을 모으고 자료별로 묶는다', (tester) async {
    final quizzes = await pump(tester, [
      e('학습률', Understanding.unknown, doc: 1),
      e('기울기', Understanding.known, doc: 1, dueInDays: 3, source: 'quiz'),
      e('onPause', Understanding.unknown, doc: 2),
      e('옛 개념', Understanding.known, dueInDays: 7),
    ]);

    expect(find.text('4개 중 2개 이해'), findsOneWidget);
    expect(find.text('퀴즈로 확인 1 · 스스로 표시 3'), findsOneWidget);
    expect(find.text('오늘 복습할 개념 2개'), findsOneWidget);
    expect(find.text('인공지능개론 1 · 모바일프로그래밍 1'), findsOneWidget);
    expect(find.text('인공지능개론'), findsOneWidget);
    expect(find.text('모름 1 / 전체 2'), findsNWidgets(1));
    expect(find.text('기타'), findsOneWidget);
    expect(find.text('3일 뒤 복습 · 퀴즈로 확인 · 42쪽'), findsOneWidget);

    await tester.tap(find.text('복습 퀴즈 시작'));
    await tester.tap(find.text('이 자료로 퀴즈').first);
    expect(quizzes.map((x) => x.$1), ['복습 퀴즈', '인공지능개론 퀴즈']);
    expect(quizzes[0].$2, ['학습률', 'onPause']);
    expect(quizzes[1].$2, ['학습률', '기울기']);
  });

  testWidgets('복습할 것이 없으면 다음 복습 날짜를 알려 준다', (tester) async {
    await pump(tester, [e('기울기', Understanding.known, doc: 1, dueInDays: 2)]);

    expect(find.text('오늘 복습할 개념이 없어요'), findsOneWidget);
    expect(find.text('다음 복습: 12월 9일'), findsOneWidget);
    expect(find.text('복습 퀴즈 시작'), findsNothing);
  });
}
