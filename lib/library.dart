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
  bool get isIndexed => pageCount > 0 && indexedPages >= pageCount;

  /// 색인은 끝났는데 글자가 하나도 없는 문서(스캔본 등). 검색되지 않는다.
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
  List<PdfDoc> documents() =>
      _docs('WHERE deleted_at IS NULL ORDER BY id DESC');

  /// 휴지통의 문서. 최근에 버린 순서.
  List<PdfDoc> trashed() =>
      _docs('WHERE deleted_at IS NOT NULL ORDER BY deleted_at DESC, id DESC');

  /// 휴지통 여부와 관계없이 모든 문서(대학요람 복원 판단용).
  List<PdfDoc> allDocuments() => _docs('ORDER BY id DESC');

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
  void moveToTrash(PdfDoc doc) => _appDb.db.execute(
    'UPDATE document SET deleted_at = ? WHERE id = ?',
    [DateTime.now().millisecondsSinceEpoch, doc.id],
  );

  /// 휴지통의 문서를 되돌린다.
  void restore(PdfDoc doc) => _appDb.db.execute(
    'UPDATE document SET deleted_at = NULL WHERE id = ?',
    [doc.id],
  );

  /// 문서를 다른 폴더로 옮긴다.
  void move(PdfDoc doc, DocFolder folder) => _appDb.db.execute(
    'UPDATE document SET folder_id = ? WHERE id = ?',
    [folder.id, doc.id],
  );

  // ---- 폴더 ----

  /// 폴더 이름 최대 길이(글자).
  static const maxFolderName = 30;

  /// 대학요람, 강의 자료, 그다음 사용자가 만든 순서.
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
  DocFolder builtIn(FolderKind kind) {
    assert(kind != FolderKind.course);
    return folders().firstWhere((f) => f.kind == kind);
  }

  /// [name]을 폴더 이름으로 쓸 수 없는 이유. 쓸 수 있으면 null.
  /// 띄어쓰기·대소문자만 다른 이름은 같은 이름으로 본다.
  /// 이름을 바꿀 때는 바꾸는 폴더를 [editing]으로 주어 자기 자신과는 겹쳐도 되게 한다.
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
  Future<void> remove(PdfDoc doc) async {
    _indexer.remove(doc.id);
    await _deleteStoredFile(doc.filePath);
  }

  /// 여러 문서를 한꺼번에 영구 삭제한다.
  Future<void> removeAll(Iterable<PdfDoc> docs) async {
    for (final d in docs.toList()) {
      await remove(d);
    }
  }

  /// 보관 폴더 안에 있는 파일만 지운다(사용자 원본은 건드리지 않는다).
  Future<void> _deleteStoredFile(String path) async {
    if (!p.isWithin(storageDir.path, path)) return;
    final parent = Directory(p.dirname(path));
    if (await parent.exists()) await parent.delete(recursive: true);
  }
}
