import 'dart:convert';
import 'dart:typed_data';

import 'db.dart';
import 'indexer.dart';
import 'library.dart';
import 'store.dart';

/// 앱에 함께 들어 있는 대학요람 한 권.
class BundledHandbook {
  const BundledHandbook(this.year);

  final int year;

  /// `pubspec.yaml`에 등록한 애셋 경로.
  String get asset => 'assets/handbook/handbook_$year.pdf';
  String get fileName => 'handbook_$year.pdf';

  /// 자료함에 보여 줄 제목.
  String get title => '$year학년도 대학요람';
}

/// 애셋을 읽는다. 앱에서는 `rootBundle.load`, 테스트에서는 가짜를 쓴다.
typedef AssetLoader = Future<ByteData> Function(String asset);

/// 함께 들어 있는 대학요람을 처음 한 번 대학요람 폴더([FolderKind.handbook])에 넣는다.
///
/// 넣은 요람은 설정에 `애셋 → 문서 id`로 적어 둔다.
///  - 적혀 있지 않으면 애셋을 읽어 가져온다. 색인 도중 앱이 꺼졌다면 아직 적히지
///    않았으므로 다음 실행에서 다시 가져오는데, 같은 파일이라 기존 문서를 이어서 색인한다.
///  - 적혀 있고 문서가 남아 있는데 색인이 덜 됐으면 이어서 색인한다.
///  - 적혀 있는데 문서가 없으면 사용자가 지운 것이므로 다시 넣지 않는다
///    ([restoreDeleted]를 부르기 전까지).
class HandbookSeeder {
  HandbookSeeder({
    required this.library,
    required this.store,
    required this.load,
    this.handbooks = bundled,
  });

  final PdfLibrary library;
  final AppStore store;
  final AssetLoader load;
  final List<BundledHandbook> handbooks;

  /// 오래된 것부터 넣어 최신 요람이 목록 맨 위에 오게 한다.
  static const bundled = [
    BundledHandbook(2021),
    BundledHandbook(2022),
    BundledHandbook(2023),
    BundledHandbook(2024),
    BundledHandbook(2025),
    BundledHandbook(2026),
  ];

  static const settingKey = 'seeded_handbooks';

  bool _running = false;

  /// 지금 [run]이 돌고 있는지.
  bool get isRunning => _running;

  Map<String, int> _seeded() {
    final raw = store.setting(settingKey);
    if (raw == null) return {};
    try {
      return {
        for (final e in (jsonDecode(raw) as Map<String, Object?>).entries)
          if (e.value case final int id) e.key: id,
      };
    } on Object {
      return {};
    }
  }

  void _save(Map<String, int> seeded) =>
      store.setSetting(settingKey, seeded.isEmpty ? null : jsonEncode(seeded));

  /// 아직 넣지 않았거나 색인이 덜 끝난 요람.
  List<BundledHandbook> pending() {
    final seeded = _seeded();
    final docs = {for (final d in library.allDocuments()) d.id: d};
    return [
      for (final h in handbooks)
        if (!seeded.containsKey(h.asset) ||
            docs[seeded[h.asset]]?.isIndexed == false)
          h,
    ];
  }

  /// 넣었지만 사용자가 지운 요람.
  List<BundledHandbook> deleted() {
    final seeded = _seeded();
    final ids = {for (final d in library.allDocuments()) d.id};
    return [
      for (final h in handbooks)
        if (seeded[h.asset] case final id? when !ids.contains(id)) h,
    ];
  }

  /// 지운 요람을 다음 [run]에서 다시 넣도록 기록을 지운다.
  void restoreDeleted() {
    final seeded = _seeded();
    for (final h in deleted()) {
      seeded.remove(h.asset);
    }
    _save(seeded);
  }

  /// [pending]을 차례로 가져와 색인한다. 한 권이 실패해도 다음 권으로 넘어간다.
  ///
  /// 이미 돌고 있으면 아무것도 하지 않는다. [onStart]는 권마다 시작할 때
  /// (그 권, 몇 번째, 모두 몇 권)으로 부른다. 넣은 권 수를 돌려준다.
  Future<int> run({
    void Function(BundledHandbook handbook, int index, int count)? onStart,
    ProgressCallback? onProgress,
  }) async {
    if (_running) return 0;
    _running = true;
    var done = 0;
    try {
      final todo = pending();
      for (var i = 0; i < todo.length; i++) {
        final h = todo[i];
        onStart?.call(h, i + 1, todo.length);
        try {
          final seeded = _seeded();
          final doc = library
              .allDocuments()
              .where((d) => d.id == seeded[h.asset])
              .firstOrNull;
          if (doc != null) {
            await library.resume(doc, onProgress: onProgress);
          } else {
            final data = await load(h.asset);
            final id = await library.importPdf(
              h.fileName,
              Stream.value(
                data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
              ),
              title: h.title,
              folderId: library.builtIn(FolderKind.handbook).id,
              onProgress: onProgress,
            );
            _save(_seeded()..[h.asset] = id);
          }
          done++;
        } on Object {
          // 애셋이 없거나 PDF를 열 수 없으면 건너뛰고, 다음 실행에서 다시 시도한다.
        }
      }
    } finally {
      _running = false;
    }
    return done;
  }
}
