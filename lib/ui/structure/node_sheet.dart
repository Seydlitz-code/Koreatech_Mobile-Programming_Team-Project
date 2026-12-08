// [파일] lib/ui/structure/node_sheet.dart
// [역할] 결과 구조의 블록(노드)을 눌렀을 때 아래에서 올라오는 상세 시트. 쉬운 설명, 원문 근거 인용,
//        원문 보기·이 개념으로 지도 버튼, "알아요/모르겠어요" 자기 점검 버튼을 보여 준다.
import 'package:material_ui/material_ui.dart';

import '../../ai/structure.dart';
import '../../library.dart';
import '../../store.dart';
import '../common.dart';
import '../theme.dart';

/// 노드 상세: 쉬운 설명, 원문 근거, 자기 점검.
class NodeSheet extends StatefulWidget {
  const NodeSheet({
    super.key,
    required this.node,
    required this.structure,
    required this.sourceDoc,
    required this.store,
    required this.onOpenSource,
    required this.onAsk,
  });

  final StructureNode node;
  final KnowledgeStructure structure;
  final PdfDoc? sourceDoc;
  final AppStore store;
  final VoidCallback? onOpenSource;
  final void Function(String question) onAsk;

  @override
  State<NodeSheet> createState() => _NodeSheetState();
}

/// [클래스] NodeSheet의 상태: 이 개념의 현재 이해도 표시(_u)를 가진다.
class _NodeSheetState extends State<NodeSheet> {
  /// [기능] 이 개념에 저장된 이해도(알아요/모르겠어요/없음). AppStore.understanding()으로 처음 읽는다.
  late Understanding? _u = widget.store.understanding(widget.node.label);

  /// [기능] 이해도 버튼을 누르면 그 값으로 표시하고(같은 버튼이면 해제) 근거 문서·쪽과 함께 저장한다.
  /// [UI/UX] 누른 버튼이 진한 색으로 채워지고, 시트를 닫으면 블록 색도 바뀐다.
  /// [이전] 사용자가 "알아요"/"모르겠어요" 버튼을 누를 때(_CheckButton.onTap)
  /// [이후] AppStore.setUnderstanding()
  void _mark(Understanding u) {
    final next = _u == u ? null : u; // 같은 버튼을 다시 누르면 표시 해제
    widget.store.setUnderstanding(
      widget.node.label,
      next,
      docId: widget.node.sourceDocId,
      page: widget.node.sourcePage,
    );
    setState(() => _u = next);
  }

  /// [기능] 노드 역할(중심·상위·하위·원인·해결·단계·과목 등)과 부모 노드로 관계 문구를 만든다.
  /// [UI/UX] 시트 맨 위 제목 위에 작은 파란 글씨로 "○○의 하위 개념", "2단계" 같은 설명을 보여 준다.
  /// [이전] _NodeSheetState.build()
  /// [이후] KnowledgeStructure.byId()
  String? get _relation {
    final n = widget.node;
    final parent = n.parentId == null
        ? null
        : widget.structure.byId(n.parentId!);
    return switch (n.role) {
      NodeRole.center => '중심 개념',
      NodeRole.parent => '상위 개념',
      NodeRole.sibling => '같은 수준의 개념',
      NodeRole.child when parent != null => '${parent.label}의 하위 개념',
      NodeRole.problem => '문제',
      NodeRole.cause => '원인',
      NodeRole.solution when parent != null => '${parent.label}의 해결 방법',
      NodeRole.step => '${n.order + 1}단계',
      NodeRole.course || NodeRole.retake => [
        n.group,
        n.status.label,
      ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
      _ => null,
    };
  }

  /// [기능] 관계 문구, 노드 이름, 쉬운 설명, 원문 인용(또는 근거 출처·근거 없음 안내), 버튼 줄,
  ///        (계획 구조가 아니면) 자기 점검 버튼을 세로로 그린다.
  /// [UI/UX] "원문 보기"는 시트를 닫고 PDF 뷰어로, "이 개념으로 지도"는 시트를 닫고 그 개념으로 새 질문을 한다.
  /// [이전] StructureView._showNode()의 showModalBottomSheet builder, setState 후 다시 그릴 때
  /// [이후] widget.onOpenSource(→ StructureView.onOpenSource → AppShell._open()),
  ///        widget.onAsk(→ AppShell._ask()), _mark()
  @override
  Widget build(BuildContext context) {
    final n = widget.node;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final study = StudyColors.from(context);
    final rel = _relation;
    final canCheck = widget.structure.kind != StructureKind.plan;
    final source = widget.sourceDoc != null && n.sourcePage != null
        ? '근거: ${widget.sourceDoc!.title} ${n.sourcePage}쪽'
        : null;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.xl,
          0,
          AppSpace.xl,
          AppSpace.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rel != null && rel.isNotEmpty)
              Text(
                rel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            const SizedBox(height: 2),
            Text(n.label, style: theme.textTheme.titleLarge),
            if (n.detail.isNotEmpty) ...[
              const SizedBox(height: AppSpace.lg),
              Text(
                '쉽게 말하면',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpace.xs),
              Text(n.detail, style: theme.textTheme.bodyLarge),
            ],
            const SizedBox(height: AppSpace.lg),
            if (n.quote != null)
              QuoteBlock(
                quote: n.quote!,
                verified: n.quoteVerified,
                source: source,
                verifiedText: '원문에서 이 구절을 확인했습니다',
                unverifiedText: '근거 미확인: 원문에서 이 구절을 찾지 못했습니다',
              )
            else if (source != null)
              Text(
                source,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              )
            else
              Text(
                '이 블록은 자료에서 직접 찾은 근거가 없습니다.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: AppSpace.lg),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: widget.onOpenSource == null
                        ? null
                        : () {
                            Navigator.pop(context);
                            widget.onOpenSource!();
                          },
                    icon: const Icon(Icons.menu_book_outlined),
                    label: const Text('원문 보기'),
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onAsk('${n.label}이(가) 이해가 안 돼');
                    },
                    icon: const Icon(Icons.hub_outlined),
                    label: const Text('이 개념으로 지도'),
                  ),
                ),
              ],
            ),
            if (canCheck) ...[
              const SizedBox(height: AppSpace.xl),
              Text('이 개념, 이해했나요?', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpace.sm),
              Row(
                children: [
                  Expanded(
                    child: _CheckButton(
                      label: '알아요',
                      icon: Icons.check_circle_outline,
                      color: study.known,
                      container: study.knownContainer,
                      onContainer: study.onKnownContainer,
                      selected: _u == Understanding.known,
                      onTap: () => _mark(Understanding.known),
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: _CheckButton(
                      label: '모르겠어요',
                      icon: Icons.help_outline,
                      color: study.unknown,
                      container: study.unknownContainer,
                      onContainer: study.onUnknownContainer,
                      selected: _u == Understanding.unknown,
                      onTap: () => _mark(Understanding.unknown),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 이해도 버튼(52dp). 고르면 진한 색으로 채운다.
class _CheckButton extends StatelessWidget {
  const _CheckButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.container,
    required this.onContainer,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Color container;
  final Color onContainer;
  final bool selected;
  final VoidCallback onTap;

  /// [기능] 아이콘과 글자로 된 52dp 높이 버튼을 그린다. 고르면 진한 색 바탕에 체크 아이콘을 쓴다.
  /// [UI/UX] "알아요"(초록)/"모르겠어요"(빨강) 버튼. 누르면 onTap을 부른다.
  /// [이전] _NodeSheetState.build()
  /// [이후] onTap(→ _NodeSheetState._mark())
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = selected ? theme.colorScheme.surface : onContainer;
    return Material(
      color: selected ? color : container,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          height: 52,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(selected ? Icons.check : icon, size: 20, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
