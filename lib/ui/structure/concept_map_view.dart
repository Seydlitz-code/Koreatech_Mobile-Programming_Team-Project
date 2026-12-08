// [파일] lib/ui/structure/concept_map_view.dart
// [역할] AI가 만든 결과 구조 중 '개념 지도(conceptMap)'를 손가락으로 옮기고 확대할 수 있는 캔버스로 그린다.
//        노드 배치·연결선 계산(ConceptLayout), 접기/펼치기 꼬리표, 점 격자·곡선 연결선 페인터가 함께 있다.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../ai/structure.dart';
import '../../store.dart';
import '../theme.dart';
import 'structure_view.dart';

/// 개념 지도. 상위 개념은 위, 중앙 개념과 동위 개념은 가운데 줄,
/// 하위 개념은 깊이만큼 아래로 내려가며 부모가 자식들 가운데 위에 온다.
/// 하위 개념이 있는 블록은 접고 펼 수 있고, 지도는 손가락으로 옮기고 확대한다.
class ConceptMapView extends StatefulWidget {
  const ConceptMapView({
    super.key,
    required this.ctx,
    this.fullscreen = false,
    this.initialCollapsed,
  });

  /// [기능] 구조·저장소·블록 탭 콜백을 묶은 공통 문맥.
  final NodeContext ctx;

  /// 전체 화면으로 연 지도면 전체 화면 버튼을 숨긴다.
  final bool fullscreen;

  /// 처음 접어 둘 블록. 없으면 노드가 많을 때 [ConceptLayout.autoCollapse]를 쓴다.
  final Set<String>? initialCollapsed;

  static const nodeW = 112.0;
  static const nodeH = 56.0; // 13sp 두 줄 + 위아래 여백
  static const gapX = 12.0;
  static const gapY = 52.0;
  static const pad = 16.0;
  static const minScale = 0.4;
  static const maxScale = 2.5;

  @override
  State<ConceptMapView> createState() => _ConceptMapViewState();
}

/// [클래스] 개념 지도의 상태: 접힌 블록 집합, 이동·확대 행렬, 화면 크기를 들고 지도를 그린다.
class _ConceptMapViewState extends State<ConceptMapView> {
  /// [기능] 지금 접혀 있는 블록 id 집합. 처음엔 initialCollapsed 또는 ConceptLayout.autoCollapse() 결과.
  late final Set<String> _collapsed =
      widget.initialCollapsed?.toSet() ??
      ConceptLayout.autoCollapse(widget.ctx.structure);

  /// [기능] InteractiveViewer의 이동·확대 행렬을 다루는 컨트롤러.
  final _tc = TransformationController();

  /// [기능] 마지막으로 화면 맞춤(_fit)을 한 화면 크기. 크기가 바뀔 때만 다시 맞춘다.
  Size? _fittedFor;

  /// [기능] 지도가 차지하는 화면 영역 크기(LayoutBuilder에서 갱신).
  Size _viewport = Size.zero;

  /// [기능] 이동·확대 컨트롤러(_tc)를 해제하고 상태를 정리한다.
  /// [UI/UX] 지도 화면을 떠날 때 자원이 새지 않게 한다.
  /// [이전] Flutter 프레임워크(위젯이 트리에서 빠질 때)
  /// [이후] TransformationController.dispose()
  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  /// [기능] 지도 전체 크기(content)와 화면 크기(_viewport)를 비교해 한 화면에 들어오는 배율(최대 1,
  ///        최소 minScale)을 정하고, 가운데 오도록 옮긴 행렬을 _tc에 넣는다.
  /// [UI/UX] 처음 열거나 화면 크기가 바뀔 때, 또는 '맞춤' 버튼을 누를 때 지도 전체가 화면 가운데에 보인다.
  /// [이전] _ConceptMapViewState.build()(LayoutBuilder의 프레임 후 콜백), '맞춤' 버튼 onPressed
  /// [이후] 없음(_tc.value만 바꾼다)
  void _fit(Size content) {
    if (_viewport.isEmpty) return;
    final s = math
        .min(
          1.0,
          math.min(
            _viewport.width / content.width,
            _viewport.height / content.height,
          ),
        )
        .clamp(ConceptMapView.minScale, 1.0);
    final dx = math.max(0.0, (_viewport.width - content.width * s) / 2);
    final dy = math.max(0.0, (_viewport.height - content.height * s) / 2);
    _tc.value = Matrix4.diagonal3Values(s, s, 1)..setTranslationRaw(dx, dy, 0);
  }

  /// [기능] 현재 배율에 factor를 곱해(minScale~maxScale로 제한) 화면 가운데를 기준으로 확대·축소한
  ///        행렬을 _tc에 넣는다.
  /// [UI/UX] 오른쪽 아래 '확대(+)'/'축소(−)' 버튼을 누르면 지도가 화면 중심을 기준으로 1.25배씩 커지거나 작아진다.
  /// [이전] 사용자가 '확대'/'축소' 버튼을 누를 때(onPressed)
  /// [이후] 없음(_tc.value만 바꾼다)
  void _zoom(double factor) {
    final s = _tc.value.getMaxScaleOnAxis();
    final next = (s * factor).clamp(
      ConceptMapView.minScale,
      ConceptMapView.maxScale,
    );
    final k = next / s;
    final c = _viewport.center(Offset.zero);
    _tc.value =
        (Matrix4.diagonal3Values(k, k, 1)
              ..setTranslationRaw(c.dx * (1 - k), c.dy * (1 - k), 0))
            .multiplied(_tc.value);
  }

  /// [기능] 블록 id가 접혀 있으면 펼치고(집합에서 빼고), 펼쳐져 있으면 접는다(집합에 넣는다). 그 뒤 다시 그린다.
  /// [UI/UX] 블록 아래 '+N'/'−' 꼬리표를 누르면 하위 개념이 나타나거나 숨는다.
  /// [이전] _ToggleBadge 탭 → onTap 콜백(_ConceptMapViewState.build()에서 넘김)
  /// [이후] 없음(setState로 build() 재실행 → ConceptLayout.of() 재계산)
  void _toggle(String id) => setState(() {
    if (!_collapsed.remove(id)) _collapsed.add(id);
  });

  /// [기능] 같은 문맥과 현재 접힘 상태로 ConceptMapView(fullscreen: true)를 새 화면에 띄우고,
  ///        돌아오면 다시 그린다.
  /// [UI/UX] '전체 화면' 버튼을 누르면 앱바에 구조 제목이 있는 전체 화면 지도가 열리고, 거기서 바꾼
  ///        이해도 색이 돌아왔을 때 원래 지도에도 반영된다.
  /// [이전] 사용자가 '전체 화면' 버튼을 누를 때(onPressed)
  /// [이후] Navigator.push(→ 전체 화면 Scaffold 안의 ConceptMapView)
  Future<void> _openFullscreen() async {
    final s = widget.ctx.structure;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(s.title)),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: ConceptMapView(
                ctx: widget.ctx,
                fullscreen: true,
                initialCollapsed: _collapsed,
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted) setState(() {}); // 전체 화면에서 바꾼 이해도 색 반영
  }

  /// [기능] 블록 탭 뒤 다시 그리도록 감싼 NodeContext를 만들고, ConceptLayout.of()로 노드 위치·연결선을
  ///        계산해 점 격자 바탕, 연결선, 블록(NodeChip), 접기 꼬리표, 맞춤/확대/축소/전체 화면 버튼을
  ///        InteractiveViewer 위에 쌓는다. 화면 크기가 바뀌면 다음 프레임에 _fit()으로 맞춘다.
  /// [UI/UX] 끌어서 옮기고 두 손가락으로 확대하는 개념 지도. 중앙 개념은 강조되고, 블록을 누르면 근거 시트가
  ///        열리며, 숨은 하위 개념 중 '모르겠어요'가 있으면 꼬리표가 빨갛게 표시된다.
  /// [이전] Flutter 프레임워크(위젯 생성 시, setState 후 다시 그릴 때) ← _StructureViewState.build()(개념 지도일 때),
  ///        _ConceptMapViewState._openFullscreen()(전체 화면)
  /// [이후] ConceptLayout.of(), _fit(), _DotGrid, _EdgePainter, NodeChip, _ToggleBadge, _toggle(), _zoom(),
  ///        _openFullscreen(), ctx.onTap(→ _StructureViewState._showNode), NodeContext.understanding()
  @override
  Widget build(BuildContext context) {
    final ctx = NodeContext(
      structure: widget.ctx.structure,
      store: widget.ctx.store,
      onTap: (n) async {
        await widget.ctx.onTap(n);
        if (mounted) setState(() {});
      },
    );
    final layout = ConceptLayout.of(ctx.structure, collapsed: _collapsed);
    final scheme = Theme.of(context).colorScheme;
    const w = ConceptMapView.nodeW, h = ConceptMapView.nodeH;

    return LayoutBuilder(
      builder: (context, box) {
        _viewport = box.biggest;
        if (_fittedFor != _viewport) {
          _fittedFor = _viewport;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _fit(layout.size);
          });
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: ColoredBox(
            color: scheme.surfaceContainerLow,
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _DotGrid(
                      scheme.outlineVariant.withValues(alpha: 0.7),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: InteractiveViewer(
                    transformationController: _tc,
                    constrained: false,
                    minScale: ConceptMapView.minScale,
                    maxScale: ConceptMapView.maxScale,
                    boundaryMargin: const EdgeInsets.all(240),
                    child: SizedBox.fromSize(
                      size: layout.size,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _EdgePainter(
                                edges: [
                                  for (final (a, b, dashed) in layout.edges)
                                    (
                                      layout.positions[a]!,
                                      layout.positions[b]!,
                                      dashed,
                                    ),
                                ],
                                color: scheme.outline,
                              ),
                            ),
                          ),
                          for (final MapEntry(key: id, value: p)
                              in layout.positions.entries)
                            Positioned(
                              left: p.dx,
                              top: p.dy,
                              width: w,
                              height: h,
                              child: NodeChip(
                                node: layout.byId[id]!,
                                ctx: ctx,
                                emphasis: id == layout.centerId,
                              ),
                            ),
                          for (final MapEntry(key: id, value: p)
                              in layout.positions.entries)
                            if (layout.hasChildren(id) && id != layout.centerId)
                              Positioned(
                                left: p.dx + w / 2 - 20,
                                top: p.dy + h - 14,
                                width: 40,
                                height: 40,
                                child: _ToggleBadge(
                                  key: ValueKey('toggle-$id'),
                                  hidden: layout.hiddenCount[id],
                                  alert: layout
                                      .hiddenIds(id)
                                      .any(
                                        (x) =>
                                            ctx.understanding(
                                              layout.byId[x]!,
                                            ) ==
                                            Understanding.unknown,
                                      ),
                                  onTap: () => _toggle(id),
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: Material(
                    elevation: 3,
                    color: scheme.surfaceContainerLowest,
                    shadowColor: scheme.shadow.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '맞춤',
                          icon: const Icon(Icons.fit_screen_outlined),
                          onPressed: () => _fit(layout.size),
                        ),
                        IconButton(
                          tooltip: '축소',
                          icon: const Icon(Icons.remove),
                          onPressed: () => _zoom(1 / 1.25),
                        ),
                        IconButton(
                          tooltip: '확대',
                          icon: const Icon(Icons.add),
                          onPressed: () => _zoom(1.25),
                        ),
                        if (!widget.fullscreen)
                          IconButton(
                            tooltip: '전체 화면',
                            icon: const Icon(Icons.fullscreen),
                            onPressed: _openFullscreen,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 블록 아래의 접기/펼치기 꼬리표. 접혀 있으면 숨은 개수(+N), 펼쳐져 있으면 −.
/// 숨은 개념 중 "모르겠어요"가 있으면 빨갛게 표시한다.
class _ToggleBadge extends StatelessWidget {
  const _ToggleBadge({
    super.key,
    required this.hidden,
    required this.alert,
    required this.onTap,
  });

  /// [기능] 접혀 있을 때 숨은 하위 노드 수. 펼쳐져 있으면 null.
  final int? hidden;

  /// [기능] 숨은 하위 개념 중 '모르겠어요'가 있는지(있으면 빨간색).
  final bool alert;

  /// [기능] 꼬리표를 눌렀을 때 부를 콜백(접기/펼치기).
  final VoidCallback onTap;

  /// [기능] hidden·alert 값에 따라 색과 내용('+N' 글자 또는 '−' 아이콘)을 정해 둥근 꼬리표를 만든다.
  /// [UI/UX] 블록 아래 작은 알약 모양 버튼. 누르면 하위 개념을 펼치거나 접고, 화면 읽기 프로그램에는
  ///        '하위 개념 N개 펼치기/접기'로 읽힌다.
  /// [이전] Flutter 프레임워크(위젯 생성 시) ← _ConceptMapViewState.build()
  /// [이후] StudyColors.from(), 탭 시 onTap(→ _ConceptMapViewState._toggle)
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final collapsed = hidden != null;
    final study = StudyColors.from(context);
    final bg = alert ? study.unknown : scheme.primary;
    final fg = alert ? scheme.surface : scheme.onPrimary;
    return Semantics(
      button: true,
      label: collapsed ? '하위 개념 $hidden개 펼치기' : '하위 개념 접기',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Container(
            constraints: const BoxConstraints(minWidth: 24),
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: scheme.surface, width: 1.5),
            ),
            child: collapsed
                ? Text(
                    '+$hidden',
                    style: Theme.of(
                      context,
                    ).textTheme.labelMedium?.copyWith(color: fg),
                  )
                : Icon(Icons.remove, size: 14, color: fg),
          ),
        ),
      ),
    );
  }
}

/// 노드 위치와 연결선을 정한다. 순수 계산이라 테스트할 수 있다.
///
/// - 상위 개념(parent)은 맨 윗줄, 중앙 위 가운데.
/// - 동위 개념(sibling)은 중앙 양옆, 점선으로 잇는다.
/// - 나머지는 parent_id를 따라 중앙에서 내려가는 트리. 깊이 제한이 없고,
///   부모가 없거나 모르는 부모·순환에 걸린 노드는 중앙에 붙인다.
/// - 각 부모는 자식들 가운데 위에 오고, 형제 서브트리는 겹치지 않는다.
class ConceptLayout {
  ConceptLayout._({
    required this.centerId,
    required this.byId,
    required this.positions,
    required this.rowOf,
    required this.size,
    required this.edges,
    required this.depthOf,
    required Map<String, List<String>> children,
    required this.hiddenCount,
  }) : _children = children;

  /// [기능] 중앙 개념 노드 id(노드가 없으면 빈 문자열).
  final String centerId;

  /// [기능] id → 노드 조회표.
  final Map<String, StructureNode> byId;

  /// 보이는 노드의 왼쪽 위 좌표(논리 픽셀).
  final Map<String, Offset> positions;

  /// [기능] 노드 id → 몇 번째 줄(0부터)에 놓이는지.
  final Map<String, int> rowOf;

  /// [기능] 지도 전체 캔버스 크기(여백 포함).
  final Size size;

  /// 보이는 (위 노드 id, 아래 노드 id, 점선 여부). 동위 노드는 같은 줄이라 좌·우.
  final List<(String, String, bool)> edges;

  /// 모든 노드의 깊이. 상위 -1, 중앙·동위 0, 하위 1부터.
  final Map<String, int> depthOf;

  /// [기능] 트리 부모 id → 자식 id 목록(접힘과 무관한 전체 트리).
  final Map<String, List<String>> _children;

  /// 접힌 블록 → 그 아래 숨은 노드 수.
  final Map<String, int> hiddenCount;

  /// [기능] 노드 id에 트리 자식이 하나라도 있는지 돌려준다.
  /// [UI/UX] 자식이 있는 블록에만 접기/펼치기 꼬리표가 붙게 한다.
  /// [이전] _ConceptMapViewState.build(), ConceptLayout.autoCollapse()
  /// [이후] 없음(값만 돌려준다)
  bool hasChildren(String id) => _children[id]?.isNotEmpty ?? false;

  /// [id] 아래의 모든 하위 노드.
  /// [기능] id가 접힌 블록(hiddenCount에 있음)이면 그 아래 모든 하위 노드 id를 차례로 내놓고, 아니면 아무것도 없다.
  /// [UI/UX] 숨은 하위 개념 중 '모르겠어요'가 있는지 검사해 꼬리표를 빨갛게 할 때 쓰인다.
  /// [이전] _ConceptMapViewState.build()(_ToggleBadge의 alert 계산)
  /// [이후] _descendants()
  Iterable<String> hiddenIds(String id) sync* {
    if (!hiddenCount.containsKey(id)) return;
    yield* _descendants(id);
  }

  /// [기능] _children을 따라 id의 자손 노드 id를 깊이 우선으로 모두 내놓는다(재귀).
  /// [UI/UX] 없음(접힌 블록의 숨은 개념 목록을 만드는 내부 계산).
  /// [이전] ConceptLayout.hiddenIds(), _descendants()(자기 자신 재귀)
  /// [이후] _descendants()
  Iterable<String> _descendants(String id) sync* {
    for (final c in _children[id] ?? const <String>[]) {
      yield c;
      yield* _descendants(c);
    }
  }

  /// 줄별로 묶은 보이는 노드(왼쪽부터).
  /// [기능] 보이는 노드를 rowOf 기준 줄로 묶고, 줄 안에서는 x 좌표 순으로 정렬해 노드 목록의 목록을 돌려준다.
  /// [UI/UX] 화면에 직접 쓰이지 않는다. 배치가 맞는지 확인하는 테스트용 조회.
  /// [이전] 앱 코드(lib)에서는 부르지 않음. test/structure_views_test.dart에서 사용
  /// [이후] 없음(값만 돌려준다)
  List<List<StructureNode>> get rows {
    final byRow = <int, List<String>>{};
    for (final id in positions.keys) {
      byRow.putIfAbsent(rowOf[id]!, () => []).add(id);
    }
    final keys = byRow.keys.toList()..sort();
    return [
      for (final r in keys)
        [
          for (final id
              in byRow[r]!
                ..sort((a, b) => positions[a]!.dx.compareTo(positions[b]!.dx)))
            byId[id]!,
        ],
    ];
  }

  /// 노드가 [threshold]개보다 많으면 깊이 1 아래를 접어 둔다.
  /// [기능] 노드 수가 threshold(기본 12) 이하면 빈 집합, 넘으면 전체 배치를 계산해 깊이 1 이상이면서
  ///        자식이 있는 노드 id를 모아 처음 접어 둘 집합으로 돌려준다.
  /// [UI/UX] 개념이 많은 지도를 처음 열 때 한눈에 보이도록 깊은 가지를 '+N'으로 접어 둔다.
  /// [이전] _ConceptMapViewState._collapsed 초기화(initialCollapsed가 없을 때)
  /// [이후] ConceptLayout.of(), hasChildren()
  static Set<String> autoCollapse(KnowledgeStructure s, {int threshold = 12}) {
    if (s.nodes.length <= threshold) return {};
    final full = ConceptLayout.of(s);
    return {
      for (final e in full.depthOf.entries)
        if (e.value >= 1 && full.hasChildren(e.key)) e.key,
    };
  }

  /// [기능] 구조 s와 접힌 블록 집합을 받아, 중앙·상위·동위·나머지(트리) 노드를 나누고 부모-자식 목록과
  ///        깊이를 만든 뒤(모르는 부모·순환은 중앙에 붙임), 접힘을 반영해 칸 위치·줄 번호·픽셀 좌표,
  ///        연결선(동위는 점선), 캔버스 크기, 숨은 노드 수를 계산한 ConceptLayout을 돌려준다.
  /// [UI/UX] 상위 개념은 위, 중앙·동위는 가운데 줄, 하위 개념은 아래로 겹치지 않게 펼쳐진 지도 배치를 만든다.
  /// [이전] _ConceptMapViewState.build(), ConceptLayout.autoCollapse()
  /// [이후] KnowledgeStructure.ordered, _hasKids(), _count(), ConceptLayout._()
  factory ConceptLayout.of(
    KnowledgeStructure s, {
    Set<String> collapsed = const {},
  }) {
    const slot = ConceptMapView.nodeW + ConceptMapView.gapX;
    const rowH = ConceptMapView.nodeH + ConceptMapView.gapY;
    const pad = ConceptMapView.pad;
    final nodes = s.ordered;
    final byId = {for (final n in nodes) n.id: n};
    if (nodes.isEmpty) {
      return ConceptLayout._(
        centerId: '',
        byId: byId,
        positions: const {},
        rowOf: const {},
        size: Size.zero,
        edges: const [],
        depthOf: const {},
        children: const {},
        hiddenCount: const {},
      );
    }
    final center =
        nodes.where((n) => n.role == NodeRole.center).firstOrNull ??
        nodes.first;
    final parents = [
      for (final n in nodes)
        if (n.role == NodeRole.parent && n.id != center.id) n.id,
    ];
    final siblings = [
      for (final n in nodes)
        if (n.role == NodeRole.sibling && n.id != center.id) n.id,
    ];
    final fixed = {center.id, ...parents, ...siblings};
    final rest = [
      for (final n in nodes)
        if (!fixed.contains(n.id)) n,
    ];
    final restIds = {for (final n in rest) n.id};

    // 트리 자식 목록. 모르는 부모는 중앙으로.
    final children = <String, List<String>>{center.id: []};
    for (final n in rest) {
      final p = n.parentId;
      final parent = p != null && p != n.id && restIds.contains(p)
          ? p
          : center.id;
      children.putIfAbsent(parent, () => []).add(n.id);
    }
    String? parentOf(String id) {
      for (final e in children.entries) {
        if (e.value.contains(id)) return e.key;
      }
      return null;
    }

    // 깊이. 중앙에서 닿지 않는 노드(순환)는 끊어서 중앙에 붙인다.
    final depth = <String, int>{
      center.id: 0,
      for (final p in parents) p: -1,
      for (final sb in siblings) sb: 0,
    };
    void walk(String id, int d) {
      depth[id] = d;
      for (final c in children[id] ?? const <String>[]) {
        if (!depth.containsKey(c)) walk(c, d + 1);
      }
    }

    walk(center.id, 0);
    for (final n in rest) {
      if (depth.containsKey(n.id)) continue;
      children[parentOf(n.id)]?.remove(n.id);
      children[center.id]!.add(n.id);
      walk(n.id, 1);
    }

    // 보이는 트리의 가로 칸 수와 칸 위치(노드 가운데, 칸 단위).
    List<String> shown(String id) => collapsed.contains(id) && id != center.id
        ? const []
        : (children[id] ?? const []);
    final x = <String, double>{};
    final hidden = <String, int>{};
    double place(String id, double left) {
      final kids = shown(id);
      if (kids.isEmpty) {
        x[id] = left + 0.5;
        if (_hasKids(children, id) && id != center.id) {
          hidden[id] = _count(children, id);
        }
        return 1;
      }
      var used = 0.0;
      for (final k in kids) {
        used += place(k, left + used);
      }
      x[id] = (x[kids.first]! + x[kids.last]!) / 2;
      return used;
    }

    place(center.id, 0);
    final cx = x[center.id]!;
    final half = (siblings.length / 2).ceil();
    for (var i = 0; i < siblings.length; i++) {
      x[siblings[i]] = i < half ? cx - (half - i) : cx + (i - half + 1);
    }
    for (var i = 0; i < parents.length; i++) {
      x[parents[i]] = cx - (parents.length - 1) / 2 + i;
    }

    final top = parents.isEmpty ? 0 : 1;
    final rowOf = <String, int>{for (final id in x.keys) id: top + depth[id]!};
    final minX = x.values.reduce(math.min);
    final maxX = x.values.reduce(math.max);
    final rowCount = rowOf.values.reduce(math.max) + 1;
    final positions = <String, Offset>{
      for (final id in [
        ...parents,
        ...siblings,
        center.id,
        ...nodes
            .map((n) => n.id)
            .where((id) => restIds.contains(id) && x.containsKey(id)),
      ])
        id: Offset(pad + (x[id]! - minX) * slot, pad + rowOf[id]! * rowH),
    };

    final edges = <(String, String, bool)>[
      for (final p in parents) (p, center.id, false),
      for (final sb in siblings) (center.id, sb, true),
      for (final e in children.entries)
        if (positions.containsKey(e.key))
          for (final c in e.value)
            if (positions.containsKey(c)) (e.key, c, false),
    ];

    return ConceptLayout._(
      centerId: center.id,
      byId: byId,
      positions: positions,
      rowOf: rowOf,
      size: Size(
        pad * 2 + (maxX - minX) * slot + ConceptMapView.nodeW,
        pad * 2 + (rowCount - 1) * rowH + ConceptMapView.nodeH + 16,
      ),
      edges: edges,
      depthOf: depth,
      children: children,
      hiddenCount: hidden,
    );
  }

  /// [기능] 자식 목록 표에서 id에 자식이 있는지 돌려준다.
  /// [UI/UX] 접힌 블록에만 숨은 개수('+N')를 세게 한다.
  /// [이전] ConceptLayout.of()(내부 place 함수)
  /// [이후] 없음(값만 돌려준다)
  static bool _hasKids(Map<String, List<String>> children, String id) =>
      children[id]?.isNotEmpty ?? false;

  /// [기능] id 아래 모든 자손 노드 수를 재귀로 센다.
  /// [UI/UX] 접힌 블록 꼬리표에 보이는 '+N'의 N을 만든다.
  /// [이전] ConceptLayout.of()(내부 place 함수), _count()(자기 자신 재귀)
  /// [이후] _count()
  static int _count(Map<String, List<String>> children, String id) => [
    for (final c in children[id] ?? const <String>[]) 1 + _count(children, c),
  ].fold(0, (a, b) => a + b);
}

/// 캔버스 바탕의 16dp 점 격자.
class _DotGrid extends CustomPainter {
  _DotGrid(this.color);

  /// [기능] 점 색.
  final Color color;

  /// [기능] 캔버스 전체에 16dp 간격으로 반지름 1의 점을 찍는다.
  /// [UI/UX] 개념 지도 바탕에 옅은 모눈 점이 깔려 캔버스처럼 보인다.
  /// [이전] Flutter 프레임워크(CustomPaint가 그릴 때) ← _ConceptMapViewState.build()
  /// [이후] 없음(Canvas.drawCircle로 직접 그린다)
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (var y = 8.0; y < size.height; y += 16) {
      for (var x = 8.0; x < size.width; x += 16) {
        canvas.drawCircle(Offset(x, y), 1, p);
      }
    }
  }

  /// [기능] 색이 바뀌었을 때만 다시 그리도록 알린다.
  /// [UI/UX] 테마 색이 바뀌지 않으면 바탕을 다시 그리지 않아 지도 조작이 부드럽다.
  /// [이전] Flutter 프레임워크(새 _DotGrid로 다시 그릴지 판단할 때)
  /// [이후] 없음(값만 돌려준다)
  @override
  bool shouldRepaint(_DotGrid old) => old.color != color;
}

/// [클래스] 개념 지도 노드 사이 연결선(위아래는 곡선, 동위는 점선)을 그리는 페인터.
class _EdgePainter extends CustomPainter {
  _EdgePainter({required this.edges, required this.color});

  /// [기능] (위 노드 좌표, 아래 노드 좌표, 점선 여부) 목록.
  final List<(Offset, Offset, bool)> edges;

  /// [기능] 선 색.
  final Color color;

  /// [기능] 연결선마다 점선이면 두 노드의 가까운 옆면을 _dash()로 잇고, 아니면 위 노드 아래 가운데에서
  ///        아래 노드 위 가운데까지 S자 베지어 곡선을 그린다.
  /// [UI/UX] 상하 개념은 부드러운 곡선으로, 동위 개념은 옆으로 점선으로 이어져 관계가 한눈에 보인다.
  /// [이전] Flutter 프레임워크(CustomPaint가 그릴 때) ← _ConceptMapViewState.build()
  /// [이후] _dash(), Canvas.drawPath
  @override
  void paint(Canvas canvas, Size size) {
    const w = ConceptMapView.nodeW, h = ConceptMapView.nodeH;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    for (final (a, b, dashed) in edges) {
      if (dashed) {
        // 같은 줄의 동위 노드: 가까운 옆면끼리 점선.
        final left = a.dx < b.dx;
        final p1 = Offset(left ? a.dx + w : a.dx, a.dy + h / 2);
        final p2 = Offset(left ? b.dx : b.dx + w, b.dy + h / 2);
        _dash(canvas, p1, p2, paint);
        continue;
      }
      final top = a.dy <= b.dy ? a : b, bottom = a.dy <= b.dy ? b : a;
      final p1 = Offset(top.dx + w / 2, top.dy + h);
      final p2 = Offset(bottom.dx + w / 2, bottom.dy);
      final mid = (p1.dy + p2.dy) / 2;
      canvas.drawPath(
        Path()
          ..moveTo(p1.dx, p1.dy)
          ..cubicTo(p1.dx, mid, p2.dx, mid, p2.dx, p2.dy),
        paint,
      );
    }
  }

  /// [기능] 점 a에서 b까지 4px 선, 4px 빈칸을 번갈아 그려 점선을 만든다(길이 0이면 아무것도 안 함).
  /// [UI/UX] 동위 개념 사이가 점선으로 보인다.
  /// [이전] _EdgePainter.paint()(점선 연결선일 때)
  /// [이후] 없음(Canvas.drawLine으로 직접 그린다)
  void _dash(Canvas canvas, Offset a, Offset b, Paint paint) {
    final d = b - a;
    final len = d.distance;
    if (len == 0) return;
    final dir = d / len;
    for (var t = 0.0; t < len; t += 8) {
      canvas.drawLine(a + dir * t, a + dir * math.min(t + 4, len), paint);
    }
  }

  /// [기능] 항상 다시 그리도록 true를 돌려준다(연결선 목록이 매번 새로 만들어지므로).
  /// [UI/UX] 접기/펼치기 뒤 연결선이 바로 새 배치에 맞게 그려진다.
  /// [이전] Flutter 프레임워크(새 _EdgePainter로 다시 그릴지 판단할 때)
  /// [이후] 없음(값만 돌려준다)
  @override
  bool shouldRepaint(_EdgePainter old) => true;
}
