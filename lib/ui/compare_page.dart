// [파일] lib/ui/compare_page.dart
// [역할] "일반 RAG와 비교" 화면. 같은 질문을 일반 RAG(질문 그대로 검색 → 문장 답변)로 돌려,
//        앱의 차별화 RAG 결과(구조·인용 검증)와 표로 나란히 비교해 보여 준다.
import 'package:material_ui/material_ui.dart';

import '../ai/claude_client.dart';
import '../ai/pipeline.dart';
import '../ai/structure.dart';
import 'common.dart';

/// 같은 질문을 일반 RAG(질문 그대로 검색 → 문장 답변)로도 돌려
/// 차별화 RAG 결과와 나란히 비교한다.
class ComparePage extends StatefulWidget {
  const ComparePage({
    super.key,
    required this.question,
    required this.structure,
    required this.runBaseline,
  });

  final String question;
  final KnowledgeStructure structure;
  final Future<BaselineAnswer> Function() runBaseline;

  @override
  State<ComparePage> createState() => _ComparePageState();
}

/// [클래스] 비교 화면의 상태(일반 RAG 답변 또는 오류 문구).
class _ComparePageState extends State<ComparePage> {
  /// [기능] 일반 RAG가 돌려준 답. null이면 아직 받는 중.
  BaselineAnswer? _answer;

  /// [기능] 일반 RAG 실행 중 난 오류 문구.
  String? _error;

  /// [기능] 화면이 처음 만들어질 때 일반 RAG 실행을 시작한다.
  /// [UI/UX] 비교 화면에 들어오자마자 일반 RAG 답을 받아 오기 시작한다(로딩 표시).
  /// [이전] Flutter 프레임워크(위젯 생성 시). 화면은 _AppShellState._compare()가 띄운다.
  /// [이후] _start()
  @override
  void initState() {
    super.initState();
    _start();
  }

  /// [기능] 이전 답·오류를 지우고 runBaseline()을 기다려 답을 _answer에, 실패 시 문구를 _error에 넣는다.
  /// [UI/UX] 로딩 원이 돈 뒤 일반 RAG의 답이 카드로 뜨거나, 실패하면 오류 카드와 [다시 시도]가 보인다.
  /// [이전] _ComparePageState.initState(), 사용자가 오류 카드의 [다시 시도]를 누를 때(onPressed)
  /// [이후] widget.runBaseline()(→ StructuredSearch.runBaseline(), _AppShellState._compare()에서 넘김)
  Future<void> _start() async {
    setState(() {
      _answer = null;
      _error = null;
    });
    try {
      final a = await widget.runBaseline();
      if (mounted) setState(() => _answer = a);
    } on ClaudeException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on PipelineException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// [기능] 질문, 일반 RAG와 차별화 RAG를 검색·결과·근거로 비교한 표, 일반 RAG의 답(또는 로딩·오류),
  ///      참고한 원문 목록, 두 방식의 차이 설명을 그린다.
  /// [UI/UX] "일반 RAG와 비교" 화면. 차별화 RAG가 블록 수·원문 확인 인용 수에서 어떻게 다른지
  ///      한눈에 비교하게 한다.
  /// [이전] Flutter 프레임워크(위젯 생성 시, setState 후 다시 그릴 때)
  /// [이후] _row(), _start()([다시 시도]), SectionTitle
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = widget.structure;
    final a = _answer;
    final check = s.quoteCheck;
    final sources = a == null
        ? null
        : {for (final e in a.excerpts) '${e.docTitle} ${e.page}쪽'};
    return Scaffold(
      appBar: AppBar(title: const Text('일반 RAG와 비교')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('질문', style: TextStyle(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 4),
            Text(
              widget.question,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 16),
            Table(
              columnWidths: const {0: FixedColumnWidth(72)},
              border: TableBorder.symmetric(
                inside: BorderSide(color: scheme.outlineVariant),
              ),
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                _row(context, '', '일반 RAG', '차별화 RAG', header: true),
                _row(context, '검색', '질문 문장 그대로', '의도 분석 후 만든 검색어'),
                _row(
                  context,
                  '결과',
                  '문장 답변',
                  '${s.kind.label} · 블록 ${s.nodes.length}개',
                ),
                _row(
                  context,
                  '근거',
                  a == null ? '…' : '조각 ${a.excerpts.length}개, 인용 검증 없음',
                  check.total == 0
                      ? '인용 없음'
                      : '인용 ${check.total}개 중 ${check.verified}개 원문 확인',
                ),
              ],
            ),
            const SizedBox(height: 20),
            const SectionTitle('일반 RAG의 답'),
            if (_error != null)
              Card(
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
                        onPressed: _start,
                        icon: const Icon(Icons.refresh),
                        label: const Text('다시 시도'),
                      ),
                    ],
                  ),
                ),
              )
            else if (a == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(a.answer, style: const TextStyle(height: 1.6)),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '참고한 원문: ${sources!.join(', ')}',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
              ),
            ],
            const SizedBox(height: 20),
            Text(
              '일반 RAG는 질문과 글자가 겹치는 조각만 찾아 문장으로 답합니다. '
              '차별화 RAG는 먼저 질문 의도와 보여 줄 구조를 정하고, 그 구조에 필요한 검색어로 '
              '자료를 찾은 뒤 블록마다 원문 근거를 확인합니다.',
              style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  /// [기능] 항목 이름·일반 RAG 값·차별화 RAG 값으로 표 한 줄을 만든다. header면 굵게, 차별화 칸은 파란색.
  /// [UI/UX] 비교 표의 한 줄(머리줄, 검색, 결과, 근거)을 같은 모양으로 맞춰 보여 준다.
  /// [이전] _ComparePageState.build()
  /// [이후] 없음(위젯만 돌려준다)
  TableRow _row(
    BuildContext context,
    String label,
    String baseline,
    String ours, {
    bool header = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    Widget cell(String t, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      child: Text(
        t,
        style: TextStyle(
          fontSize: 13,
          color: color,
          fontWeight: header ? FontWeight.bold : null,
        ),
      ),
    );
    return TableRow(
      children: [
        cell(label, color: scheme.onSurfaceVariant),
        cell(baseline),
        cell(ours, color: header ? scheme.primary : null),
      ],
    );
  }
}
