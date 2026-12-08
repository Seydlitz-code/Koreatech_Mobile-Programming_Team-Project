// [파일] lib/ui/highlighted_text.dart
// [역할] 문자열의 지정한 구간을 굵게·배경색으로 강조해 보여 주는 작은 위젯. 검색 탭의 결과
//        미리보기에서 찾은 단어를 강조할 때 쓴다.
import 'package:material_ui/material_ui.dart';

/// [ranges] 구간을 강조해서 보여 주는 텍스트.
class HighlightedText extends StatelessWidget {
  const HighlightedText({
    super.key,
    required this.text,
    required this.ranges,
    this.maxLines,
  });

  final String text;

  /// 강조할 [start, end) 구간. 겹치지 않고 시작 순이어야 한다.
  final List<(int start, int end)> ranges;
  final int? maxLines;

  /// [기능] text를 ranges 경계로 잘라 강조 구간엔 강조 스타일을 준 TextSpan 목록으로 만들어 그린다.
  /// [UI/UX] 검색 결과 미리보기에서 찾은 단어가 굵고 배경색이 칠해져 눈에 띈다.
  /// [이전] Flutter 프레임워크(SearchResultCard.build()에서 위젯 생성 시)
  /// [이후] 없음(Text.rich로 그리기만 한다)
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final highlight = TextStyle(
      fontWeight: FontWeight.w700,
      color: scheme.onSurface,
      backgroundColor: scheme.tertiary.withValues(alpha: 0.26),
    );

    final spans = <TextSpan>[];
    var at = 0;
    for (final (start, end) in ranges) {
      if (start > at) spans.add(TextSpan(text: text.substring(at, start)));
      spans.add(TextSpan(text: text.substring(start, end), style: highlight));
      at = end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));

    return Text.rich(
      TextSpan(children: spans),
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}
