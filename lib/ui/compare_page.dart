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

class _ComparePageState extends State<ComparePage> {
  BaselineAnswer? _answer;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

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
                elevation: 0,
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
