import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'db.dart';
import 'library.dart';
import 'search.dart';
import 'store.dart';
import 'ui/app_shell.dart';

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

  runApp(
    PdfSearchApp(
      appDb: appDb,
      library: library,
      engine: SearchEngine(appDb),
      store: AppStore(appDb),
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
  });

  final AppDb appDb;
  final PdfLibrary library;
  final SearchEngine engine;
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF426B9C);
    return MaterialApp(
      title: 'PDF 검색 도우미',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark),
      home: AppShell(
        appDb: appDb,
        library: library,
        engine: engine,
        store: store,
      ),
    );
  }
}
