import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_search_app/db.dart';
import 'package:pdf_search_app/handbook_seeder.dart';
import 'package:pdf_search_app/library.dart';
import 'package:pdf_search_app/store.dart';

import 'fake_indexer.dart';

void main() {
  late AppDb appDb;
  late Directory storage;
  late FakeIndexer indexer;
  late PdfLibrary library;
  late AppStore store;
  late List<String> loaded;

  setUp(() async {
    appDb = AppDb.inMemory();
    storage = await Directory.systemTemp.createTemp('handbook_seeder_test');
    indexer = FakeIndexer(appDb);
    library = PdfLibrary(appDb, storageDir: storage, indexer: indexer);
    store = AppStore(appDb);
    loaded = [];
  });

  tearDown(() async {
    appDb.db.dispose();
    if (await storage.exists()) await storage.delete(recursive: true);
  });

  int handbookId() => library.builtIn(FolderKind.handbook).id;

  /// 애셋마다 내용이 다른 가짜 파일을 돌려준다.
  Future<ByteData> load(String asset) async {
    loaded.add(asset);
    return ByteData.sublistView(Uint8List.fromList(asset.codeUnits));
  }

  HandbookSeeder seeder({
    AssetLoader? loader,
    List<BundledHandbook> handbooks = const [
      BundledHandbook(2025),
      BundledHandbook(2026),
    ],
  }) => HandbookSeeder(
    library: library,
    store: store,
    load: loader ?? load,
    handbooks: handbooks,
  );

  test('함께 들어 있는 요람은 2021~2026학년도 여섯 권이고 실제 파일이 있다', () {
    expect(HandbookSeeder.bundled.map((h) => h.year), [
      2021,
      2022,
      2023,
      2024,
      2025,
      2026,
    ]);
    for (final h in HandbookSeeder.bundled) {
      expect(h.title, '${h.year}학년도 대학요람');
      expect(File(h.asset).existsSync(), isTrue, reason: h.asset);
    }
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- assets/handbook/'));
  });

  test('처음 실행하면 대학요람 폴더에 깔끔한 제목으로 넣는다', () async {
    final s = seeder();
    expect(s.pending().map((h) => h.year), [2025, 2026]);

    final started = <String>[];
    final progress = <(int, int)>[];
    final count = await s.run(
      onStart: (h, index, count) => started.add('${h.title} $index/$count'),
      onProgress: (done, total) => progress.add((done, total)),
    );

    expect(count, 2);
    expect(started, ['2025학년도 대학요람 1/2', '2026학년도 대학요람 2/2']);
    expect(progress, [(3, 3), (3, 3)]);
    expect(loaded, [
      'assets/handbook/handbook_2025.pdf',
      'assets/handbook/handbook_2026.pdf',
    ]);
    final docs = library.documents();
    expect(docs.map((d) => d.title), ['2026학년도 대학요람', '2025학년도 대학요람']);
    expect(docs.every((d) => d.folderId == handbookId()), isTrue);
    expect(docs.every((d) => d.isIndexed), isTrue);
    expect(s.pending(), isEmpty);
    expect(s.deleted(), isEmpty);
  });

  test('대학요람 폴더는 이름이 아니라 종류로 찾는다', () async {
    // 사용자가 '대학요람'과 헷갈리는 이름의 폴더를 만들어도 기본 폴더에 넣는다.
    final course = library.createFolder('대학요람 정리');
    appDb.db.execute("UPDATE folder SET name = '요람' WHERE kind = 'handbook'");

    await seeder().run();

    expect(
      library.documents().every((d) => d.folderId == handbookId()),
      isTrue,
    );
    expect(library.documents().any((d) => d.folderId == course.id), isFalse);
  });

  test('한 번 넣은 뒤에는 애셋을 다시 읽지 않는다', () async {
    await seeder().run();
    loaded.clear();

    // 앱을 다시 켠 것처럼 새로 만든다.
    final again = seeder();
    expect(again.pending(), isEmpty);
    expect(await again.run(), 0);

    expect(loaded, isEmpty);
    expect(library.documents().length, 2);
  });

  test('사용자가 지운 요람은 다시 넣지 않는다', () async {
    await seeder().run();
    final removed = library.documents().firstWhere(
      (d) => d.title == '2025학년도 대학요람',
    );
    await library.remove(removed);
    loaded.clear();

    final again = seeder();
    expect(again.pending(), isEmpty);
    expect(again.deleted().map((h) => h.year), [2025]);
    await again.run();

    expect(loaded, isEmpty);
    expect(library.documents().map((d) => d.title), ['2026학년도 대학요람']);
  });

  test('restoreDeleted() 뒤에는 지운 요람만 다시 넣는다', () async {
    await seeder().run();
    await library.remove(
      library.documents().firstWhere((d) => d.title == '2025학년도 대학요람'),
    );
    loaded.clear();

    final again = seeder()..restoreDeleted();
    expect(again.pending().map((h) => h.year), [2025]);
    await again.run();

    expect(loaded, ['assets/handbook/handbook_2025.pdf']);
    expect(library.documents().map((d) => d.title).toSet(), {
      '2025학년도 대학요람',
      '2026학년도 대학요람',
    });
    expect(again.deleted(), isEmpty);
  });

  test('다른 폴더로 옮긴 요람은 그대로 두고 다시 넣지 않는다', () async {
    await seeder().run();
    library.move(
      library.documents().first,
      library.builtIn(FolderKind.lecture),
    );
    loaded.clear();

    final again = seeder();
    expect(again.pending(), isEmpty);
    expect(again.deleted(), isEmpty);
    await again.run();

    expect(loaded, isEmpty);
    expect(
      library.documents().first.folderId,
      library.builtIn(FolderKind.lecture).id,
    );
  });

  test('색인 도중 꺼졌으면 다음 실행에서 같은 문서를 이어서 색인한다', () async {
    indexer.failAfter = 1;
    final first = seeder(handbooks: const [BundledHandbook(2026)]);
    expect(await first.run(), 0);

    final half = library.documents().single;
    expect(half.title, '2026학년도 대학요람');
    expect(half.indexedPages, 1);
    expect(half.isIndexed, isFalse);

    indexer.failAfter = null;
    final again = seeder(handbooks: const [BundledHandbook(2026)]);
    expect(again.pending().map((h) => h.year), [2026]);
    expect(await again.run(), 1);

    final doc = library.documents().single;
    expect(doc.id, half.id);
    expect(doc.isIndexed, isTrue);
    expect(doc.folderId, handbookId());
    expect(storage.listSync().length, 1); // 사본도 하나만 남는다.
    expect(again.pending(), isEmpty);
  });

  test('넣은 기록이 있는데 색인이 덜 됐으면 애셋 없이 이어서 색인한다', () async {
    await seeder(handbooks: const [BundledHandbook(2026)]).run();
    final doc = library.documents().single;
    appDb.db.execute('UPDATE document SET indexed_pages = 1');
    loaded.clear();
    indexer.registered.clear();

    final again = seeder(handbooks: const [BundledHandbook(2026)]);
    expect(again.pending().map((h) => h.year), [2026]);
    expect(await again.run(), 1);

    expect(loaded, isEmpty);
    expect(indexer.registered, [doc.filePath]);
    expect(library.documents().single.isIndexed, isTrue);
  });

  test('한 권을 읽지 못해도 나머지는 넣고, 못 넣은 권은 다음에 다시 시도한다', () async {
    Future<ByteData> flaky(String asset) =>
        asset.contains('2025') ? Future.error(StateError('없음')) : load(asset);

    final s = seeder(loader: flaky);
    expect(await s.run(), 1);

    expect(library.documents().map((d) => d.title), ['2026학년도 대학요람']);
    expect(s.pending().map((h) => h.year), [2025]);
  });

  test('이미 돌고 있으면 겹쳐서 돌지 않는다', () async {
    final s = seeder();
    final first = s.run();
    expect(s.isRunning, isTrue);
    expect(await s.run(), 0);
    expect(await first, 2);
    expect(s.isRunning, isFalse);
    expect(library.documents().length, 2);
  });
}
