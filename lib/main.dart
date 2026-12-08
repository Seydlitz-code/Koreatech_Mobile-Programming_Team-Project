// [파일] lib/main.dart
// [역할] 앱 시작점. pdfrx·DB·자료함·검색 엔진·저장소·대학요람 시더를 만들어 연결하고,
//        테마를 입힌 MaterialApp으로 첫 화면(AppShell)을 띄운다.
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'db.dart';
import 'handbook_seeder.dart';
import 'library.dart';
import 'search.dart';
import 'store.dart';
import 'ui/app_shell.dart';
import 'ui/theme.dart';

/// [기능] pdfrx를 초기화하고 AppDb·PdfLibrary·AppStore·SearchEngine·HandbookSeeder를 만들어
///        PdfSearchApp에 넘긴 뒤 runApp으로 앱을 띄운다.
/// [UI/UX] 앱 아이콘을 누르면 곧바로 첫 화면이 뜨고, 대학요람 색인은 화면이 뜬 뒤 뒤에서 진행된다.
/// [이전] Flutter 엔진(앱 실행 시 진입점)
/// [이후] pdfrxFlutterInitialize(), AppDb.open(), PdfLibrary(), AppStore(), SearchEngine(),
///        HandbookSeeder(), runApp(→ PdfSearchApp)
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // pdfrx 3.x: 위젯보다 먼저 PdfDocument API(인덱서)를 쓰므로 미리 초기화한다.
  await pdfrxFlutterInitialize();

  final appDb = await AppDb.open();
  final docsDir = await getApplicationDocumentsDirectory();
  final library = PdfLibrary(
    appDb,
    storageDir: Directory(p.join(docsDir.path, 'pdfs')),
  );
  final store = AppStore(appDb);

  runApp(
    PdfSearchApp(
      appDb: appDb,
      library: library,
      engine: SearchEngine(appDb),
      store: store,
      // 함께 들어 있는 대학요람은 첫 화면이 뜬 뒤 뒤에서 색인한다.
      seeder: HandbookSeeder(
        library: library,
        store: store,
        load: rootBundle.load,
      ),
    ),
  );
}

/// [클래스] 앱 최상위 위젯. 공용 객체(DB·자료함·검색·저장소·시더)를 받아 AppShell에 전달한다.
class PdfSearchApp extends StatelessWidget {
  const PdfSearchApp({
    super.key,
    required this.appDb,
    required this.library,
    required this.engine,
    required this.store,
    this.seeder,
  });

  final AppDb appDb;
  final PdfLibrary library;
  final SearchEngine engine;
  final AppStore store;
  final HandbookSeeder? seeder;

  /// [기능] 라이트·다크 테마와 앱 제목을 정한 MaterialApp을 만들고 홈을 AppShell로 둔다.
  /// [UI/UX] 시스템 밝기 설정에 맞춰 밝은/어두운 테마로 앱 전체 화면(하단 탭 셸)을 보여 준다.
  /// [이전] Flutter 프레임워크(위젯 생성 시), main()의 runApp()
  /// [이후] buildTheme(), AppShell(→ 앱 셸 화면)
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PDF 검색 도우미',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: AppShell(
        appDb: appDb,
        library: library,
        engine: engine,
        store: store,
        seeder: seeder,
      ),
    );
  }
}
