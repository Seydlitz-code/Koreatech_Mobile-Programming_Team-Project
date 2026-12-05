import 'package:material_ui/material_ui.dart';

import '../ai/claude_client.dart';
import '../ai/pipeline.dart';
import '../ai/structure.dart';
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
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
        child: Row(
          children: [
            Icon(Icons.history, size: 18, color: scheme.onSecondaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${at.month}월 ${at.day}일에 같은 질문으로 만든 결과입니다. '
                '점검 표시가 바뀌었다면 새로 만들어 보세요.',
                style: TextStyle(
                  color: scheme.onSecondaryContainer,
                  fontSize: 13,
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
    final scheme = Theme.of(context).colorScheme;
    final plan = progress.plan;
    final current = progress.stage;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('질문', style: TextStyle(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 6),
        Card(
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              question,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ),
        const SizedBox(height: 20),
        for (final s in Stage.values)
          _StageRow(
            stage: s,
            state: _stateOf(s, current),
            failed: error != null && _stateOf(s, current) == _St.running,
            detail: switch (s) {
              Stage.intent when plan != null =>
                '${plan.intent.label}${plan.useCourseRecords ? ' · 이수 내역 사용' : ''}',
              Stage.design when plan != null => plan.kind.label,
              Stage.queries when plan != null => plan.queries.join(' · '),
              Stage.retrieve when progress.found != null =>
                '후보 ${progress.found}곳 찾음',
              Stage.rerank when progress.rerank != null => switch (progress
                  .rerank!) {
                RerankOutcome.selected =>
                  '${progress.found}곳 중 ${progress.kept}곳 선별',
                RerankOutcome.skipped => '후보가 적어 모두 사용(${progress.kept}곳)',
                RerankOutcome.failed => '선별 생략 · 검색 점수 순 ${progress.kept}곳 사용',
              },
              _ => null,
            },
          ),
        if (error != null) ...[
          const SizedBox(height: 16),
          Card(
            elevation: 0,
            color: scheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    error!,
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('다시 시도'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  static _St _stateOf(Stage s, Stage current) {
    if (_firstCall.contains(current)) {
      return _firstCall.contains(s) ? _St.running : _St.waiting;
    }
    if (s.index < current.index) return _St.done;
    return s == current ? _St.running : _St.waiting;
  }
}

enum _St { done, running, waiting }

class _StageRow extends StatelessWidget {
  const _StageRow({
    required this.stage,
    required this.state,
    required this.failed,
    this.detail,
  });

  final Stage stage;
  final _St state;
  final bool failed;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Widget mark = switch (state) {
      _ when failed => Icon(Icons.error, color: scheme.error),
      _St.done => const Icon(Icons.check_circle, color: Color(0xFF12A46B)),
      _St.running => const SizedBox(
        width: 22,
        height: 22,
        child: Padding(
          padding: EdgeInsets.all(2),
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      ),
      _St.waiting => Icon(
        Icons.radio_button_unchecked,
        color: scheme.outlineVariant,
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          mark,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${stage.index + 1}. ${stage.label}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: state == _St.waiting
                        ? scheme.onSurfaceVariant
                        : null,
                  ),
                ),
                if (detail != null)
                  Text(
                    detail!,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
