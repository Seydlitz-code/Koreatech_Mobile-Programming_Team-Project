import 'package:material_ui/material_ui.dart';

import '../ai/claude_client.dart';
import '../ai/pipeline.dart';
import '../ai/quiz.dart';
import '../library.dart';
import '../store.dart';
import 'common.dart';
import 'theme.dart';

typedef QuizLoader =
    Future<List<QuizQuestion>> Function(
      void Function(QuizStage stage, String detail) onStage,
    );

/// 퀴즈 화면: 준비(문제 모으기·만들기) → 문제 풀기 → 결과.
/// 답할 때마다 이해도와 복습 일정이 바뀐다.
class QuizPage extends StatefulWidget {
  const QuizPage({
    super.key,
    required this.title,
    required this.load,
    required this.store,
    required this.docs,
    required this.onOpenSource,
    required this.onAsk,
  });

  final String title;
  final QuizLoader load;
  final AppStore store;
  final List<PdfDoc> docs;
  final void Function(PdfDoc doc, int page, String quote) onOpenSource;
  final void Function(String question) onAsk;

  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  List<QuizQuestion>? _questions;
  final _stages = <QuizStage, String>{};
  QuizStage? _stage;
  String? _error;

  var _i = 0;
  Object? _response;
  var _checked = false;
  final _cloze = TextEditingController();
  final _results = <(QuizQuestion, bool, ReviewChange)>[];
  var _done = false;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    _cloze.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    setState(() {
      _error = null;
      _stages.clear();
      _stage = QuizStage.pick;
    });
    try {
      final qs = await widget.load((stage, detail) {
        if (mounted) {
          setState(() {
            _stage = stage;
            _stages[stage] = detail;
          });
        }
      });
      if (mounted) _start(qs);
    } on ClaudeException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on PipelineException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _start(List<QuizQuestion> qs) => setState(() {
    _questions = qs;
    _i = 0;
    _results.clear();
    _done = false;
    _reset();
  });

  void _reset() {
    _response = null;
    _checked = false;
    _cloze.clear();
  }

  QuizQuestion get _q => _questions![_i];

  /// 지금 문제에 답하기 전의 점검 기록. 신고하면 이 상태로 되돌린다.
  CheckEntry? _before;

  void _check() {
    final correct = _q.grade(_response!);
    _before = widget.store.checkOf(_q.concept);
    final change = widget.store.answerQuiz(_q, correct);
    setState(() {
      _checked = true;
      _results.add((_q, correct, change));
    });
  }

  void _next() => setState(() {
    if (_i + 1 >= _questions!.length) {
      _done = true;
    } else {
      _i++;
      _reset();
    }
  });

  /// "이 문제 이상해요": 지우고 다음 문제로. 결과에는 넣지 않는다.
  void _report() {
    final q = _q;
    if (_checked) {
      // 이미 채점했으면 그 답과 이해도 변화를 없던 일로 한다.
      _results.removeLast();
      widget.store.restoreCheck(q.concept, _before);
    }
    if (q.id != null) widget.store.deleteQuizItem(q.id!);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('이 문제는 다시 내지 않습니다.')));
    setState(() {
      _questions = [..._questions!]..removeAt(_i);
      if (_questions!.isEmpty || _i >= _questions!.length) {
        _done = true;
      } else {
        _reset();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final qs = _questions;
    final theme = Theme.of(context);
    final asking = qs != null && !_done;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          qs == null
              ? '퀴즈 만드는 중'
              : _done
              ? '퀴즈 결과'
              : widget.title,
        ),
        actions: [
          if (asking)
            Padding(
              padding: const EdgeInsets.only(right: AppSpace.lg),
              child: Center(
                child: Text(
                  '${_i + 1} / ${qs.length}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ),
        ],
        bottom: asking
            ? PreferredSize(
                preferredSize: const Size.fromHeight(14),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.screen,
                    0,
                    AppSpace.screen,
                    AppSpace.sm,
                  ),
                  child: SegmentProgress(
                    total: qs.length,
                    done: _i + (_checked ? 1 : 0),
                    active: !_checked,
                    // 푼 문제는 맞힘(초록)·틀림(빨강)으로 칠한다.
                    marks: [
                      for (var i = 0; i < qs.length; i++)
                        i < _results.length ? _results[i].$2 : null,
                    ],
                  ),
                ),
              )
            : null,
      ),
      bottomNavigationBar: asking ? _bottomBar(context) : null,
      body: SafeArea(
        child: qs == null
            ? _preparing(context)
            : _done
            ? _result(context)
            : _question(context),
      ),
    );
  }

  Widget _preparing(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.lg,
        AppSpace.screen,
        AppSpace.section,
      ),
      children: [
        Text('문제를 준비하고 있어요', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpace.xs),
        Text(
          '원문에서 근거를 찾은 문제만 냅니다.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpace.xxl),
        StepTimeline(
          steps: [
            for (final s in QuizStage.values)
              TimelineStep(
                s.label,
                _error != null && s == _stage
                    ? StepStatus.failed
                    : _stage != null && s.index < _stage!.index
                    ? StepStatus.done
                    : s == _stage
                    ? StepStatus.running
                    : StepStatus.waiting,
                detail: (_stages[s] ?? '').isEmpty ? null : _stages[s],
              ),
          ],
        ),
        if (_error != null) ErrorCard(message: _error!, onRetry: _prepare),
      ],
    );
  }

  Widget _question(BuildContext context) {
    final theme = Theme.of(context);
    final q = _q;
    final correct = _checked ? _results.last.$2 : null;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.screen,
              AppSpace.md,
              AppSpace.screen,
              AppSpace.xl,
            ),
            children: [
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.sm,
                children: [
                  StatusPill(q.concept, tone: PillTone.primary),
                  StatusPill(q.type.label),
                ],
              ),
              const SizedBox(height: AppSpace.md),
              Text(q.question, style: theme.textTheme.titleLarge),
              const SizedBox(height: AppSpace.xl),
              ..._answerInput(context, q),
              if (_checked) ...[
                const SizedBox(height: AppSpace.xl),
                _Feedback(
                  question: q,
                  correct: correct!,
                  doc: widget.docs.where((d) => d.id == q.docId).firstOrNull,
                  onOpenSource: widget.onOpenSource,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// 하단 고정 버튼 줄. Scaffold 아래에 두어 스낵바가 그 위에 뜨게 한다.
  Widget _bottomBar(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cs.surface,
          border: Border(top: BorderSide(color: cs.outlineVariant)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.screen,
            AppSpace.md,
            AppSpace.screen,
            AppSpace.md,
          ),
          child: Row(
            children: [
              // Spacer만 남겨 flex 경쟁을 없앤다. Flexible을 같이 쓰면 둘이
              // 남은 폭을 반씩 나눠 가져가 세로 화면에서 글자가 잘린다.
              TextButton.icon(
                onPressed: _report,
                icon: const Icon(Icons.flag_outlined, size: 18),
                label: const Text('이 문제 이상해요', maxLines: 1),
              ),
              const Spacer(),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 112),
                child: !_checked
                    ? FilledButton(
                        onPressed: _response == null ? null : _check,
                        child: const Text('정답 확인'),
                      )
                    : FilledButton(
                        onPressed: _next,
                        child: Text(
                          _i + 1 >= _questions!.length ? '결과 보기' : '다음 문제',
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _answerInput(BuildContext context, QuizQuestion q) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final study = StudyColors.from(context);
    final answer = q.type == QuizType.mcq ? q.answerIndex : q.answerBool;

    // (바탕, 테두리, 글자, 상태 아이콘)
    (Color, Color, Color, IconData?) look(Object value) {
      if (!_checked) {
        return _response == value
            ? (cs.primaryContainer, cs.primary, cs.onPrimaryContainer, null)
            : (
                cs.surfaceContainerLowest,
                cs.outlineVariant,
                cs.onSurface,
                null,
              );
      }
      if (value == answer) {
        return (
          study.knownContainer,
          study.known,
          study.onKnownContainer,
          Icons.check_circle,
        );
      }
      if (_response == value) {
        return (
          study.unknownContainer,
          study.unknown,
          study.onUnknownContainer,
          Icons.cancel,
        );
      }
      return (
        cs.surfaceContainerLowest,
        cs.outlineVariant,
        cs.onSurfaceVariant,
        null,
      );
    }

    Widget option(
      Object value,
      Widget Function(Color fg) child, {
      double height = 56,
      Alignment align = Alignment.centerLeft,
    }) {
      final (bg, border, fg, icon) = look(value);
      final strong = border != cs.outlineVariant;
      return Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: border, width: strong ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          // 눌렀을 때 남는 하이라이트가 한 선지만 어둡게 보이는 원인이라 끈다.
          highlightColor: Colors.transparent,
          onTap: _checked ? null : () => setState(() => _response = value),
          child: Stack(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: height,
                  minWidth: double.infinity,
                ),
                child: Align(alignment: align, child: child(fg)),
              ),
              if (icon != null)
                Positioned(
                  right: 12,
                  top: 0,
                  bottom: 0,
                  child: Icon(icon, color: border, size: 22),
                ),
            ],
          ),
        ),
      );
    }

    return switch (q.type) {
      QuizType.mcq => [
        for (var i = 0; i < q.choices.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.sm),
            child: option(
              i,
              (fg) => Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 44, 10),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: fg.withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        '${i + 1}',
                        style: theme.textTheme.labelMedium?.copyWith(color: fg),
                      ),
                    ),
                    const SizedBox(width: AppSpace.md),
                    Expanded(
                      child: Text(
                        q.choices[i],
                        style: theme.textTheme.bodyLarge?.copyWith(color: fg),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
      QuizType.ox => [
        Row(
          children: [
            for (final (v, t) in [(true, 'O'), (false, 'X')]) ...[
              Expanded(
                child: option(
                  v,
                  (fg) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        t,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: fg,
                          fontSize: 34,
                        ),
                      ),
                      if (_checked && (v == answer || v == _response))
                        Text(
                          v == answer
                              ? (v == _response ? '내 답 · 정답' : '정답')
                              : '내 답',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: fg,
                          ),
                        ),
                    ],
                  ),
                  height: 84,
                  align: Alignment.center,
                ),
              ),
              if (v) const SizedBox(width: AppSpace.md),
            ],
          ],
        ),
      ],
      QuizType.cloze => [
        TextField(
          key: const Key('clozeField'),
          controller: _cloze,
          enabled: !_checked,
          style: theme.textTheme.bodyLarge,
          decoration: const InputDecoration(
            labelText: '빈칸에 들어갈 말',
            prefixIcon: Icon(Icons.edit_outlined),
          ),
          onChanged: (v) =>
              setState(() => _response = v.trim().isEmpty ? null : v),
        ),
      ],
    };
  }

  Widget _result(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final study = StudyColors.from(context);
    final right = _results.where((r) => r.$2).length;
    // 개념별: 맞힘·틀림 표시와 마지막 변화.
    final byConcept = <String, (List<bool>, ReviewChange)>{};
    for (final (q, ok, change) in _results) {
      final prev = byConcept[q.concept];
      byConcept[q.concept] = ([...?prev?.$1, ok], change);
    }
    final wrong = [
      for (final r in _results)
        if (!r.$2) r.$1,
    ];
    final now = DateTime.now();
    String changeText(ReviewChange c, bool lastOk) {
      if (!lastOk) return '내일 다시 복습';
      if (c.after == Understanding.known && c.before != Understanding.known) {
        return '알아요로 변경';
      }
      final days = (c.dueAt.difference(now).inHours / 24).round();
      return days <= 0 ? '오늘 다시 복습' : '$days일 뒤 복습';
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.lg,
        AppSpace.screen,
        AppSpace.section,
      ),
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpace.xl),
          decoration: BoxDecoration(
            color: cs.primaryContainer,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _results.isEmpty
                    ? '푼 문제가 없습니다'
                    : '${_results.length}문제 중 $right개 정답',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: cs.onPrimaryContainer,
                ),
              ),
              if (_results.isNotEmpty) ...[
                const SizedBox(height: AppSpace.md),
                SegmentProgress(
                  total: _results.length,
                  done: right,
                  active: false,
                ),
              ],
            ],
          ),
        ),
        if (byConcept.isNotEmpty) ...[
          const SizedBox(height: AppSpace.xxl),
          const SectionTitle('이해도가 이렇게 바뀌었어요'),
          GroupCard(
            children: [
              for (final MapEntry(key: label, value: (marks, change))
                  in byConcept.entries)
                ListTile(
                  title: Text(label, style: theme.textTheme.titleSmall),
                  subtitle: Row(
                    children: [
                      for (final m in marks)
                        Padding(
                          padding: const EdgeInsets.only(right: 2, top: 4),
                          child: Icon(
                            m ? Icons.check_circle : Icons.cancel,
                            size: 16,
                            color: m ? study.known : study.unknown,
                          ),
                        ),
                    ],
                  ),
                  trailing: StatusPill(
                    changeText(change, marks.last),
                    tone: marks.last ? PillTone.known : PillTone.unknown,
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: AppSpace.xxl),
        if (wrong.isNotEmpty) ...[
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              widget.onAsk('${wrong.first.concept}이(가) 이해가 안 돼');
            },
            icon: const Icon(Icons.hub_outlined),
            label: const Text('틀린 개념 지도로 보기'),
          ),
          const SizedBox(height: AppSpace.sm),
          OutlinedButton.icon(
            onPressed: () => _start([...wrong]),
            icon: const Icon(Icons.replay),
            label: const Text('틀린 문제 다시 풀기'),
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('점검으로 돌아가기'),
        ),
      ],
    );
  }
}

/// 정답 확인 뒤: 결과 띠 + 해설 + 근거 블록.
class _Feedback extends StatelessWidget {
  const _Feedback({
    required this.question,
    required this.correct,
    required this.doc,
    required this.onOpenSource,
  });

  final QuizQuestion question;
  final bool correct;
  final PdfDoc? doc;
  final void Function(PdfDoc doc, int page, String quote) onOpenSource;

  String get _answerText => switch (question.type) {
    QuizType.mcq =>
      '${question.answerIndex + 1}번 ${question.choices[question.answerIndex]}',
    QuizType.ox => question.answerBool ? 'O' : 'X',
    QuizType.cloze => question.answer,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = question;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatusBand(
          icon: correct ? Icons.check_circle : Icons.cancel,
          text: correct ? '정답이에요' : '정답은 $_answerText',
          tone: correct ? PillTone.known : PillTone.unknown,
        ),
        if (q.explanation.isNotEmpty) ...[
          const SizedBox(height: AppSpace.md),
          Text(q.explanation, style: theme.textTheme.bodyMedium),
        ],
        const SizedBox(height: AppSpace.md),
        QuoteBlock(
          quote: q.quote,
          verified: true,
          verifiedText: '원문에서 이 구절을 확인했습니다',
          source: doc == null ? null : '근거: ${doc!.title} ${q.page}쪽',
        ),
        if (doc != null) ...[
          const SizedBox(height: AppSpace.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => onOpenSource(doc!, q.page, q.quote),
              icon: const Icon(Icons.menu_book_outlined),
              label: const Text('원문 보기'),
            ),
          ),
        ],
      ],
    );
  }
}
