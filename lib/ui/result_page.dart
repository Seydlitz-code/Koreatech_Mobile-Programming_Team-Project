import 'package:material_ui/material_ui.dart';

import '../ai/claude_client.dart';
import '../ai/pipeline.dart';
import '../ai/structure.dart';
import 'common.dart';
import 'structure/structure_view.dart';

typedef StructureRunner =
    Future<KnowledgeStructure> Function(void Function(Progress) onProgress);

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

class _ResultPageState extends State<ResultPage> {
  KnowledgeStructure? _result;
  Progress _progress = const Progress(Stage.intent);
  String? _error;
  late DateTime? _cachedAt = widget.cachedAt;

  @override
  void initState() {
    super.initState();
    _result = widget.initial;
    if (_result == null) _start();
  }

  Future<void> _start() async {
    setState(() {
      _result = null;
      _cachedAt = null;
      _error = null;
      _progress = const Progress(Stage.intent);
    });
    try {
      final r = await widget.run!((p) {
        if (mounted) setState(() => _progress = p);
      });
      widget.onDone?.call(r);
      if (mounted) setState(() => _result = r);
    } on ClaudeException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on PipelineException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      if (mounted) setState(() => _error = '결과를 읽지 못했습니다. 다시 시도해 주세요.');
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
                onRetry: _start,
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
  });

  final String question;
  final Progress progress;
  final String? error;
  final VoidCallback onRetry;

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
          ErrorCard(message: error!, onRetry: onRetry),
        ],
      ],
    );
  }
}
