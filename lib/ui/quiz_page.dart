import 'package:material_ui/material_ui.dart';

import '../ai/claude_client.dart';
import '../ai/pipeline.dart';
import '../ai/quiz.dart';
import '../library.dart';
import '../store.dart';
import 'structure/structure_view.dart';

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

  void _check() {
    final correct = _q.grade(_response!);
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
    final String title;
    if (qs == null) {
      title = '퀴즈 만드는 중';
    } else if (_done) {
      title = '퀴즈 결과';
    } else {
      title = '${widget.title} ${_i + 1} / ${qs.length}';
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        bottom: qs == null || _done
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(4),
                child: LinearProgressIndicator(value: (_i + 1) / qs.length),
              ),
      ),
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
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        for (final s in QuizStage.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_error != null && s == _stage)
                  Icon(Icons.error, color: scheme.error)
                else if (_stage != null && s.index < _stage!.index)
                  const Icon(Icons.check_circle, color: knownColor)
                else if (s == _stage)
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: Padding(
                      padding: EdgeInsets.all(2),
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                  )
                else
                  Icon(
                    Icons.radio_button_unchecked,
                    color: scheme.outlineVariant,
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${s.index + 1}. ${s.label}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      if ((_stages[s] ?? '').isNotEmpty)
                        Text(
                          _stages[s]!,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (_error != null)
          Card(
            elevation: 0,
            color: scheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _error!,
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _prepare,
                    icon: const Icon(Icons.refresh),
                    label: const Text('다시 시도'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _question(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final q = _q;
    final correct = _checked ? _results.last.$2 : null;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                children: [
                  Chip(label: Text(q.concept)),
                  const SizedBox(width: 8),
                  Text(
                    q.type.label,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Card(
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    q.question,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      height: 1.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ..._answerInput(context, q),
              if (_checked) ...[
                const SizedBox(height: 16),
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
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Row(
            children: [
              TextButton(onPressed: _report, child: const Text('이 문제 이상해요')),
              const Spacer(),
              if (!_checked)
                FilledButton(
                  onPressed: _response == null ? null : _check,
                  child: const Text('정답 확인'),
                )
              else
                FilledButton(
                  onPressed: _next,
                  child: Text(_i + 1 >= _questions!.length ? '결과 보기' : '다음 문제'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _answerInput(BuildContext context, QuizQuestion q) {
    final scheme = Theme.of(context).colorScheme;
    Color? tone(Object value) {
      if (!_checked) return _response == value ? scheme.primary : null;
      if (value == (q.type == QuizType.mcq ? q.answerIndex : q.answerBool)) {
        return knownColor;
      }
      return _response == value ? unknownColor : null;
    }

    Widget option(Object value, Widget child, {double? height}) {
      final c = tone(value);
      return Material(
        color: c == null
            ? scheme.surfaceContainerLowest
            : c.withValues(alpha: 0.12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: c ?? scheme.outlineVariant,
            width: c == null ? 1 : 2,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _checked ? null : () => setState(() => _response = value),
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Center(widthFactor: 1, child: child),
            ),
          ),
        ),
      );
    }

    return switch (q.type) {
      QuizType.mcq => [
        for (var i = 0; i < q.choices.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: option(
              i,
              Align(
                alignment: Alignment.centerLeft,
                child: Text('${'①②③④'[i]} ${q.choices[i]}'),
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
                  Text(
                    t,
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  height: 80,
                ),
              ),
              if (v) const SizedBox(width: 12),
            ],
          ],
        ),
      ],
      QuizType.cloze => [
        TextField(
          key: const Key('clozeField'),
          controller: _cloze,
          enabled: !_checked,
          decoration: const InputDecoration(
            labelText: '빈칸에 들어갈 말',
            border: OutlineInputBorder(),
          ),
          onChanged: (v) =>
              setState(() => _response = v.trim().isEmpty ? null : v),
        ),
      ],
    };
  }

  Widget _result(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          _results.isEmpty ? '푼 문제가 없습니다' : '${_results.length}문제 중 $right개 정답',
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        if (byConcept.isNotEmpty)
          Text(
            '이해도가 이렇게 바뀌었어요',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        const SizedBox(height: 6),
        for (final MapEntry(key: label, value: (marks, change))
            in byConcept.entries)
          Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(label),
              subtitle: Text(marks.map((m) => m ? '✓' : '✗').join()),
              trailing: Text(
                changeText(change, marks.last),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: marks.last ? knownColor : unknownColor,
                ),
              ),
            ),
          ),
        const SizedBox(height: 16),
        if (wrong.isNotEmpty) ...[
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              widget.onAsk('${wrong.first.concept}이(가) 이해가 안 돼');
            },
            child: const Text('틀린 개념 지도로 보기'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => _start([...wrong]),
            child: const Text('틀린 문제 다시 풀기'),
          ),
          const SizedBox(height: 8),
        ],
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('점검으로 돌아가기'),
        ),
      ],
    );
  }
}

/// 정답 확인 뒤의 근거 패널.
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
      '${'①②③④'[question.answerIndex]} ${question.choices[question.answerIndex]}',
    QuizType.ox => question.answerBool ? 'O' : 'X',
    QuizType.cloze => question.answer,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final q = question;
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              correct ? '✓ 정답이에요' : '✗ 정답은 $_answerText',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: correct ? knownColor : unknownColor,
              ),
            ),
            if (q.explanation.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(q.explanation, style: const TextStyle(height: 1.5)),
            ],
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                border: Border(
                  left: BorderSide(color: scheme.primary, width: 3),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('“${q.quote}”', style: const TextStyle(height: 1.5)),
                  const SizedBox(height: 6),
                  const Row(
                    children: [
                      Icon(
                        Icons.verified_outlined,
                        size: 16,
                        color: knownColor,
                      ),
                      SizedBox(width: 4),
                      Text(
                        '원문에서 이 구절을 확인했습니다',
                        style: TextStyle(color: knownColor, fontSize: 13),
                      ),
                    ],
                  ),
                  if (doc != null)
                    Text(
                      '근거: ${doc!.title} ${q.page}쪽',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
            if (doc != null) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => onOpenSource(doc!, q.page, q.quote),
                  icon: const Icon(Icons.menu_book_outlined),
                  label: const Text('원문 보기'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
