import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../ai/structure.dart';
import 'structure_view.dart';

/// 개념 지도. 상위 개념은 위, 중앙 개념과 동위 개념은 가운데 줄,
/// 하위 개념은 아래, 하위의 세부 개념은 그 아래 줄에 둔다.
class ConceptMapView extends StatelessWidget {
  const ConceptMapView({super.key, required this.ctx});

  final NodeContext ctx;

  static const nodeW = 112.0;
  static const nodeH = 48.0;
  static const gapX = 12.0;
  static const gapY = 52.0;
  static const pad = 8.0;

  @override
  Widget build(BuildContext context) {
    final layout = ConceptLayout.of(ctx.structure);
    final cols = layout.rows.fold<int>(1, (m, r) => math.max(m, r.length));
    final width = pad * 2 + cols * nodeW + (cols - 1) * gapX;
    final height =
        pad * 2 + layout.rows.length * nodeH + (layout.rows.length - 1) * gapY;

    final pos = <String, Offset>{};
    for (var r = 0; r < layout.rows.length; r++) {
      final row = layout.rows[r];
      final rowW = row.length * nodeW + (row.length - 1) * gapX;
      final x0 = (width - rowW) / 2;
      for (var i = 0; i < row.length; i++) {
        pos[row[i].id] = Offset(
          x0 + i * (nodeW + gapX),
          pad + r * (nodeH + gapY),
        );
      }
    }

    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final w = math.max(width, box.maxWidth);
        final dx = (w - width) / 2;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Container(
            width: w,
            height: height,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _EdgePainter(
                      edges: [
                        for (final e in layout.edges)
                          if (pos[e.$1] != null && pos[e.$2] != null)
                            (
                              pos[e.$1]! + Offset(dx, 0),
                              pos[e.$2]! + Offset(dx, 0),
                              e.$3,
                            ),
                      ],
                      color: scheme.outline,
                    ),
                  ),
                ),
                for (final n in layout.rows.expand((r) => r))
                  Positioned(
                    left: pos[n.id]!.dx + dx,
                    top: pos[n.id]!.dy,
                    width: nodeW,
                    height: nodeH,
                    child: NodeChip(
                      node: n,
                      ctx: ctx,
                      emphasis: n.role == NodeRole.center,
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

/// 노드를 줄로 나누고 연결선을 정한다. 순수 계산이라 테스트할 수 있다.
class ConceptLayout {
  ConceptLayout(this.rows, this.edges);

  final List<List<StructureNode>> rows;

  /// (위 노드 id, 아래 노드 id, 점선 여부). 동위 노드는 같은 줄이라 위·아래 대신 좌·우.
  final List<(String, String, bool)> edges;

  factory ConceptLayout.of(KnowledgeStructure s) {
    final nodes = s.ordered;
    final center =
        nodes.where((n) => n.role == NodeRole.center).firstOrNull ??
        nodes.first;
    final parents = nodes.where((n) => n.role == NodeRole.parent).toList();
    final siblings = nodes.where((n) => n.role == NodeRole.sibling).toList();
    final placed = {
      center.id,
      ...parents.map((n) => n.id),
      ...siblings.map((n) => n.id),
    };

    // 중앙 바로 아래: parent_id가 중앙이거나, 부모가 없는 나머지.
    final level1 = [
      for (final n in nodes)
        if (!placed.contains(n.id) &&
            (n.parentId == center.id || n.parentId == null))
          n,
    ];
    placed.addAll(level1.map((n) => n.id));
    // 그 아래: 나머지 전부를 부모 순서대로.
    final level2 = <StructureNode>[];
    for (final p in level1) {
      level2.addAll(
        nodes.where((n) => !placed.contains(n.id) && n.parentId == p.id),
      );
    }
    placed.addAll(level2.map((n) => n.id));
    level2.addAll(nodes.where((n) => !placed.contains(n.id)));

    final half = (siblings.length / 2).ceil();
    final middle = [...siblings.take(half), center, ...siblings.skip(half)];

    final edges = <(String, String, bool)>[
      for (final p in parents) (p.id, center.id, false),
      for (final sb in siblings) (center.id, sb.id, true),
      for (final c in level1) (center.id, c.id, false),
      for (final g in level2)
        if (g.parentId != null) (g.parentId!, g.id, false),
    ];

    return ConceptLayout([
      if (parents.isNotEmpty) parents,
      middle,
      if (level1.isNotEmpty) level1,
      if (level2.isNotEmpty) level2,
    ], edges);
  }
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
  bool shouldRepaint(_EdgePainter old) =>
      old.edges != edges || old.color != color;
}
