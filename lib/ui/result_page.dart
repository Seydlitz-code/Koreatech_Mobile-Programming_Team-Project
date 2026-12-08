// [파일] lib/ui/result_page.dart
// [역할] AI 질문 하나의 결과 화면. 처리 단계(질문 이해→검색→선별→구조 만들기) 진행을 보여 주고,
//        끝나면 결과 구조(지도·트리·흐름 등)를 그린다. 실패하면 끝낸 단계부터 이어서 다시 시도한다.
import 'package:material_ui/material_ui.dart';

import '../ai/claude_client.dart';
import '../ai/pipeline.dart';
import '../ai/structure.dart';
import 'common.dart';
import 'structure/structure_view.dart';

/// 질문을 처리한다. [checkpoint]에 끝낸 단계가 남아 있으면 그다음 단계부터 이어서 한다.
typedef StructureRunner =
    Future<KnowledgeStructure> Function(
      void Function(Progress) onProgress,
      RunCheckpoint checkpoint,
    );

/// 질문 하나의 결과 화면. 처리 단계를 보여 준 뒤 결과 구조를 그린다.
/// 저장된 지도를 열 때는 [initial]을 넘겨 바로 그린다.
class ResultPage extends StatefulWidget {
  const ResultPage({
    super.key,
    required this.question,
    required this.viewBuilder,
    this.run,
    this.initial,
    this.cachedAt,
    this.onDone,
    this.onCompare,
    this.onQuiz,
  }) : assert(run != null || initial != null);

  final String question;
  final StructureRunner? run;
  final KnowledgeStructure? initial;

  /// 같은 질문으로 전에 만든 결과를 재사용했으면 그 시각. [run]이 있으면 새로 만들 수 있다.
  final DateTime? cachedAt;

  /// 새로 만든 결과를 저장하는 곳.
  final void Function(KnowledgeStructure)? onDone;

  /// 같은 질문을 일반 RAG로 돌려 비교하는 화면을 연다. 없으면 버튼을 숨긴다.
  final void Function(KnowledgeStructure)? onCompare;

  /// 결과의 근거 확인된 개념으로 퀴즈를 연다. 없으면 버튼을 숨긴다.
  final void Function(KnowledgeStructure)? onQuiz;
  final StructureView Function(KnowledgeStructure) viewBuilder;

  @override
  State<ResultPage> createState() => _ResultPageState();
}

/// [클래스] ResultPage의 상태: 결과, 진행 단계, 오류, 체크포인트, 백그라운드 자동 이어하기 정보를 가진다.
class _ResultPageState extends State<ResultPage> with WidgetsBindingObserver {
  KnowledgeStructure? _result;
  Progress _progress = const Progress(Stage.intent);
  String? _error;
  late DateTime? _cachedAt = widget.cachedAt;

  /// 이번 질문에서 끝낸 단계. 다시 시도하면 여기서부터 이어서 한다.
  RunCheckpoint _checkpoint = RunCheckpoint();
  bool _running = false;

  /// 처리 중에 앱이 백그라운드로 간 적이 있는지.
  bool _wentBackground = false;

  /// 연결 오류로 멈췄고, 앱이 다시 앞으로 오면 자동으로 이어서 할지.
  bool _resumeOnForeground = false;

  /// 백그라운드 전환 때문에 자동으로 이어서 한 횟수(무한 반복 방지).
  int _autoResumes = 0;
  static const _maxAutoResumes = 2;

  /// [기능] 앱 생명주기 관찰을 등록하고, 저장된 결과(initial)가 없으면 새로 만들기를 시작한다.
  /// [UI/UX] 저장된 지도는 바로 보이고, 새 질문이면 처리 단계 화면이 바로 움직인다.
  /// [이전] Flutter 프레임워크(위젯 생성 시)
  /// [이후] _start()
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _result = widget.initial;
    if (_result == null) _start();
  }

  /// [기능] 앱 생명주기 관찰 등록을 해제한다.
  /// [UI/UX] 없음(화면을 닫은 뒤 불필요한 이어하기가 일어나지 않게 한다)
  /// [이전] Flutter 프레임워크(화면이 사라질 때)
  /// [이후] 없음
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// [기능] 앱이 다시 앞으로 오면 예약된 자동 이어하기를 실행하고, 처리 중 백그라운드로 가면 표시해 둔다.
  /// [UI/UX] 처리 중 다른 앱에 다녀와 연결이 끊겨도 돌아오면 끊긴 단계부터 저절로 이어진다.
  /// [이전] Flutter 프레임워크(앱 생명주기 상태가 바뀔 때, WidgetsBindingObserver)
  /// [이후] _resume()
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_resumeOnForeground && _error != null) {
        _resumeOnForeground = false;
        _autoResumes++;
        _resume();
      }
    } else if (_running &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden)) {
      _wentBackground = true;
    }
  }

  /// 처음부터 새로 만든다("새로 만들기").
  /// [기능] 체크포인트와 자동 이어하기 횟수를 비우고 결과·캐시 시각을 지운 뒤 처리를 시작한다.
  /// [UI/UX] 결과 화면이 처리 단계 화면으로 바뀌고 1단계부터 다시 진행된다.
  /// [이전] _ResultPageState.initState(), _CachedBanner의 "새로 만들기" 버튼(onRefresh)
  /// [이후] _run()
  Future<void> _start() {
    _checkpoint = RunCheckpoint();
    _autoResumes = 0;
    setState(() {
      _result = null;
      _cachedAt = null;
    });
    return _run();
  }

  /// 실패한 단계부터 이어서 한다("이어서 다시 시도", 앱 복귀).
  /// [기능] 체크포인트를 그대로 두고 처리를 다시 돌린다.
  /// [UI/UX] 끝낸 단계는 건너뛰고 실패한 단계부터 진행된다.
  /// [이전] _ProgressView의 "이어서 다시 시도" 버튼(onRetry), didChangeAppLifecycleState(), _fail()
  /// [이후] _run()
  Future<void> _resume() => _run();

  /// [기능] widget.run에 진행 콜백과 체크포인트를 넘겨 결과를 만들고, 성공하면 저장 콜백을 부른 뒤
  ///        결과를 띄운다. AI·파이프라인·형식 오류는 _fail()로 넘긴다.
  /// [UI/UX] 진행 단계 표시가 실시간으로 바뀌고, 끝나면 결과 구조 화면이 나온다.
  /// [이전] _ResultPageState._start(), _resume()
  /// [이후] widget.run(→ AppShell._runner()의 StructuredSearch.run()),
  ///        widget.onDone(→ AppStore.saveMap()), _fail()
  Future<void> _run() async {
    setState(() {
      _error = null;
      _progress = _checkpoint.progress;
    });
    _running = true;
    _wentBackground = false;
    try {
      final r = await widget.run!((p) {
        if (mounted) setState(() => _progress = p);
      }, _checkpoint);
      widget.onDone?.call(r);
      if (mounted) setState(() => _result = r);
    } on ClaudeException catch (e) {
      _fail(e.message, connection: e.connection);
    } on PipelineException catch (e) {
      _fail(e.message);
    } on FormatException {
      _fail('결과를 읽지 못했습니다. 다시 시도해 주세요.');
    } finally {
      _running = false;
    }
  }

  /// [기능] 오류 메시지를 기록하고, 백그라운드 중 연결이 끊긴 경우면 바로(또는 앱 복귀 때) 자동으로
  ///        이어서 하도록 한다(최대 _maxAutoResumes번).
  /// [UI/UX] 오류 카드와 "이어서 다시 시도" 버튼이 보이거나, 사용자가 누르지 않아도 저절로 이어진다.
  /// [이전] _ResultPageState._run()
  /// [이후] _resume()
  void _fail(String message, {bool connection = false}) {
    if (!mounted) return;
    setState(() => _error = message);
    // 앱이 백그라운드에 있는 동안 연결이 끊긴 경우는 사용자가 누르지 않아도
    // 앱으로 돌아왔을 때 끊긴 단계부터 이어서 한다.
    if (connection && _wentBackground && _autoResumes < _maxAutoResumes) {
      final now = WidgetsBinding.instance.lifecycleState;
      if (now == AppLifecycleState.resumed) {
        _autoResumes++;
        _resume();
      } else {
        _resumeOnForeground = true;
      }
    }
  }

  /// [기능] 결과가 있으면 (캐시 안내 띠 +) 구조 화면을, 없으면 처리 단계 화면을 그린다.
  ///        앱바에는 퀴즈·비교 버튼을 조건에 따라 붙인다.
  /// [UI/UX] 앱바 제목이 결과 종류(개념 지도 등)로 바뀌고, 퀴즈 아이콘은 퀴즈 화면, 비교 아이콘은
  ///        일반 RAG 비교 화면을 연다.
  /// [이전] Flutter 프레임워크(위젯 생성 시, setState 후 다시 그릴 때)
  /// [이후] widget.viewBuilder(→ StructureView), widget.onQuiz(→ AppShell._quizFromMap()),
  ///        widget.onCompare(→ AppShell._compare()), _CachedBanner, _ProgressView
  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      appBar: AppBar(
        title: Text(r?.kind.label ?? '답을 만드는 중'),
        actions: [
          if (r != null &&
              widget.onQuiz != null &&
              r.nodes.any((n) => n.quoteVerified == true))
            IconButton(
              tooltip: '이 지도로 퀴즈',
              icon: const Icon(Icons.quiz_outlined),
              onPressed: () => widget.onQuiz!(r),
            ),
          if (r != null && widget.onCompare != null)
            IconButton(
              tooltip: '일반 RAG와 비교',
              icon: const Icon(Icons.compare_arrows),
              onPressed: () => widget.onCompare!(r),
            ),
        ],
      ),
      body: SafeArea(
        child: r != null
            ? Column(
                children: [
                  if (_cachedAt != null)
                    _CachedBanner(
                      at: _cachedAt!,
                      onRefresh: widget.run == null ? null : _start,
                    ),
                  Expanded(child: widget.viewBuilder(r)),
                ],
              )
            : _ProgressView(
                question: widget.question,
                progress: _progress,
                error: _error,
                resumeFrom: _checkpoint.isEmpty ? null : _checkpoint.next,
                onRetry: _resume,
              ),
      ),
    );
  }
}

/// 저장된 결과를 재사용했다는 안내와 "새로 만들기".
class _CachedBanner extends StatelessWidget {
  const _CachedBanner({required this.at, required this.onRefresh});

  final DateTime at;
  final VoidCallback? onRefresh;

  /// [기능] 저장된 결과를 만든 날짜와 안내 문구, (가능하면) "새로 만들기" 버튼을 한 줄로 그린다.
  /// [UI/UX] 결과 위의 옅은 안내 띠. "새로 만들기"를 누르면 처음부터 다시 만든다.
  /// [이전] _ResultPageState.build()
  /// [이후] onRefresh(→ _ResultPageState._start())
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.xs,
        AppSpace.screen,
        AppSpace.xs,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        decoration: BoxDecoration(
          color: cs.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.history, size: 18, color: cs.onSecondaryContainer),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Text(
                '${at.month}월 ${at.day}일에 같은 질문으로 만든 결과입니다. '
                '점검 표시가 바뀌었다면 새로 만들어 보세요.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSecondaryContainer,
                ),
              ),
            ),
            if (onRefresh != null)
              TextButton(onPressed: onRefresh, child: const Text('새로 만들기')),
          ],
        ),
      ),
    );
  }
}

/// [클래스] 처리 단계 진행 화면: 단계 번호, 진행 막대, 질문, 단계 타임라인, 오류 카드를 보여 준다.
class _ProgressView extends StatelessWidget {
  const _ProgressView({
    required this.question,
    required this.progress,
    required this.error,
    required this.onRetry,
    this.resumeFrom,
  });

  final String question;
  final Progress progress;
  final String? error;
  final VoidCallback onRetry;

  /// 다시 시도하면 이어서 할 단계. null이면 처음부터 한다.
  final Stage? resumeFrom;

  /// 첫 LLM 호출 한 번이 1~3단계를 함께 처리한다.
  static const _firstCall = {Stage.intent, Stage.design, Stage.queries};

  /// [기능] 현재 단계와 오류 여부로 각 단계의 상태·세부 문구를 계산한다. 첫 LLM 호출이 처리하는
  ///        1~3단계는 진행 중엔 한 덩어리로 묶고, 끝나면 세 단계로 펼친다.
  /// [UI/UX] "n단계 중 m단계" 표시, 진행 막대, 질문 카드, 단계 타임라인, 실패 시 "이어서 다시 시도"
  ///        오류 카드를 보여 준다.
  /// [이전] _ResultPageState.build()
  /// [이후] StepTimeline, ErrorCard(다시 시도 → onRetry → _ResultPageState._resume())
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final plan = progress.plan;
    final current = progress.stage;
    final firstCall = _firstCall.contains(current);
    final done = firstCall ? 0 : current.index;

    /// [기능] 단계별 세부 문구(의도, 구조 종류, 검색어, 후보 수, 선별 결과)를 만든다. 정보가 없으면 null.
    /// [UI/UX] 타임라인 각 단계 아래의 작은 설명 글자.
    /// [이전] _ProgressView.build()의 단계 목록 만들기
    /// [이후] 없음(값만 돌려준다)
    String? detail(Stage s) => switch (s) {
      Stage.intent when plan != null =>
        '${plan.intent.label}${plan.useCourseRecords ? ' · 이수 내역 사용' : ''}',
      Stage.design when plan != null => plan.kind.label,
      Stage.queries when plan != null => plan.queries.join(' · '),
      Stage.retrieve when progress.found != null => '후보 ${progress.found}곳 찾음',
      Stage.rerank when progress.rerank != null => switch (progress.rerank!) {
        RerankOutcome.selected => '${progress.found}곳 중 ${progress.kept}곳 선별',
        RerankOutcome.skipped => '후보가 적어 모두 사용(${progress.kept}곳)',
        RerankOutcome.failed => '선별 생략 · 검색 점수 순 ${progress.kept}곳 사용',
      },
      _ => null,
    };
    final steps = <TimelineStep>[];
    if (firstCall) {
      // 한 번의 호출이 1~3단계를 함께 하므로 한 덩어리로 보여 준다.
      steps.add(
        TimelineStep(
          '질문 이해 · 구조 설계 · 검색어 만들기',
          error != null ? StepStatus.failed : StepStatus.running,
        ),
      );
    } else {
      for (final s in _firstCall) {
        steps.add(TimelineStep(s.label, StepStatus.done, detail: detail(s)));
      }
    }
    for (final s in Stage.values.where((s) => !_firstCall.contains(s))) {
      final state = firstCall || s.index > current.index
          ? StepStatus.waiting
          : s.index < current.index
          ? StepStatus.done
          : (error != null ? StepStatus.failed : StepStatus.running);
      steps.add(TimelineStep(s.label, state, detail: detail(s)));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.sm,
        AppSpace.screen,
        AppSpace.section,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                error != null
                    ? '답을 만들지 못했어요'
                    : '${Stage.values.length}단계 중 ${done + 1}단계',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: error != null ? cs.error : cs.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        SegmentProgress(total: Stage.values.length, done: done),
        const SizedBox(height: AppSpace.xl),
        Container(
          padding: const EdgeInsets.all(AppSpace.lg),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '질문',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpace.xs),
              Text(question, style: theme.textTheme.titleMedium),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.xxl),
        StepTimeline(steps: steps),
        if (error != null) ...[
          const SizedBox(height: AppSpace.sm),
          ErrorCard(
            message: resumeFrom == null
                ? error!
                : '$error\n끝낸 단계는 건너뛰고 '
                      "'${resumeFrom!.label}' 단계부터 이어서 합니다.",
            retryLabel: resumeFrom == null ? '다시 시도' : '이어서 다시 시도',
            onRetry: onRetry,
          ),
        ],
      ],
    );
  }
}
