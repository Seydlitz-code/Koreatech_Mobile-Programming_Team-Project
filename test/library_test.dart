import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdf_search_app/db.dart';
import 'package:pdf_search_app/library.dart';

import 'fake_indexer.dart';

void main() {
  late AppDb appDb;
  late Directory storage;
  late PdfLibrary library;

  setUp(() async {
    appDb = AppDb.inMemory();
    storage = await Directory.systemTemp.createTemp('pdf_library_test');
    library = PdfLibrary(appDb, storageDir: storage);
  });

  tearDown(() async {
    appDb.db.dispose();
    if (await storage.exists()) await storage.delete(recursive: true);
  });

  int insertDoc(String path, {int pages = 3, int indexed = 3}) {
    appDb.db.execute(
      'INSERT INTO document (title, file_path, file_hash, page_count, indexed_pages) '
      'VALUES (?, ?, ?, ?, ?)',
      [p.basenameWithoutExtension(path), path, path, pages, indexed],
    );
    return appDb.db.lastInsertRowId;
  }

  test('documents()는 최근 등록 순으로 색인 상태와 함께 돌려준다', () {
    insertDoc('/a/첫번째.pdf');
    insertDoc('/a/두번째.pdf', pages: 10, indexed: 4);

    final docs = library.documents();
    expect(docs.map((d) => d.title), ['두번째', '첫번째']);
    expect(docs.first.isIndexed, isFalse);
    expect(docs.last.isIndexed, isTrue);
  });

  test('페이지 수를 아직 모르면 색인 완료가 아니다', () {
    insertDoc('/a/x.pdf', pages: 0, indexed: 0);
    expect(library.documents().single.isIndexed, isFalse);
  });

  test('색인은 끝났지만 글자가 한 쪽도 없으면 스캔본으로 표시한다', () {
    insertDoc('/a/scan.pdf', pages: 2, indexed: 2);
    insertDoc('/a/text.pdf', pages: 2, indexed: 2);
    appDb.db.execute(
      'INSERT INTO chunk (doc_id, page_no, text, compact) '
      "SELECT id, 1, '본문', '본문' FROM document WHERE title = 'text'",
    );

    final docs = {for (final d in library.documents()) d.title: d};
    expect(docs['scan']!.isScanned, isTrue);
    expect(docs['text']!.isScanned, isFalse);
  });

  test('remove()는 보관 폴더의 사본과 청크까지 지운다', () async {
    final dir = await Directory(p.join(storage.path, '1')).create();
    final file = await File(p.join(dir.path, 'a.pdf')).writeAsString('pdf');
    final id = insertDoc(file.path);
    appDb.db.execute(
      "INSERT INTO chunk (doc_id, page_no, text, compact) VALUES (?, 1, 't', 't')",
      [id],
    );

    await library.remove(library.documents().single);

    expect(library.documents(), isEmpty);
    expect(appDb.db.select('SELECT * FROM chunk'), isEmpty);
    expect(await dir.exists(), isFalse);
  });

  test('remove()는 보관 폴더 밖의 원본 파일은 건드리지 않는다', () async {
    final outside = await Directory.systemTemp.createTemp('pdf_outside');
    addTearDown(() => outside.delete(recursive: true));
    final file = await File(p.join(outside.path, 'a.pdf')).writeAsString('pdf');
    insertDoc(file.path);

    await library.remove(library.documents().single);

    expect(await file.exists(), isTrue);
  });

  DocFolder handbook() => library.builtIn(FolderKind.handbook);
  DocFolder lecture() => library.builtIn(FolderKind.lecture);

  test('문서는 기본으로 강의 자료에 있고 move()로 폴더를 옮긴다', () {
    insertDoc('/a/x.pdf');
    final course = library.createFolder('자료구조');
    expect(library.documents().single.folderId, lecture().id);

    library.move(library.documents().single, handbook());
    expect(library.documents().single.folderId, handbook().id);

    library.move(library.documents().single, course);
    expect(library.documents().single.folderId, course.id);
  });

  group('폴더', () {
    Matcher throwsFolderError(String part) => throwsA(
      isA<FolderException>().having(
        (e) => e.message,
        'message',
        contains(part),
      ),
    );

    test('기본 폴더가 먼저, 만든 폴더는 만든 순서로 온다', () {
      library.createFolder('자료구조');
      library.createFolder(' 모바일프로그래밍 ');

      final folders = library.folders();
      expect(folders.map((f) => (f.name, f.kind)), [
        ('대학요람', FolderKind.handbook),
        ('강의 자료', FolderKind.lecture),
        ('자료구조', FolderKind.course),
        ('모바일프로그래밍', FolderKind.course),
      ]);
      expect(folders.map((f) => f.isBuiltIn), [true, true, false, false]);
    });

    test('빈 이름, 너무 긴 이름, 띄어쓰기·대소문자만 다른 이름은 만들 수 없다', () {
      library.createFolder('Mobile 프로그래밍');

      expect(() => library.createFolder('   '), throwsFolderError('입력'));
      expect(
        () => library.createFolder('가' * (PdfLibrary.maxFolderName + 1)),
        throwsFolderError('자까지'),
      );
      expect(
        () => library.createFolder('mobile프로그래밍'),
        throwsFolderError('이미'),
      );
      expect(() => library.createFolder('강의자료'), throwsFolderError('이미'));
      expect(() => library.createFolder('대학요람'), throwsFolderError('이미'));
      expect(library.folders().length, 3);
      expect(library.folderNameError('자료구조'), isNull);
      expect(
        library.createFolder('가' * PdfLibrary.maxFolderName).id,
        isPositive,
      );
    });

    test('이름을 바꾼다. 자기 이름과 겹치는 것은 되고 다른 폴더와는 안 된다', () {
      final a = library.createFolder('자료구조');
      library.createFolder('알고리즘');

      expect(library.renameFolder(a, '자료 구조').name, '자료 구조');
      expect(library.folders()[2].name, '자료 구조');
      expect(() => library.renameFolder(a, '알고리즘'), throwsFolderError('이미'));
      expect(() => library.renameFolder(a, ''), throwsFolderError('입력'));
      expect(library.folders()[2].name, '자료 구조');
    });

    test('폴더를 지우면 들어 있던 문서는 강의 자료로 옮겨진다', () {
      final course = library.createFolder('자료구조');
      insertDoc('/a/x.pdf');
      insertDoc('/a/y.pdf');
      for (final d in library.documents()) {
        library.move(d, d.title == 'x' ? course : handbook());
      }

      library.deleteFolder(course);

      expect(library.folders().map((f) => f.name), ['대학요람', '강의 자료']);
      expect(
        {for (final d in library.documents()) d.title: d.folderId},
        {'x': lecture().id, 'y': handbook().id},
      );
    });

    test('기본 폴더는 이름을 바꾸거나 지울 수 없다', () {
      for (final f in [handbook(), lecture()]) {
        expect(() => library.renameFolder(f, '새 이름'), throwsFolderError('기본'));
        expect(() => library.deleteFolder(f), throwsFolderError('기본'));
      }
      expect(library.folders().map((f) => f.name), ['대학요람', '강의 자료']);
    });
  });

  group('importPdf', () {
    late FakeIndexer indexer;

    setUp(() {
      indexer = FakeIndexer(appDb);
      library = PdfLibrary(appDb, storageDir: storage, indexer: indexer);
    });

    test('고른 폴더에 파일 이름을 제목으로 넣는다', () async {
      final course = library.createFolder('자료구조');
      await library.importPdf('강의1.pdf', Stream.value('a'.codeUnits));
      await library.importPdf(
        '요람.pdf',
        Stream.value('b'.codeUnits),
        folderId: handbook().id,
      );
      await library.importPdf(
        '트리.pdf',
        Stream.value('c'.codeUnits),
        folderId: course.id,
      );

      final docs = library.documents();
      expect(docs.map((d) => (d.title, d.folderId)), [
        ('트리', course.id),
        ('요람', handbook().id),
        ('강의1', lecture().id),
      ]);
      expect(docs.every((d) => d.isIndexed), isTrue);
    });

    test('제목을 주면 파일 이름 대신 쓴다', () async {
      await library.importPdf(
        'handbook_2026.pdf',
        Stream.value('a'.codeUnits),
        title: '2026학년도 대학요람',
        folderId: handbook().id,
      );

      expect(library.documents().single.title, '2026학년도 대학요람');
    });

    test('같은 파일을 다시 가져오면 문서와 사본은 하나고 고른 폴더로 옮긴다', () async {
      await library.importPdf('a.pdf', Stream.value('a'.codeUnits));
      await library.importPdf(
        'a.pdf',
        Stream.value('a'.codeUnits),
        folderId: handbook().id,
      );

      expect(library.documents().single.folderId, handbook().id);
      expect(storage.listSync().length, 1);
    });

    test('file_picker처럼 Stream<Uint8List>로 받은 파일도 저장한다', () async {
      // file_picker의 readAsByteStream()은 Stream<Uint8List>다.
      // pipe로 쓰면 실행 중 타입 오류가 났다.
      final Stream<Uint8List> bytes = Stream.fromIterable([
        Uint8List.fromList('ab'.codeUnits),
        Uint8List.fromList('cd'.codeUnits),
      ]);
      await library.importPdf('강의.pdf', bytes);

      final doc = library.documents().single;
      expect(doc.title, '강의');
      expect(File(doc.filePath).readAsStringSync(), 'abcd');
    });

    test('파일을 읽다가 실패하면 만들다 만 사본을 남기지 않는다', () async {
      final bytes = Stream<List<int>>.multi((c) {
        c.add('ab'.codeUnits);
        c.addError(const FileSystemException('읽기 실패'));
        c.close();
      });
      await expectLater(
        library.importPdf('강의.pdf', bytes),
        throwsA(isA<FileSystemException>()),
      );

      expect(library.documents(), isEmpty);
      expect(storage.listSync(), isEmpty);
    });
  });

  test('PDF가 아닌 파일을 가져오면 실패하고 흔적을 남기지 않는다', () async {
    await expectLater(
      library.importPdf('가짜.pdf', Stream.value('not a pdf'.codeUnits)),
      throwsA(anything),
    );

    expect(library.documents(), isEmpty);
    expect(storage.listSync(), isEmpty);
  });
}
