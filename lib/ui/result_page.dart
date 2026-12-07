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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _result = widget.initial;
    if (_result == null) _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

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
  Future<void> _resume() => _run();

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final plan = progress.plan;
    final current = progress.stage;
    final firstCall = _firstCall.contains(current);
    final done = firstCall ? 0 : current.index;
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
