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

class _ConceptMapViewState extends State<ConceptMapView> {
  late final Set<String> _collapsed =
      widget.initialCollapsed?.toSet() ??
      ConceptLayout.autoCollapse(widget.ctx.structure);
  final _tc = TransformationController();
  Size? _fittedFor;
  Size _viewport = Size.zero;

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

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

  void _toggle(String id) => setState(() {
    if (!_collapsed.remove(id)) _collapsed.add(id);
  });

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

  final int? hidden;
  final bool alert;
  final VoidCallback onTap;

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

  final String centerId;
  final Map<String, StructureNode> byId;

  /// 보이는 노드의 왼쪽 위 좌표(논리 픽셀).
  final Map<String, Offset> positions;
  final Map<String, int> rowOf;
  final Size size;

  /// 보이는 (위 노드 id, 아래 노드 id, 점선 여부). 동위 노드는 같은 줄이라 좌·우.
  final List<(String, String, bool)> edges;

  /// 모든 노드의 깊이. 상위 -1, 중앙·동위 0, 하위 1부터.
  final Map<String, int> depthOf;
  final Map<String, List<String>> _children;

  /// 접힌 블록 → 그 아래 숨은 노드 수.
  final Map<String, int> hiddenCount;

  bool hasChildren(String id) => _children[id]?.isNotEmpty ?? false;

  /// [id] 아래의 모든 하위 노드.
  Iterable<String> hiddenIds(String id) sync* {
    if (!hiddenCount.containsKey(id)) return;
    yield* _descendants(id);
  }

  Iterable<String> _descendants(String id) sync* {
    for (final c in _children[id] ?? const <String>[]) {
      yield c;
      yield* _descendants(c);
    }
  }

  /// 줄별로 묶은 보이는 노드(왼쪽부터).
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
  static Set<String> autoCollapse(KnowledgeStructure s, {int threshold = 12}) {
    if (s.nodes.length <= threshold) return {};
    final full = ConceptLayout.of(s);
    return {
      for (final e in full.depthOf.entries)
        if (e.value >= 1 && full.hasChildren(e.key)) e.key,
    };
  }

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

  static bool _hasKids(Map<String, List<String>> children, String id) =>
      children[id]?.isNotEmpty ?? false;

  static int _count(Map<String, List<String>> children, String id) => [
    for (final c in children[id] ?? const <String>[]) 1 + _count(children, c),
  ].fold(0, (a, b) => a + b);
}

/// 캔버스 바탕의 16dp 점 격자.
class _DotGrid extends CustomPainter {
  _DotGrid(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (var y = 8.0; y < size.height; y += 16) {
      for (var x = 8.0; x < size.width; x += 16) {
        canvas.drawCircle(Offset(x, y), 1, p);
      }
    }
  }

  @override
  bool shouldRepaint(_DotGrid old) => old.color != color;
}

class _EdgePainter extends CustomPainter {
  _EdgePainter({required this.edges, required this.color});

  final List<(Offset, Offset, bool)> edges;
  final Color color;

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

  void _dash(Canvas canvas, Offset a, Offset b, Paint paint) {
    final d = b - a;
    final len = d.distance;
    if (len == 0) return;
    final dir = d / len;
    for (var t = 0.0; t < len; t += 8) {
      canvas.drawLine(a + dir * t, a + dir * math.min(t + 4, len), paint);
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) => true;
}
