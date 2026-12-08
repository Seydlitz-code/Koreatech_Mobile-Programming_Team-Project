// [파일] lib/handbook_seeder.dart
// [역할] 앱 애셋에 함께 들어 있는 연도별 대학요람 PDF를 처음 실행 때 대학요람 폴더에 넣고 색인한다.
//        넣은 기록을 설정에 남겨 중단 시 이어서 색인하고, 사용자가 지운 요람은 다시 넣지 않는다.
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
  /// [기능] 연도로 애셋 경로 문자열을 만든다.
  String get asset => 'assets/handbook/handbook_$year.pdf';

  /// [기능] 자료함 저장소에 복사할 때 쓸 파일 이름을 연도로 만든다.
  String get fileName => 'handbook_$year.pdf';

  /// 자료함에 보여 줄 제목.
  /// [기능] "OOOO학년도 대학요람" 형태의 제목을 만든다.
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
  /// [기능] 실행 중 플래그(_running)를 돌려준다.
  bool get isRunning => _running;

  /// [기능] 설정의 seeded_handbooks JSON을 읽어 `애셋 경로 → 문서 id` 맵으로 돌려준다.
  ///        없거나 깨졌으면 빈 맵.
  /// [UI/UX] 이미 넣은 요람을 다시 넣지 않아 앱을 켤 때마다 중복 색인이 생기지 않게 한다.
  /// [이전] pending(), deleted(), restoreDeleted(), run()
  /// [이후] AppStore.setting()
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

  /// [기능] 넣은 요람 맵을 JSON으로 설정에 저장한다(비었으면 설정을 지운다).
  /// [UI/UX] 다음 실행에서도 어떤 요람을 넣었는지 기억하게 한다.
  /// [이전] restoreDeleted(), run()
  /// [이후] AppStore.setSetting()
  void _save(Map<String, int> seeded) =>
      store.setSetting(settingKey, seeded.isEmpty ? null : jsonEncode(seeded));

  /// 아직 넣지 않았거나 색인이 덜 끝난 요람.
  /// [기능] 기록에 없거나, 기록된 문서의 색인이 덜 끝난 요람 목록을 돌려준다.
  /// [UI/UX] 할 일이 없으면 대학요람 준비 카드가 뜨지 않게 한다.
  /// [이전] AppShell._seedHandbooks(), run()
  /// [이후] _seeded(), PdfLibrary.allDocuments()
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
  /// [기능] 기록에는 있지만 문서 테이블에서 사라진 요람 목록을 돌려준다.
  /// [UI/UX] 지운 요람이 있을 때만 자료함에 '기본 대학요람 다시 받기'가 보이게 한다.
  /// [이전] AppShell.build(), restoreDeleted()
  /// [이후] _seeded(), PdfLibrary.allDocuments()
  List<BundledHandbook> deleted() {
    final seeded = _seeded();
    final ids = {for (final d in library.allDocuments()) d.id};
    return [
      for (final h in handbooks)
        if (seeded[h.asset] case final id? when !ids.contains(id)) h,
    ];
  }

  /// 지운 요람을 다음 [run]에서 다시 넣도록 기록을 지운다.
  /// [기능] deleted()에 해당하는 요람의 기록을 맵에서 빼고 저장한다.
  /// [UI/UX] '기본 대학요람 다시 받기'를 누르면 지웠던 요람이 다시 채워질 준비를 한다.
  /// [이전] AppShell._restoreHandbooks()
  /// [이후] _seeded(), deleted(), _save()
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
  /// [기능] 남은 요람마다 기존 문서면 이어서 색인하고, 없으면 애셋을 읽어 대학요람 폴더로
  ///        가져온 뒤 기록에 저장한다. 실패한 권은 건너뛴다.
  /// [UI/UX] 첫 화면이 뜬 뒤 뒤에서 대학요람이 채워지고, 진행 카드에 권·페이지 진행률이 보인다.
  /// [이전] AppShell._seedHandbooks()
  /// [이후] pending(), _seeded(), PdfLibrary.resume(), load(rootBundle.load), PdfLibrary.importPdf(),
  ///        PdfLibrary.builtIn(), _save(), onStart/onProgress 콜백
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
