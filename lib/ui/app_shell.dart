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

  static JsonModel _client(AiProvider provider, String apiKey, String model) =>
      provider.client(apiKey, model);

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const _docsTab = 3;

  int _tab = 0;
  List<PdfDoc> _docs = const [];
  List<DocFolder> _folders = const [];
  IndexJob? _job;

  @override
  void initState() {
    super.initState();
    _docs = widget.library.documents();
    _folders = widget.library.folders();
    _seedHandbooks();
  }

  void _reloadDocs() => setState(() {
    _docs = widget.library.documents();
    _folders = widget.library.folders();
  });

  /// 아직 넣지 않은 기본 대학요람을 뒤에서 차례로 색인한다.
  /// 진행 상황은 자료함의 색인 카드에 보이고, 끝날 때까지 PDF 추가는 막힌다.
  Future<void> _seedHandbooks() async {
    final seeder = widget.seeder;
    if (seeder == null || _job != null || seeder.pending().isEmpty) return;
    var listed = false;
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

  void _restoreHandbooks() {
    widget.seeder?.restoreDeleted();
    _seedHandbooks();
  }

  void _move(PdfDoc doc, DocFolder folder) {
    widget.library.move(doc, folder);
    _reloadDocs();
    _showMessage("'${doc.title}'을(를) '${folder.name}' 폴더로 옮겼습니다.");
  }

  /// 새 폴더를 만든다. 이름을 쓸 수 없으면 null(대화상자가 먼저 검사한다).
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

  void _renameFolder(DocFolder folder, String name) {
    try {
      widget.library.renameFolder(folder, name);
      _reloadDocs();
    } on FolderException catch (e) {
      _showMessage(e.message);
    }
  }

  void _deleteFolder(DocFolder folder) {
    try {
      widget.library.deleteFolder(folder);
      _reloadDocs();
      _showMessage("'${folder.name}' 폴더를 지웠습니다. 자료는 강의 자료로 옮겼습니다.");
    } on FolderException catch (e) {
      _showMessage(e.message);
    }
  }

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

  Future<void> _resume(PdfDoc doc) => _runIndexJob(doc.title, (onProgress) {
    return widget.library.resume(
      doc,
      onProgress: onProgress,
      passwordProvider: _passwordProvider(doc.title),
    );
  });

  /// pdfrx가 암호를 요구할 때마다 묻는다. 취소하면 null이 되어 열지 않는다.
  PdfPasswordProvider _passwordProvider(String fileName) {
    var tries = 0;
    return () async {
      if (!mounted) return null;
      final v = await askPdfPassword(context, fileName, retry: tries++ > 0);
      return v;
    };
  }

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

  void _open(PdfDoc doc, {int page = 1, List<String> terms = const []}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ViewerPage(doc: doc, initialPage: page, terms: terms),
      ),
    );
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  // ---- 질문과 결과 ----

  String _docsKeyFor(List<PdfDoc> docs) => AppStore.docsKeyOf([
    for (final d in docs)
      if (d.indexedPages > 0) (id: d.id, pages: d.indexedPages),
  ]);

  Future<void> _ask(String question, {Set<int>? docIds}) async {
    final selectedDocs = _docs
        .where(
          (d) =>
              d.indexedPages > 0 && (docIds == null || docIds.contains(d.id)),
        )
        .toList();

    final docsKey = _docsKeyFor(selectedDocs);
    final key = widget.store.apiKey;
    final cached = widget.store.findMap(question, docsKey);
    if (cached != null) {
      // 같은 질문·같은 자료면 저장된 결과를 바로 보여 주고, 원하면 새로 만든다.
      await _pushResult(
        question,
        initial: cached.structure,
        cachedAt: cached.createdAt,
        run: key == null ? null : _runner(key, question, selectedDocs),
        searchDocs: selectedDocs,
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
    if (selectedDocs.isEmpty) {
      _showMessage('검색할 자료를 선택해 주세요.');
      return;
    }

    await _pushResult(
      question,
      run: _runner(key, question, selectedDocs),
      searchDocs: selectedDocs,
    );
  }

  /// 지금 제공자의 키와 설정에서 고른 모델로 클라이언트를 만든다.
  JsonModel _modelFor(String key) {
    final p = widget.store.provider;
    return widget.modelFor(p, key, widget.store.modelFor(p).id);
  }

  StructuredSearch _search(String key) => StructuredSearch(
    model: _modelFor(key),
    appDb: widget.appDb,
    engine: widget.engine,
    store: widget.store,
  );

  StructureRunner _runner(String key, String question, List<PdfDoc> docs) =>
      (onProgress, checkpoint) => _search(
        key,
      ).run(question, docs, onProgress: onProgress, checkpoint: checkpoint);

  Future<void> _openMap(SavedMap m) {
    final ids = m.docsKey
        .split(',')
        .map((part) => int.tryParse(part.split(':').first))
        .whereType<int>()
        .toSet();

    final docs = m.docsKey.isEmpty
        ? _docs
        : _docs.where((d) => ids.contains(d.id)).toList();

    return _pushResult(m.question, initial: m.structure, searchDocs: docs);
  }

  Future<void> _pushResult(
    String question, {
    StructureRunner? run,
    KnowledgeStructure? initial,
    DateTime? cachedAt,
    List<PdfDoc>? searchDocs,
  }) async {
    if (!mounted) return;
    final activeDocs = searchDocs ?? _docs;
    final docsKey = _docsKeyFor(activeDocs);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ResultPage(
          question: question,
          run: run,
          initial: initial,
          cachedAt: cachedAt,
          onDone: (s) => widget.store.saveMap(question, s, docsKey: docsKey),
          onCompare: (s) => _compare(question, s, activeDocs),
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
            onAsk: _ask,
          ),
        ),
      ),
    );
    if (mounted) setState(() {}); // 최근 지도, 점검 목록 갱신
  }

  /// 지도의 근거 확인된 개념으로 퀴즈. 모르는 개념을 먼저 낸다.
  void _quizFromMap(KnowledgeStructure s) {
    final nodes = s.nodes.where((n) => n.quoteVerified == true).toList()
      ..sort((a, b) {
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
              recent: store.maps(limit: 3),
              onAsk: (question, ids) => _ask(question, docIds: ids),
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
