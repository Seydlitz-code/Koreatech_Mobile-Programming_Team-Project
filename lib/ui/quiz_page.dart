// [파일] lib/ui/quiz_page.dart
// [역할] 퀴즈 화면. 문제를 준비(모으기·만들기)하는 진행 단계를 보여 주고, 객관식·OX·빈칸 문제를 풀게
//        한 뒤 결과와 개념별 이해도 변화를 보여 준다. 점검 탭과 결과 지도에서 연다.
import 'package:material_ui/material_ui.dart';

import '../ai/claude_client.dart';
import '../ai/pipeline.dart';
import '../ai/quiz.dart';
import '../library.dart';
import '../store.dart';
import 'common.dart';
import 'theme.dart';

/// [기능] 퀴즈 문제를 준비하는 함수 형식. 단계가 바뀔 때마다 onStage로 알리고 문제 목록을 돌려준다.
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

/// [클래스] QuizPage의 상태: 준비 단계, 현재 문제 번호, 고른 답, 채점 결과 목록을 가진다.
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

  /// [기능] 화면이 처음 만들어질 때 문제 준비를 시작한다.
  /// [UI/UX] 퀴즈 화면을 열자마자 "문제를 준비하고 있어요" 진행 단계가 움직이기 시작한다.
  /// [이전] Flutter 프레임워크(위젯 생성 시)
  /// [이후] _prepare()
  @override
  void initState() {
    super.initState();
    _prepare();
  }

  /// [기능] 빈칸 입력 컨트롤러를 정리한다.
  /// [UI/UX] 없음(화면을 닫을 때 메모리를 돌려준다)
  /// [이전] Flutter 프레임워크(화면이 사라질 때)
  /// [이후] 없음
  @override
  void dispose() {
    _cloze.dispose();
    super.dispose();
  }

  /// [기능] widget.load로 문제를 준비하며 단계·세부 내용을 기록하고, 다 되면 풀기를 시작한다.
  ///        AI·파이프라인 오류는 _error에 담는다.
  /// [UI/UX] 준비 단계 타임라인을 갱신하고, 실패하면 오류 카드와 다시 시도 버튼을 띄운다.
  /// [이전] _QuizPageState.initState(), 오류 카드의 다시 시도 버튼(ErrorCard.onRetry)
  /// [이후] widget.load(→ AppShell._quiz에서 넘긴 QuizMaker.prepare()), _start()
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

  /// [기능] 받은 문제 목록으로 첫 문제부터 새로 풀기 시작한다(결과 목록·완료 표시 초기화).
  /// [UI/UX] 준비 화면이나 결과 화면에서 첫 문제 화면으로 바뀐다.
  /// [이전] _QuizPageState._prepare(), 결과 화면의 "틀린 문제 다시 풀기" 버튼(_result)
  /// [이후] _reset()
  void _start(List<QuizQuestion> qs) => setState(() {
    _questions = qs;
    _i = 0;
    _results.clear();
    _done = false;
    _reset();
  });

  /// [기능] 지금 문제의 고른 답·채점 여부·빈칸 입력을 비운다.
  /// [UI/UX] 새 문제가 아무것도 고르지 않은 상태로 보인다.
  /// [이전] _QuizPageState._start(), _next(), _report()
  /// [이후] 없음(상태만 바꾼다)
  void _reset() {
    _response = null;
    _checked = false;
    _cloze.clear();
  }

  /// [기능] 지금 풀고 있는 문제.
  QuizQuestion get _q => _questions![_i];

  /// 지금 문제에 답하기 전의 점검 기록. 신고하면 이 상태로 되돌린다.
  CheckEntry? _before;

  /// [기능] 고른 답을 채점하고, 신고 대비로 이전 점검 기록을 남긴 뒤 이해도·복습 일정을 갱신해
  ///        결과 목록에 넣는다.
  /// [UI/UX] "정답 확인"을 누르면 정답·오답 색과 해설·근거 블록이 나타난다.
  /// [이전] 사용자가 하단 "정답 확인" 버튼을 누를 때(_bottomBar의 onPressed)
  /// [이후] QuizQuestion.grade(), AppStore.checkOf(), AppStore.answerQuiz()
  void _check() {
    final correct = _q.grade(_response!);
    _before = widget.store.checkOf(_q.concept);
    final change = widget.store.answerQuiz(_q, correct);
    setState(() {
      _checked = true;
      _results.add((_q, correct, change));
    });
  }

  /// [기능] 다음 문제로 넘어가고, 마지막 문제였으면 완료 상태로 바꾼다.
  /// [UI/UX] "다음 문제"면 다음 문제가, "결과 보기"면 퀴즈 결과 화면이 나온다.
  /// [이전] 사용자가 하단 "다음 문제/결과 보기" 버튼을 누를 때(_bottomBar의 onPressed)
  /// [이후] _reset()
  void _next() => setState(() {
    if (_i + 1 >= _questions!.length) {
      _done = true;
    } else {
      _i++;
      _reset();
    }
  });

  /// "이 문제 이상해요": 지우고 다음 문제로. 결과에는 넣지 않는다.
  /// [기능] 이미 채점했으면 결과와 이해도 변화를 되돌리고, 저장된 문제를 지운 뒤 목록에서 빼낸다.
  /// [UI/UX] "이 문제는 다시 내지 않습니다." 스낵바를 띄우고 다음 문제(없으면 결과)로 넘어간다.
  /// [이전] 사용자가 하단 "이 문제 이상해요" 버튼을 누를 때(_bottomBar의 onPressed)
  /// [이후] AppStore.restoreCheck(), AppStore.deleteQuizItem(), _reset()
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

  /// [기능] 상태에 따라 준비 화면·문제 화면·결과 화면 중 하나를 고르고 앱바와 하단 버튼 줄을 붙인다.
  /// [UI/UX] 앱바에 "n / 전체"와 맞힘·틀림 색이 칠해진 진행 막대를 보여 준다.
  /// [이전] Flutter 프레임워크(위젯 생성 시, setState 후 다시 그릴 때)
  /// [이후] _preparing(), _question(), _result(), _bottomBar()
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

  /// [기능] 문제 준비 단계(QuizStage)마다 대기·진행·완료·실패 상태를 계산해 타임라인으로 그린다.
  /// [UI/UX] "문제를 준비하고 있어요" 제목과 단계 타임라인, 실패 시 다시 시도 오류 카드를 보여 준다.
  /// [이전] _QuizPageState.build()
  /// [이후] StepTimeline, ErrorCard(다시 시도 → _prepare())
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

  /// [기능] 지금 문제의 개념·유형 태그, 질문, 답 입력 영역, 채점 뒤 피드백을 세로로 쌓는다.
  /// [UI/UX] 문제 풀기 화면 본문. 정답 확인 뒤에는 정답 여부·해설·원문 근거가 아래에 붙는다.
  /// [이전] _QuizPageState.build()
  /// [이후] _answerInput(), _Feedback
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
  /// [기능] 채점 전에는 "정답 확인", 채점 뒤에는 "다음 문제/결과 보기" 버튼과 신고 버튼을 놓는다.
  /// [UI/UX] 답을 고르기 전엔 정답 확인 버튼이 비활성이고, 왼쪽에 "이 문제 이상해요" 버튼이 있다.
  /// [이전] _QuizPageState.build()
  /// [이후] _report(), _check(), _next()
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

  /// [기능] 문제 유형에 맞는 답 입력 위젯 목록을 만든다(객관식 선지, O/X 두 칸, 빈칸 입력란).
  ///        채점 전·후로 선지의 바탕·테두리·아이콘 색을 달리 계산한다.
  /// [UI/UX] 선지를 누르면 고른 표시가 되고, 정답 확인 뒤엔 정답은 초록, 내가 고른 오답은 빨강으로 보인다.
  /// [이전] _QuizPageState._question()
  /// [이후] 없음(위젯만 돌려준다. 선지를 누르면 _response만 바뀐다)
  List<Widget> _answerInput(BuildContext context, QuizQuestion q) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final study = StudyColors.from(context);
    final answer = q.type == QuizType.mcq ? q.answerIndex : q.answerBool;

    // (바탕, 테두리, 글자, 상태 아이콘)
    /// [기능] 선지 값 하나의 (바탕, 테두리, 글자색, 아이콘)을 채점 여부·정답·고른 답에 따라 정한다.
    /// [UI/UX] 고른 선지, 정답, 틀린 선택을 색으로 구분해 보여 준다.
    /// [이전] _answerInput 안의 option()
    /// [이후] 없음(값만 돌려준다)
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

    /// [기능] 선지 하나를 둥근 카드 버튼으로 만든다. 채점 전에만 누를 수 있고 누르면 그 값을 답으로 고른다.
    /// [UI/UX] 객관식 선지 줄, O/X 큰 버튼. 채점 뒤엔 오른쪽에 정답·오답 아이콘이 붙는다.
    /// [이전] _answerInput()의 객관식·OX 분기
    /// [이후] look()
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

  /// [기능] 결과 목록으로 정답 수, 개념별 맞힘·틀림 표시와 복습 변화 문구, 틀린 문제 목록을 만든다.
  /// [UI/UX] "n문제 중 m개 정답" 카드, 개념별 이해도 변화 목록, 틀린 개념 지도 보기·틀린 문제 다시 풀기·
  ///        점검으로 돌아가기 버튼을 보여 준다.
  /// [이전] _QuizPageState.build()
  /// [이후] widget.onAsk(→ AppShell._ask()), _start(), Navigator.pop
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

    /// [기능] 개념의 마지막 답과 복습 변화로 "내일 다시 복습", "알아요로 변경", "n일 뒤 복습" 문구를 만든다.
    /// [UI/UX] 결과 목록 각 개념 오른쪽의 상태 알약 글자.
    /// [이전] _result()의 개념별 ListTile
    /// [이후] 없음(값만 돌려준다)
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

  /// [기능] 문제 유형에 맞춰 정답을 글로 만든다(객관식 "n번 선지", OX "O/X", 빈칸 정답어).
  /// [UI/UX] 틀렸을 때 "정답은 …" 띠에 들어가는 글자.
  /// [이전] _Feedback.build()
  /// [이후] 없음(값만 돌려준다)
  String get _answerText => switch (question.type) {
    QuizType.mcq =>
      '${question.answerIndex + 1}번 ${question.choices[question.answerIndex]}',
    QuizType.ox => question.answerBool ? 'O' : 'X',
    QuizType.cloze => question.answer,
  };

  /// [기능] 정답 여부 띠, 해설, 원문 인용 블록, 원문 보기 버튼을 세로로 그린다.
  /// [UI/UX] 정답 확인 뒤 문제 아래에 붙는 피드백. "원문 보기"를 누르면 PDF 뷰어로 간다.
  /// [이전] _QuizPageState._question()에서 _Feedback 생성 시
  /// [이후] onOpenSource(→ AppShell._open(), PDF 뷰어)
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
