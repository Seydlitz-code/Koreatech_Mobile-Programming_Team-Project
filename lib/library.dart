// [파일] lib/library.dart
// [역할] 자료함 서비스. 문서(PdfDoc) 목록 조회, PDF 가져오기(앱 폴더로 복사 + 색인)·이어 색인,
//        휴지통·복원·영구 삭제, 폴더 만들기·이름 바꾸기·삭제를 맡는다. AppShell과 대학요람 시더가 쓴다.
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import 'db.dart';
import 'indexer.dart';

/// 등록된 PDF 한 건.
class PdfDoc {
  const PdfDoc({
    required this.id,
    required this.title,
    required this.filePath,
    required this.pageCount,
    required this.indexedPages,
    this.folderId = 0,
    this.textPages = -1,
    this.deletedAt,
  });

  final int id;
  final String title;
  final String filePath;
  final int pageCount;
  final int indexedPages;

  /// 들어 있는 폴더([DocFolder.id]).
  final int folderId;

  /// 글자가 추출된 쪽 수. -1이면 알 수 없음.
  final int textPages;

  /// 휴지통으로 보낸 시각. 휴지통에 없으면 null.
  final DateTime? deletedAt;

  /// 모든 페이지 색인이 끝났는지. (page_count가 0이면 아직 열어 보지도 못한 것)
  /// [기능] 전체 쪽 수가 있고 색인한 쪽 수가 그 이상이면 true.
  /// [UI/UX] 자료함 문서 행의 '색인 완료/미완료' 표시와 열기 가능 여부, 질문 범위의 준비 문서 수를 정한다.
  /// [이전] DocumentTab 문서 행, AskTab 문서 목록, HandbookSeeder.pending() 등
  /// [이후] 없음(값만 돌려준다)
  bool get isIndexed => pageCount > 0 && indexedPages >= pageCount;

  /// 색인은 끝났는데 글자가 하나도 없는 문서(스캔본 등). 검색되지 않는다.
  /// [기능] 색인이 끝났고 글자 있는 쪽이 0이면 true.
  /// [UI/UX] 자료함에서 스캔본이라 검색되지 않는다는 안내를 보여 준다.
  /// [이전] DocumentTab 문서 행
  /// [이후] isIndexed
  bool get isScanned => isIndexed && textPages == 0;
}

/// 폴더 이름을 쓸 수 없을 때(비었거나, 너무 길거나, 이미 있거나, 기본 폴더일 때).
class FolderException implements Exception {
  const FolderException(this.message);

  /// 사용자에게 보여 줄 이유.
  final String message;

  @override
  String toString() => message;
}

/// 문서 목록 조회, 가져오기(복사 + 색인), 삭제를 묶은 서비스.
///
/// 파일 선택기가 돌려준 파일은 임시 위치일 수 있으므로
/// 앱 전용 폴더([storageDir])로 복사한 뒤 색인한다.
class PdfLibrary {
  /// [indexer]는 테스트에서 PDF를 열지 않는 가짜로 바꿀 때만 준다.
  PdfLibrary(this._appDb, {required this.storageDir, PdfIndexer? indexer})
    : _indexer = indexer ?? PdfIndexer(_appDb);

  final AppDb _appDb;
  final PdfIndexer _indexer;

  /// 가져온 PDF를 보관하는 폴더.
  final Directory storageDir;

  /// 휴지통에 없는 문서 목록.
  /// [기능] 삭제되지 않은 문서를 최근 추가 순으로 돌려준다.
  /// [UI/UX] 자료함·검색 범위·질문 범위에 보이는 문서 목록이 된다.
  /// [이전] AppShell.initState(), AppShell._reloadDocs(), AppShell._seedHandbooks() 등
  /// [이후] _docs()
  List<PdfDoc> documents() =>
      _docs('WHERE deleted_at IS NULL ORDER BY id DESC');

  /// 휴지통의 문서. 최근에 버린 순서.
  /// [기능] deleted_at이 있는 문서를 최근에 버린 순으로 돌려준다.
  /// [UI/UX] 휴지통 화면 목록과 설정의 휴지통 개수 표시에 쓰인다.
  /// [이전] TrashPage(_docs 초기화, _reload()), SettingsPage.build()
  /// [이후] _docs()
  List<PdfDoc> trashed() =>
      _docs('WHERE deleted_at IS NOT NULL ORDER BY deleted_at DESC, id DESC');

  /// 휴지통 여부와 관계없이 모든 문서(대학요람 복원 판단용).
  /// [기능] 휴지통 포함 모든 문서를 돌려준다.
  /// [UI/UX] 대학요람을 지웠는지·덜 색인됐는지 판단해 중복 없이 채우게 한다.
  /// [이전] HandbookSeeder.pending(), HandbookSeeder.deleted(), HandbookSeeder.run()
  /// [이후] _docs()
  List<PdfDoc> allDocuments() => _docs('ORDER BY id DESC');

  /// [기능] where 절을 붙여 document를 조회하고, 글자 있는 쪽 수(text_pages)와 함께 PdfDoc 목록으로 만든다.
  /// [UI/UX] 문서 행에 제목·쪽 수·색인 상태·스캔본 여부를 보여 줄 데이터를 준비한다.
  /// [이전] documents(), trashed(), allDocuments()
  /// [이후] db.select(document + chunk 집계)
  List<PdfDoc> _docs(String where) {
    final rows = _appDb.db.select(
      'SELECT id, title, file_path, page_count, indexed_pages, folder_id, deleted_at, '
      '(SELECT COUNT(DISTINCT page_no) FROM chunk WHERE chunk.doc_id = document.id) '
      'AS text_pages FROM document $where',
    );
    return [
      for (final r in rows)
        PdfDoc(
          id: r['id'] as int,
          title: r['title'] as String,
          filePath: r['file_path'] as String,
          pageCount: r['page_count'] as int,
          indexedPages: r['indexed_pages'] as int,
          folderId: r['folder_id'] as int,
          textPages: r['text_pages'] as int,
          deletedAt: r['deleted_at'] == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(r['deleted_at'] as int),
        ),
    ];
  }

  /// 문서를 휴지통으로 보낸다. 색인과 원본 사본은 남아 있어 복원하면 바로 쓸 수 있다.
  /// [기능] document.deleted_at에 현재 시각을 적는다.
  /// [UI/UX] 자료함에서 삭제를 확인하면 문서가 목록·검색에서 사라지고 휴지통으로 간다.
  /// [이전] AppShell._confirmRemove()
  /// [이후] db.execute(UPDATE document SET deleted_at)
  void moveToTrash(PdfDoc doc) => _appDb.db.execute(
    'UPDATE document SET deleted_at = ? WHERE id = ?',
    [DateTime.now().millisecondsSinceEpoch, doc.id],
  );

  /// 휴지통의 문서를 되돌린다.
  /// [기능] document.deleted_at을 NULL로 되돌린다.
  /// [UI/UX] 휴지통에서 복원을 누르면 문서가 다시 자료함과 검색에 나타난다.
  /// [이전] TrashPage._restore()
  /// [이후] db.execute(UPDATE document SET deleted_at = NULL)
  void restore(PdfDoc doc) => _appDb.db.execute(
    'UPDATE document SET deleted_at = NULL WHERE id = ?',
    [doc.id],
  );

  /// 문서를 다른 폴더로 옮긴다.
  /// [기능] document.folder_id를 대상 폴더 id로 바꾼다.
  /// [UI/UX] 문서 메뉴에서 폴더를 고르면 문서가 그 폴더 아래로 옮겨 보인다.
  /// [이전] AppShell._move()
  /// [이후] db.execute(UPDATE document SET folder_id)
  void move(PdfDoc doc, DocFolder folder) => _appDb.db.execute(
    'UPDATE document SET folder_id = ? WHERE id = ?',
    [folder.id, doc.id],
  );

  // ---- 폴더 ----

  /// 폴더 이름 최대 길이(글자).
  static const maxFolderName = 30;

  /// 대학요람, 강의 자료, 그다음 사용자가 만든 순서.
  /// [기능] folder 테이블을 기본 폴더 우선 순서로 읽어 DocFolder 목록으로 돌려준다.
  /// [UI/UX] 자료함 화면의 폴더 순서(대학요람 → 강의 자료 → 사용자 폴더)를 정한다.
  /// [이전] AppShell.initState(), AppShell._reloadDocs(), builtIn(), folderNameError()
  /// [이후] db.select(folder), FolderKind.parse()
  List<DocFolder> folders() {
    final rows = _appDb.db.select(
      'SELECT id, name, kind FROM folder ORDER BY '
      "CASE kind WHEN 'handbook' THEN 0 WHEN 'lecture' THEN 1 ELSE 2 END, id",
    );
    return [
      for (final r in rows)
        DocFolder(
          id: r['id'] as int,
          name: r['name'] as String,
          kind: FolderKind.parse(r['kind']),
        ),
    ];
  }

  /// 기본 폴더([FolderKind.handbook], [FolderKind.lecture])를 종류로 찾는다.
  /// [기능] folders()에서 주어진 종류의 첫 폴더를 돌려준다(course는 허용하지 않는다).
  /// [UI/UX] 대학요람은 대학요람 폴더로, 지운 폴더의 문서는 강의 자료로 가게 한다.
  /// [이전] HandbookSeeder.run(), deleteFolder()
  /// [이후] folders()
  DocFolder builtIn(FolderKind kind) {
    assert(kind != FolderKind.course);
    return folders().firstWhere((f) => f.kind == kind);
  }

  /// [name]을 폴더 이름으로 쓸 수 없는 이유. 쓸 수 있으면 null.
  /// 띄어쓰기·대소문자만 다른 이름은 같은 이름으로 본다.
  /// 이름을 바꿀 때는 바꾸는 폴더를 [editing]으로 주어 자기 자신과는 겹쳐도 되게 한다.
  /// [기능] 빈 이름·길이 초과·중복(compact 비교)을 검사해 오류 문구나 null을 돌려준다.
  /// [UI/UX] 폴더 만들기/이름 바꾸기 대화상자에서 입력 아래에 바로 오류 문구를 보여 준다.
  /// [이전] AppShell.build()의 folderNameError 콜백 → DocumentTab 폴더 대화상자, createFolder(),
  ///        renameFolder()
  /// [이후] AppDb.compact(), folders()
  String? folderNameError(String name, {DocFolder? editing}) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '폴더 이름을 입력해 주세요.';
    if (trimmed.runes.length > maxFolderName) {
      return '폴더 이름은 $maxFolderName자까지 쓸 수 있습니다.';
    }
    final key = AppDb.compact(trimmed);
    final taken = folders().any(
      (f) => f.id != editing?.id && AppDb.compact(f.name) == key,
    );
    return taken ? '같은 이름의 폴더가 이미 있습니다.' : null;
  }

  /// 강의명으로 새 폴더를 만든다. 이름을 쓸 수 없으면 [FolderException].
  /// [기능] 이름을 검사한 뒤 course 종류 폴더 행을 넣고 새 DocFolder를 돌려준다.
  /// [UI/UX] 자료함에서 강의 폴더를 새로 만들면 폴더 목록에 바로 나타난다.
  /// [이전] AppShell._createFolder()
  /// [이후] folderNameError(), db.execute(INSERT INTO folder)
  DocFolder createFolder(String name) {
    final error = folderNameError(name);
    if (error != null) throw FolderException(error);
    _appDb.db.execute(
      'INSERT INTO folder (name, kind, created_at) VALUES (?, ?, ?)',
      [
        name.trim(),
        FolderKind.course.name,
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
    final id = _appDb.db.lastInsertRowId;
    return DocFolder(id: id, name: name.trim(), kind: FolderKind.course);
  }

  /// 사용자가 만든 폴더의 이름을 바꾼다. 기본 폴더이거나 이름을 쓸 수 없으면
  /// [FolderException].
  /// [기능] 기본 폴더가 아니고 이름이 유효하면 folder.name을 바꾸고 새 DocFolder를 돌려준다.
  /// [UI/UX] 폴더 이름 바꾸기 후 자료함에 새 이름이 보인다.
  /// [이전] AppShell._renameFolder()
  /// [이후] DocFolder.isBuiltIn, folderNameError(), db.execute(UPDATE folder)
  DocFolder renameFolder(DocFolder folder, String name) {
    if (folder.isBuiltIn) {
      throw const FolderException('기본 폴더는 이름을 바꿀 수 없습니다.');
    }
    final error = folderNameError(name, editing: folder);
    if (error != null) throw FolderException(error);
    _appDb.db.execute(
      "UPDATE folder SET name = ? WHERE id = ? AND kind = 'course'",
      [name.trim(), folder.id],
    );
    return DocFolder(id: folder.id, name: name.trim(), kind: folder.kind);
  }

  /// 사용자가 만든 폴더를 지운다. 들어 있던 문서는 지우지 않고 강의 자료로 옮긴다.
  /// 기본 폴더면 [FolderException].
  /// [기능] 트랜잭션으로 폴더 안 문서를 강의 자료로 옮기고 폴더 행을 지운다.
  /// [UI/UX] 폴더를 지워도 안에 있던 PDF는 사라지지 않고 강의 자료 폴더에 남는다.
  /// [이전] AppShell._deleteFolder()
  /// [이후] DocFolder.isBuiltIn, builtIn(), db.execute(BEGIN/UPDATE/DELETE/COMMIT)
  void deleteFolder(DocFolder folder) {
    if (folder.isBuiltIn) {
      throw const FolderException('기본 폴더는 지울 수 없습니다.');
    }
    final db = _appDb.db;
    db.execute('BEGIN');
    try {
      db.execute('UPDATE document SET folder_id = ? WHERE folder_id = ?', [
        builtIn(FolderKind.lecture).id,
        folder.id,
      ]);
      db.execute("DELETE FROM folder WHERE id = ? AND kind = 'course'", [
        folder.id,
      ]);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// [bytes]를 [fileName]으로 보관 폴더에 저장하고 [folderId] 폴더에 넣어 색인한다.
  /// [title]을 주지 않으면 파일 이름이, [folderId]를 주지 않으면 강의 자료가 된다.
  /// 같은 내용의 파일이 이미 있으면 새로 저장하지 않고 기존 문서를 이어서 색인하며,
  /// [folderId], [title]을 줬으면 그 문서도 그 값으로 맞춘다.
  /// [기능] 바이트를 보관 폴더의 새 하위 폴더에 저장하고 해시로 중복을 확인한 뒤 색인해 문서 id를
  ///        돌려준다. 색인 실패 시 반쯤 만든 문서와 사본을 지운다.
  /// [UI/UX] PDF 추가 후 진행 카드에 색인 진행률이 보이고, 같은 파일을 또 넣어도 중복이 생기지 않는다.
  /// [이전] AppShell._addPdf(), HandbookSeeder.run()
  /// [이후] PdfIndexer.register(), PdfIndexer.remove(), _deleteStoredFile()
  Future<int> importPdf(
    String fileName,
    Stream<List<int>> bytes, {
    String? title,
    int? folderId,
    ProgressCallback? onProgress,
    PdfPasswordProvider? passwordProvider,
  }) async {
    // 같은 이름의 파일끼리 덮어쓰지 않도록 가져올 때마다 하위 폴더를 만든다.
    final dir = Directory(
      p.join(storageDir.path, DateTime.now().microsecondsSinceEpoch.toString()),
    );
    await dir.create(recursive: true);
    final copy = File(p.join(dir.path, p.basename(fileName)));
    // file_picker가 넘기는 스트림의 실제 타입은 Stream<Uint8List>라서 bytes.pipe(IOSink)는
    // 실행 중 타입 오류가 난다(pipe는 StreamConsumer<Uint8List>를 요구하는데 IOSink는
    // StreamConsumer<List<int>>). addStream은 Stream<List<int>>를 그대로 받는다.
    // addStream은 파일을 닫지 않으므로 직접 닫는다. 쓰다가 실패하면 파일을 닫고
    // 만들다 만 폴더를 지운다(열린 파일은 Windows에서 지울 수 없게 잠긴다).
    final sink = copy.openWrite();
    try {
      await sink.addStream(bytes);
    } catch (_) {
      await sink.close().then((_) {}, onError: (_) {});
      await dir.delete(recursive: true);
      rethrow;
    }
    await sink.close();

    final hash = (await sha1.bind(copy.openRead()).first).toString();
    final existing = _appDb.db.select(
      'SELECT file_path FROM document WHERE file_hash = ?',
      [hash],
    );
    var path = copy.path;
    if (existing.isNotEmpty) {
      final oldPath = existing.first['file_path'] as String;
      if (oldPath != copy.path && await File(oldPath).exists()) {
        // 이미 보관 중인 사본이 있으니 방금 만든 사본은 버린다.
        await dir.delete(recursive: true);
        path = oldPath;
      }
    }

    try {
      return await _indexer.register(
        path,
        title: title,
        folderId: folderId,
        onProgress: onProgress,
        passwordProvider: passwordProvider,
      );
    } catch (_) {
      // 열 수 없는 PDF였다면 반쯤 만들어진 문서를 남기지 않는다.
      final failed = _appDb.db.select(
        'SELECT id, indexed_pages FROM document WHERE file_hash = ?',
        [hash],
      );
      if (failed.isNotEmpty && failed.first['indexed_pages'] == 0) {
        _indexer.remove(failed.first['id'] as int);
        await _deleteStoredFile(path);
      }
      rethrow;
    }
  }

  /// 중단된 색인을 이어서 진행한다.
  /// [기능] 문서 파일 경로로 색인기를 다시 돌려 indexed_pages 다음 쪽부터 색인한다.
  /// [UI/UX] 색인 미완료 문서에서 이어서 색인하면 진행 카드가 남은 쪽부터 올라간다.
  /// [이전] AppShell._resume(), HandbookSeeder.run()
  /// [이후] PdfIndexer.register()
  Future<void> resume(
    PdfDoc doc, {
    ProgressCallback? onProgress,
    PdfPasswordProvider? passwordProvider,
  }) => _indexer.register(
    doc.filePath,
    onProgress: onProgress,
    passwordProvider: passwordProvider,
  );

  /// 문서와 그 청크, 보관 중인 파일을 영구히 지운다(휴지통 비우기·영구 삭제).
  /// [기능] DB에서 문서(청크 포함)를 지우고 보관 중인 사본 폴더를 삭제한다.
  /// [UI/UX] 휴지통에서 영구 삭제한 문서는 되돌릴 수 없게 저장 공간에서도 사라진다.
  /// [이전] removeAll()
  /// [이후] PdfIndexer.remove(), _deleteStoredFile()
  Future<void> remove(PdfDoc doc) async {
    _indexer.remove(doc.id);
    await _deleteStoredFile(doc.filePath);
  }

  /// 여러 문서를 한꺼번에 영구 삭제한다.
  /// [기능] 주어진 문서들을 차례로 remove()한다.
  /// [UI/UX] 휴지통에서 선택 삭제·비우기를 하면 고른 문서가 모두 영구 삭제된다.
  /// [이전] TrashPage._deleteForever()
  /// [이후] remove()
  Future<void> removeAll(Iterable<PdfDoc> docs) async {
    for (final d in docs.toList()) {
      await remove(d);
    }
  }

  /// 보관 폴더 안에 있는 파일만 지운다(사용자 원본은 건드리지 않는다).
  /// [기능] 경로가 storageDir 안이면 그 파일이 든 하위 폴더를 통째로 지운다.
  /// [UI/UX] 사용자 원본 파일은 건드리지 않고 앱이 복사한 사본만 정리해 저장 공간을 비운다.
  /// [이전] importPdf()(실패 정리), remove()
  /// [이후] 없음(파일 시스템 삭제만 한다)
  Future<void> _deleteStoredFile(String path) async {
    if (!p.isWithin(storageDir.path, path)) return;
    final parent = Directory(p.dirname(path));
    if (await parent.exists()) await parent.delete(recursive: true);
  }
}
