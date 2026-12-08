// [파일] lib/ui/app_shell.dart
// [역할] 앱의 첫 화면 뼈대. 하단 탭(홈/지도/검색/자료함/점검)을 두고, 문서 목록·색인 작업·질문 실행·
//        화면 이동(결과, 뷰어, 퀴즈, 비교, 설정)을 한곳에서 관리해 각 탭에 콜백으로 나눠 준다.
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../ai/claude_client.dart';
import '../ai/provider.dart';
import '../ai/quiz.dart';
import '../ai/provider.dart' as ai show verifyKey;
import '../ai/pipeline.dart';
import '../ai/structure.dart';
import '../db.dart';
import '../handbook_seeder.dart';
import '../library.dart';
import '../search.dart';
import '../store.dart';
import 'ask_tab.dart';
import 'check_tab.dart';
import 'common.dart';
import 'compare_page.dart';
import 'quiz_page.dart';
import 'document_tab.dart';
import 'maps_tab.dart';
import 'result_page.dart';
import 'search_tab.dart';
import 'settings_page.dart';
import 'structure/structure_view.dart';
import 'viewer_page.dart';

/// 하단 탭(홈 / 지도 / 검색 / 자료함 / 점검)을 가진 첫 화면.
///
/// 문서 목록과 진행 중인 색인 작업은 여러 탭이 함께 보므로 여기서 관리한다.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.appDb,
    required this.library,
    required this.engine,
    required this.store,
    this.seeder,
    this.modelFor = _client,
    this.verifyKey = ai.verifyKey,
  });

  final AppDb appDb;
  final PdfLibrary library;
  final SearchEngine engine;
  final AppStore store;

  /// 기본 대학요람을 넣는다. null이면 넣지 않는다(테스트).
  final HandbookSeeder? seeder;

  /// 선택한 제공자, 키, 모델로 LLM 클라이언트를 만든다. 테스트에서 가짜로 바꾼다.
  final JsonModel Function(AiProvider provider, String apiKey, String model)
  modelFor;

  /// 설정에서 키가 맞는지 확인한다. 테스트에서 가짜로 바꾼다.
  final KeyVerifier verifyKey;

  /// [기능] 기본 modelFor: 제공자·키·모델 이름을 받아 그 제공자의 LLM 클라이언트를 만들어 돌려준다.
  /// [UI/UX] 설정에서 고른 AI 제공자로 질문·퀴즈가 실제로 동작하게 한다.
  /// [이전] AppShell 생성자의 modelFor 기본값 → _AppShellState._modelFor()
  /// [이후] AiProvider.client()
  static JsonModel _client(AiProvider provider, String apiKey, String model) =>
      provider.client(apiKey, model);

  @override
  State<AppShell> createState() => _AppShellState();
}

/// [클래스] AppShell의 상태. 현재 탭, 문서·폴더 목록, 진행 중인 색인 작업을 들고 있다.
class _AppShellState extends State<AppShell> {
  /// [기능] 자료함 탭의 인덱스(홈에서 '자료함으로' 이동할 때 쓴다).
  static const _docsTab = 3;

  /// [기능] 지금 선택된 하단 탭 번호.
  int _tab = 0;

  /// [기능] 자료함의 문서 목록(여러 탭이 함께 본다).
  List<PdfDoc> _docs = const [];

  /// [기능] 자료함의 폴더 목록.
  List<DocFolder> _folders = const [];

  /// [기능] 진행 중인 색인 작업. 없으면 null.
  IndexJob? _job;

  /// [기능] 처음 화면을 만들 때 문서·폴더 목록을 읽고 기본 대학요람 색인을 시작한다.
  /// [UI/UX] 앱을 켜면 자료함이 바로 채워지고, 대학요람이 뒤에서 준비되는 진행 카드가 보인다.
  /// [이전] Flutter 프레임워크(위젯 생성 시)
  /// [이후] PdfLibrary.documents(), PdfLibrary.folders(), _seedHandbooks()
  @override
  void initState() {
    super.initState();
    _docs = widget.library.documents();
    _folders = widget.library.folders();
    _seedHandbooks();
  }

  /// [기능] 자료함에서 문서·폴더 목록을 다시 읽어 상태에 넣고 화면을 다시 그린다.
  /// [UI/UX] 추가·삭제·이동·복원 뒤 모든 탭의 문서 목록이 최신으로 바뀐다.
  /// [이전] _move(), _deleteFolder(), _runIndexJob(), _openSettings() 등
  /// [이후] PdfLibrary.documents(), PdfLibrary.folders()
  void _reloadDocs() => setState(() {
    _docs = widget.library.documents();
    _folders = widget.library.folders();
  });

  /// 아직 넣지 않은 기본 대학요람을 뒤에서 차례로 색인한다.
  /// 진행 상황은 자료함의 색인 카드에 보이고, 끝날 때까지 PDF 추가는 막힌다.
  /// [기능] 남은 대학요람을 seeder로 한 권씩 색인하며 _job 진행률과 문서 목록을 갱신한다.
  /// [UI/UX] 자료함에 "기본 대학요람을 준비하고 있어요 (n/m권)" 진행 카드가 보이고 끝나면 사라진다.
  /// [이전] initState(), _restoreHandbooks()
  /// [이후] HandbookSeeder.pending(), HandbookSeeder.run(), PdfLibrary.documents(), _reloadDocs()
  Future<void> _seedHandbooks() async {
    final seeder = widget.seeder;
    if (seeder == null || _job != null || seeder.pending().isEmpty) return;
    var listed = false;

    /// [기능] 위젯이 아직 화면에 있을 때만 setState로 change를 적용한다.
    void update(VoidCallback change) {
      if (mounted) setState(change);
    }

    try {
      await seeder.run(
        onStart: (handbook, index, count) => update(() {
          // 앞 권이 끝났으니 목록도 새로 고친다.
          listed = false;
          _docs = widget.library.documents();
          _job = IndexJob(
            handbook.title,
            note: '기본 대학요람을 준비하고 있어요 ($index/$count권)',
          );
        }),
        onProgress: (done, total) => update(() {
          _job
            ?..done = done
            ..total = total;
          // 문서 행은 첫 페이지 처리 전에 만들어지므로 한 번만 목록을 새로 고친다.
          if (!listed) {
            listed = true;
            _docs = widget.library.documents();
          }
        }),
      );
    } finally {
      if (mounted) {
        setState(() => _job = null);
        _reloadDocs();
      }
    }
  }

  /// [기능] 지웠던 기본 대학요람을 복원 대상으로 되돌리고 다시 색인을 시작한다.
  /// [UI/UX] 자료함의 '기본 대학요람 다시 받기'를 누르면 대학요람이 다시 채워진다.
  /// [이전] DocumentTab의 대학요람 복원 버튼 → onRestoreHandbooks 콜백
  /// [이후] HandbookSeeder.restoreDeleted(), _seedHandbooks()
  void _restoreHandbooks() {
    widget.seeder?.restoreDeleted();
    _seedHandbooks();
  }

  /// [기능] 문서를 다른 폴더로 옮기고 목록을 새로 읽은 뒤 안내 메시지를 띄운다.
  /// [UI/UX] 자료함에서 '폴더 이동'을 고르면 문서가 새 폴더로 가고 하단에 스낵바가 뜬다.
  /// [이전] DocumentTab._moveDoc() → onMove 콜백
  /// [이후] PdfLibrary.move(), _reloadDocs(), _showMessage()
  void _move(PdfDoc doc, DocFolder folder) {
    widget.library.move(doc, folder);
    _reloadDocs();
    _showMessage("'${doc.title}'을(를) '${folder.name}' 폴더로 옮겼습니다.");
  }

  /// 새 폴더를 만든다. 이름을 쓸 수 없으면 null(대화상자가 먼저 검사한다).
  /// [기능] 이름으로 폴더를 만들고 목록을 갱신해 만든 폴더를 돌려준다. 실패하면 메시지 후 null.
  /// [UI/UX] '새 폴더'로 만든 강의 폴더가 자료함 폴더 칩에 바로 나타난다.
  /// [이전] DocumentTab._askFolderName() → onCreateFolder 콜백
  /// [이후] PdfLibrary.createFolder(), _reloadDocs(), _showMessage()
  DocFolder? _createFolder(String name) {
    try {
      final folder = widget.library.createFolder(name);
      _reloadDocs();
      return folder;
    } on FolderException catch (e) {
      _showMessage(e.message);
      return null;
    }
  }

  /// [기능] 폴더 이름을 바꾸고 목록을 갱신한다. 실패하면 이유를 메시지로 보여 준다.
  /// [UI/UX] 폴더 메뉴의 '이름 바꾸기' 결과가 폴더 칩과 섹션 제목에 반영된다.
  /// [이전] DocumentTab._askFolderName() → onRenameFolder 콜백
  /// [이후] PdfLibrary.renameFolder(), _reloadDocs(), _showMessage()
  void _renameFolder(DocFolder folder, String name) {
    try {
      widget.library.renameFolder(folder, name);
      _reloadDocs();
    } on FolderException catch (e) {
      _showMessage(e.message);
    }
  }

  /// [기능] 폴더를 지우고(안의 자료는 강의 자료로 옮겨짐) 목록을 갱신한 뒤 안내한다.
  /// [UI/UX] 폴더 삭제 후 "자료는 강의 자료로 옮겼습니다" 스낵바가 뜬다.
  /// [이전] DocumentTab._confirmDeleteFolder() → onDeleteFolder 콜백
  /// [이후] PdfLibrary.deleteFolder(), _reloadDocs(), _showMessage()
  void _deleteFolder(DocFolder folder) {
    try {
      widget.library.deleteFolder(folder);
      _reloadDocs();
      _showMessage("'${folder.name}' 폴더를 지웠습니다. 자료는 강의 자료로 옮겼습니다.");
    } on FolderException catch (e) {
      _showMessage(e.message);
    }
  }

  /// [기능] 파일 선택기로 PDF를 고르게 하고, 고른 파일을 그 폴더로 가져와 색인 작업을 돌린다.
  /// [UI/UX] 'PDF 추가'를 누르면 파일 선택 창이 열리고, 고르면 자료함에 색인 진행 카드가 뜬다.
  /// [이전] DocumentTab._add() → onAdd 콜백
  /// [이후] FilePicker.pickFile(), _runIndexJob(), PdfLibrary.importPdf(), _passwordProvider()
  Future<void> _addPdf(DocFolder folder) async {
    final PlatformFile? picked;
    try {
      picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
    } catch (e) {
      _showMessage('파일을 열 수 없습니다: $e');
      return;
    }
    if (picked == null) return;
    final file = picked;

    await _runIndexJob(
      file.name,
      (onProgress) => widget.library.importPdf(
        file.name,
        file.readAsByteStream(),
        folderId: folder.id,
        onProgress: onProgress,
        passwordProvider: _passwordProvider(file.name),
      ),
    );
  }

  /// [기능] 색인이 덜 끝난 문서의 남은 페이지를 이어서 색인한다.
  /// [UI/UX] '색인 미완료' 문서를 누르면 진행 카드가 뜨고 남은 쪽부터 색인된다.
  /// [이전] DocumentTab._row()의 미완료 문서 탭 → onResume 콜백
  /// [이후] _runIndexJob(), PdfLibrary.resume(), _passwordProvider()
  Future<void> _resume(PdfDoc doc) => _runIndexJob(doc.title, (onProgress) {
    return widget.library.resume(
      doc,
      onProgress: onProgress,
      passwordProvider: _passwordProvider(doc.title),
    );
  });

  /// pdfrx가 암호를 요구할 때마다 묻는다. 취소하면 null이 되어 열지 않는다.
  /// [기능] 파일 이름을 받아, 호출될 때마다 암호 입력 대화상자를 띄우는 암호 공급 함수를 만든다.
  /// [UI/UX] 암호 걸린 PDF를 추가하면 암호 입력 창이 뜨고, 틀리면 다시 묻는다.
  /// [이전] _addPdf(), _resume()
  /// [이후] askPdfPassword()
  PdfPasswordProvider _passwordProvider(String fileName) {
    var tries = 0;
    return () async {
      if (!mounted) return null;
      final v = await askPdfPassword(context, fileName, retry: tries++ > 0);
      return v;
    };
  }

  /// [기능] 색인 작업(work)을 IndexJob으로 감싸 실행하며 진행률을 갱신하고, 결과를 메시지로 알린다.
  /// [UI/UX] 자료함에 진행 카드(n/m쪽)를 보여 주고, 끝나면 완료·암호 오류·실패 스낵바를 띄운다.
  /// [이전] _addPdf(), _resume()
  /// [이후] work 콜백(PdfLibrary.importPdf()/resume()), PdfLibrary.documents(), _showMessage(),
  ///      _reloadDocs()
  Future<void> _runIndexJob(
    String title,
    Future<void> Function(void Function(int, int) onProgress) work,
  ) async {
    final job = IndexJob(title);
    setState(() => _job = job);
    var listed = false;
    try {
      await work((done, total) {
        if (!mounted) return;
        setState(() {
          job
            ..done = done
            ..total = total;
          // 문서 행은 첫 페이지 처리 전에 만들어지므로 한 번만 목록을 새로 고친다.
          if (!listed) {
            listed = true;
            _docs = widget.library.documents();
          }
        });
      });
      _showMessage("'$title' 색인을 마쳤습니다.");
    } on PdfPasswordException {
      _showMessage("'$title'은(는) 암호가 맞지 않거나 입력하지 않아 열 수 없습니다.");
    } catch (e) {
      _showMessage("'$title'을(를) 색인하지 못했습니다. PDF 파일이 맞는지 확인해 주세요.");
    } finally {
      if (mounted) {
        setState(() => _job = null);
        _reloadDocs();
      }
    }
  }

  /// [기능] 문서 삭제 확인 대화상자를 띄우고, 확인하면 문서를 휴지통으로 옮긴 뒤 목록을 갱신한다.
  /// [UI/UX] "휴지통으로 옮길까요?" 창 → '삭제'를 누르면 목록에서 빠지고 스낵바가 뜬다.
  /// [이전] DocumentTab._row()의 '삭제' 메뉴 → onRemove 콜백
  /// [이후] showDialog(→ AlertDialog), PdfLibrary.moveToTrash(), _reloadDocs(), _showMessage()
  Future<void> _confirmRemove(PdfDoc doc) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('문서 삭제'),
        content: Text("'${doc.title}'을(를) 휴지통으로 옮길까요? 설정의 휴지통에서 되돌릴 수 있어요."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    widget.library.moveToTrash(doc);
    if (mounted) {
      _reloadDocs();
      _showMessage("'${doc.title}'을(를) 휴지통으로 옮겼습니다.");
    }
  }

  // 지도 삭제 확인 함수
  /// [기능] 저장된 지도 삭제를 확인받고, 확인하면 저장소에서 지우고 화면을 다시 그린다.
  /// [UI/UX] 지도 탭에서 삭제를 누르면 확인 창이 뜨고, '삭제'하면 목록에서 사라진다.
  /// [이전] MapsTab의 삭제 버튼 → onDelete 콜백
  /// [이후] showDialog(→ AlertDialog), AppStore.deleteMap()
  Future<void> _confirmDeleteMap(SavedMap m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('지도 삭제'),
        content: Text("'${m.question}' 지도를 삭제할까요?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => widget.store.deleteMap(m.id));
  }

  /// [기능] 문서를 지정한 쪽과 강조할 단어로 PDF 뷰어 화면에 연다.
  /// [UI/UX] 문서·검색 결과·근거를 누르면 그 쪽으로 이동한 PDF 뷰어가 열리고 단어가 강조된다.
  /// [이전] DocumentTab onOpen, SearchTab onOpen, StructureView/QuizPage의 onOpenSource
  /// [이후] Navigator.push(→ ViewerPage)
  void _open(PdfDoc doc, {int page = 1, List<String> terms = const []}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ViewerPage(doc: doc, initialPage: page, terms: terms),
      ),
    );
  }

  /// [기능] 이전 스낵바를 닫고 text를 담은 새 스낵바를 띄운다.
  /// [UI/UX] 화면 아래에 짧은 안내 문구(완료·오류)가 나타난다.
  /// [이전] _move(), _runIndexJob(), _confirmRemove(), _compare() 등
  /// [이후] 없음(ScaffoldMessenger로 스낵바만 띄운다)
  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  // ---- 질문과 결과 ----

  /// [기능] 색인된 문서들의 (id, 색인 쪽수)로 범위를 나타내는 키 문자열을 만든다.
  /// [UI/UX] 같은 질문이라도 자료 범위가 같을 때만 저장된 지도를 재사용하게 한다.
  /// [이전] _ask(), _pushResult()
  /// [이후] AppStore.docsKeyOf()
  static String _docsKeyOf(List<PdfDoc> docs) => AppStore.docsKeyOf([
    for (final d in docs)
      if (d.indexedPages > 0) (id: d.id, pages: d.indexedPages),
  ]);

  /// [docs]에서 근거를 찾아 답한다. 주지 않으면 모든 자료에서 찾는다.
  /// [기능] 같은 질문·범위의 저장 지도가 있으면 그것을, 없으면 API 키로 새 구조 검색을 결과 화면에 띄운다.
  /// [UI/UX] 질문하면 결과(지식 지도) 화면이 열린다. 키가 없으면 '설정 열기' 안내 창이 뜬다.
  /// [이전] AskTab 질문 → onAsk 콜백, CheckTab onAsk, StructureView/QuizPage의 onAsk
  /// [이후] AppStore.findMap(), _docsKeyOf(), _pushResult(), _runner(), _openSettings()
  Future<void> _ask(String question, {List<PdfDoc>? docs}) async {
    final scope = docs ?? _docs;
    final key = widget.store.apiKey;
    // 같은 질문이라도 찾은 범위가 다르면 다른 결과로 본다.
    final cached = widget.store.findMap(question, _docsKeyOf(scope));
    if (cached != null) {
      // 같은 질문·같은 자료면 저장된 결과를 바로 보여 주고, 원하면 새로 만든다.
      await _pushResult(
        question,
        initial: cached.structure,
        cachedAt: cached.createdAt,
        run: key == null ? null : _runner(key, question, scope),
        docs: scope,
      );
      return;
    }
    if (key == null) {
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('API 키가 필요합니다'),
          content: const Text(
            '질문을 구조로 정리하려면 AI API 키가 필요합니다. '
            '설정에서 Anthropic 또는 OpenAI를 고르고 키를 입력해 주세요.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('닫기'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('설정 열기'),
            ),
          ],
        ),
      );
      if (go == true) await _openSettings();
      return;
    }
    await _pushResult(
      question,
      run: _runner(key, question, scope),
      docs: scope,
    );
  }

  /// 지금 제공자의 키와 설정에서 고른 모델로 클라이언트를 만든다.
  /// [기능] 저장된 제공자와 그 제공자의 선택 모델 id로 widget.modelFor를 불러 클라이언트를 돌려준다.
  /// [UI/UX] 설정에서 고른 모델이 질문·퀴즈에 쓰이게 한다.
  /// [이전] _search(), _quiz()
  /// [이후] AppStore.modelFor(), AppShell.modelFor(기본 AppShell._client())
  JsonModel _modelFor(String key) {
    final p = widget.store.provider;
    return widget.modelFor(p, key, widget.store.modelFor(p).id);
  }

  /// [기능] 키로 만든 모델과 DB·검색엔진·저장소를 묶어 StructuredSearch 객체를 만든다.
  /// [UI/UX] 질문을 근거 있는 지식 지도로 정리하는 AI 검색을 준비한다.
  /// [이전] _runner(), _compare()
  /// [이후] _modelFor(), StructuredSearch 생성
  StructuredSearch _search(String key) => StructuredSearch(
    model: _modelFor(key),
    appDb: widget.appDb,
    engine: widget.engine,
    store: widget.store,
  );

  /// [기능] 결과 화면이 실행할 함수(진행 콜백·체크포인트를 받아 구조 검색을 돌림)를 만들어 돌려준다.
  /// [UI/UX] 결과 화면에서 단계별 진행 상황을 보여 주며 지도를 만들게 한다.
  /// [이전] _ask()
  /// [이후] _search(), StructuredSearch.run()
  StructureRunner _runner(String key, String question, List<PdfDoc> docs) =>
      (onProgress, checkpoint) => _search(
        key,
      ).run(question, docs, onProgress: onProgress, checkpoint: checkpoint);

  /// [기능] 저장된 지도를 그 질문과 구조로 결과 화면에 연다(새로 만들지 않음).
  /// [UI/UX] 홈의 최근 지도나 지도 탭 항목을 누르면 저장된 지식 지도가 바로 열린다.
  /// [이전] AskTab onOpenMap, MapsTab onOpen 콜백
  /// [이후] _pushResult()
  Future<void> _openMap(SavedMap m) =>
      _pushResult(m.question, initial: m.structure);

  /// [기능] 결과 화면(ResultPage)을 띄우고 저장·비교·퀴즈·근거 열기·후속 질문 콜백을 연결한다.
  /// [UI/UX] 지식 지도 결과 화면이 열리고, 돌아오면 최근 지도·점검 목록이 갱신된다.
  /// [이전] _ask(), _openMap()
  /// [이후] Navigator.push(→ ResultPage, StructureView), AppStore.saveMap(), _compare(),
  ///      _quizFromMap(), _open(), _ask()
  Future<void> _pushResult(
    String question, {
    StructureRunner? run,
    KnowledgeStructure? initial,
    DateTime? cachedAt,
    List<PdfDoc>? docs,
  }) async {
    if (!mounted) return;
    // 이 결과를 만든(또는 만들) 범위. 비교와 이어지는 질문도 같은 범위에서 찾는다.
    final scope = docs ?? _docs;
    final docsKey = _docsKeyOf(scope);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ResultPage(
          question: question,
          run: run,
          initial: initial,
          cachedAt: cachedAt,
          onDone: (s) => widget.store.saveMap(question, s, docsKey: docsKey),
          onCompare: (s) => _compare(question, s, scope),
          onQuiz: _quizFromMap,
          viewBuilder: (s) => StructureView(
            structure: s,
            docs: _docs,
            store: widget.store,
            onOpenSource: (doc, page, quote) => _open(
              doc,
              page: page,
              terms: quote == null ? const [] : [AppDb.compact(quote)],
            ),
            onAsk: (q) => _ask(q, docs: scope),
          ),
        ),
      ),
    );
    if (mounted) setState(() {}); // 최근 지도, 점검 목록 갱신
  }

  /// 지도의 근거 확인된 개념으로 퀴즈. 모르는 개념을 먼저 낸다.
  /// [기능] 근거가 확인된 노드만 골라 '모름' 개념이 앞에 오게 정렬한 뒤 퀴즈 대상으로 넘긴다.
  /// [UI/UX] 결과 화면의 퀴즈 버튼을 누르면 '지도 퀴즈' 화면이 열린다.
  /// [이전] ResultPage의 퀴즈 버튼 → onQuiz 콜백(_pushResult()에서 연결)
  /// [이후] AppStore.understanding(), _quiz()
  void _quizFromMap(KnowledgeStructure s) {
    final nodes = s.nodes.where((n) => n.quoteVerified == true).toList()
      ..sort((a, b) {
        /// [기능] '모름' 개념이면 0, 아니면 1을 돌려 정렬 순서를 정한다.
        int rank(StructureNode n) =>
            widget.store.understanding(n.label) == Understanding.unknown
            ? 0
            : 1;
        return rank(a).compareTo(rank(b));
      });
    _quiz('지도 퀴즈', [
      for (final n in nodes)
        QuizTarget(n.label, docId: n.sourceDocId, page: n.sourcePage),
    ]);
  }

  /// [기능] 퀴즈 대상 개념으로 QuizMaker를 만들고 퀴즈 화면을 띄운다(키가 없으면 모델 없이).
  /// [UI/UX] 퀴즈 화면이 열려 문제를 풀고, 근거 보기·질문하기를 할 수 있다. 돌아오면 점검 목록 갱신.
  /// [이전] _quizFromMap(), CheckTab onQuiz 콜백(build에서 연결)
  /// [이후] _modelFor(), Navigator.push(→ QuizPage), QuizMaker.prepare(), _open(), _ask()
  Future<void> _quiz(String title, List<QuizTarget> targets) async {
    final key = widget.store.apiKey;
    final maker = QuizMaker(
      model: key == null ? null : _modelFor(key),
      appDb: widget.appDb,
      engine: widget.engine,
      store: widget.store,
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QuizPage(
          title: title,
          store: widget.store,
          docs: _docs,
          load: (onStage) => maker.prepare(targets, _docs, onStage: onStage),
          onOpenSource: (doc, page, quote) =>
              _open(doc, page: page, terms: [AppDb.compact(quote)]),
          onAsk: _ask,
        ),
      ),
    );
    if (mounted) setState(() {}); // 점검 목록 갱신
  }

  /// [기능] 같은 질문을 구조 없이 답한 기본 답변과 지식 지도를 나란히 비교하는 화면을 연다.
  /// [UI/UX] 결과 화면의 비교 버튼 → 비교 화면. 키가 없으면 안내 스낵바만 뜬다.
  /// [이전] ResultPage의 비교 버튼 → onCompare 콜백(_pushResult()에서 연결)
  /// [이후] _showMessage(), Navigator.push(→ ComparePage), _search(), StructuredSearch.runBaseline()
  void _compare(String question, KnowledgeStructure s, List<PdfDoc> docs) {
    final key = widget.store.apiKey;
    if (key == null) {
      _showMessage('비교하려면 설정에서 API 키를 입력해 주세요.');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ComparePage(
          question: question,
          structure: s,
          runBaseline: () => _search(key).runBaseline(question, docs),
        ),
      ),
    );
  }

  /// [기능] 설정 화면을 열고, 돌아오면 휴지통 복원 등을 반영하려 문서 목록을 다시 읽는다.
  /// [UI/UX] 홈의 설정 버튼이나 키 안내 창의 '설정 열기'로 설정 화면이 열린다.
  /// [이전] AskTab onOpenSettings 콜백, _ask()
  /// [이후] Navigator.push(→ SettingsPage), _reloadDocs()
  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(
          store: widget.store,
          library: widget.library,
          verify: widget.verifyKey,
        ),
      ),
    );
    // 휴지통에서 복원했을 수 있으니 문서 목록을 새로 읽는다.
    if (mounted) _reloadDocs();
  }

  /// [기능] 다섯 탭(홈/지도/검색/자료함/점검)을 IndexedStack으로 두고 하단 내비게이션 바를 그린다.
  /// [UI/UX] 탭을 바꿔도 각 탭 상태가 유지되고, 점검 탭에 복습할 개념 수 배지가 붙는다.
  /// [이전] Flutter 프레임워크(위젯 생성 시, setState 후 다시 그릴 때)
  /// [이후] AskTab, MapsTab, SearchTab, DocumentTab, CheckTab 생성, AppStore.maps(),
  ///      AppStore.dueChecks(), AppStore.checks(), _ask(), _quiz() 등 콜백 연결
  @override
  Widget build(BuildContext context) {
    final idle = _job == null;
    final store = widget.store;
    final canRestore = idle && (widget.seeder?.deleted().isNotEmpty ?? false);
    final due = store.dueChecks().length;
    return Scaffold(
      body: SafeArea(
        child: IndexedStack(
          index: _tab,
          children: [
            AskTab(
              docs: _docs,
              folders: _folders,
              recent: store.maps(limit: 3),
              onAsk: (q, docs) => _ask(q, docs: docs),
              onOpenMap: _openMap,
              onOpenSettings: _openSettings,
              onOpenDocs: () => setState(() => _tab = _docsTab),
            ),
            MapsTab(
              maps: store.maps(),
              onOpen: _openMap,
              // 기존 : 바로 삭제. 현재 : 삭제 확인 함수 사용으로 지도 삭제 확인
              onDelete: _confirmDeleteMap,
            ),
            SearchTab(
              docs: _docs,
              folders: _folders,
              engine: widget.engine,
              onOpen: (doc, page, terms) =>
                  _open(doc, page: page, terms: terms),
            ),
            DocumentTab(
              docs: _docs,
              folders: _folders,
              job: _job,
              folderNameError: (name, editing) =>
                  widget.library.folderNameError(name, editing: editing),
              onCreateFolder: _createFolder,
              onRenameFolder: _renameFolder,
              onDeleteFolder: _deleteFolder,
              onAdd: idle ? _addPdf : null,
              onOpen: _open,
              onResume: _resume,
              onMove: _move,
              onRemove: _confirmRemove,
              onRestoreHandbooks: canRestore ? _restoreHandbooks : null,
            ),
            CheckTab(
              checks: store.checks(),
              docs: _docs,
              onAsk: _ask,
              onChange: (label, state) =>
                  setState(() => store.setUnderstanding(label, state)),
              onQuiz: (title, entries) => _quiz(title, [
                // 모르는 개념을 먼저 낸다.
                for (final c in [
                  ...entries.where((e) => e.state == Understanding.unknown),
                  ...entries.where((e) => e.state != Understanding.unknown),
                ])
                  QuizTarget(c.label, docId: c.docId, page: c.page),
              ]),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: '홈',
          ),
          const NavigationDestination(
            icon: Icon(Icons.hub_outlined),
            selectedIcon: Icon(Icons.hub),
            label: '지도',
          ),
          const NavigationDestination(icon: Icon(Icons.search), label: '검색'),
          const NavigationDestination(
            icon: Icon(Icons.folder_outlined),
            selectedIcon: Icon(Icons.folder),
            label: '자료함',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: due > 0,
              label: Text('$due'),
              child: const Icon(Icons.fact_check_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: due > 0,
              label: Text('$due'),
              child: const Icon(Icons.fact_check),
            ),
            label: '점검',
          ),
        ],
      ),
    );
  }
}
