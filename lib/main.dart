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
