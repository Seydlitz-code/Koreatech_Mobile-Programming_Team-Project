// [파일] lib/ui/theme.dart
// [역할] 앱 전체의 라이트/다크 테마(색 역할, 글자 크기, 버튼·카드·입력칸 모양)와
//        이해도 색(알아요=초록, 모르겠어요=빨강)을 정의한다. main.dart의 MaterialApp이 쓴다.
import 'package:material_ui/material_ui.dart';

/// 앱 전체 테마. 색 역할·글자 크기·부품 모양을 한곳에서 정한다.
/// 화면 코드는 글자 크기나 색을 직접 적지 않고 여기 값을 쓴다.
/// [기능] 밝기 b를 받아 파란 계열 색 구성, 글자 스타일, 각 부품 테마를 채운 ThemeData를 돌려준다.
/// [UI/UX] 모든 화면의 색·글씨·버튼 모양을 통일하고, 기기 설정에 따라 다크 모드로 바뀌게 한다.
/// [이전] PdfSearchApp.build()(MaterialApp의 theme·darkTheme)
/// [이후] StudyColors.of()(테마 확장으로 등록)
ThemeData buildTheme(Brightness b) {
  final light = b == Brightness.light;
  final cs =
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF3550DC),
        brightness: b,
      ).copyWith(
        primary: light ? const Color(0xFF3550DC) : const Color(0xFFB9C3FF),
        onPrimary: light ? Colors.white : const Color(0xFF14207A),
        primaryContainer: light
            ? const Color(0xFFE0E5FF)
            : const Color(0xFF2A3BA8),
        onPrimaryContainer: light
            ? const Color(0xFF14207A)
            : const Color(0xFFE0E5FF),
        tertiary: light ? const Color(0xFF8A5200) : const Color(0xFFFFC16B),
        tertiaryContainer: light
            ? const Color(0xFFFFE9C7)
            : const Color(0xFF5A3A00),
        onTertiaryContainer: light
            ? const Color(0xFF4A2C00)
            : const Color(0xFFFFE9C7),
        surface: light ? const Color(0xFFFAFAFD) : const Color(0xFF111320),
        surfaceContainerLowest: light ? Colors.white : const Color(0xFF0C0E18),
        surfaceContainerLow: light
            ? const Color(0xFFF4F5FA)
            : const Color(0xFF181B29),
        surfaceContainer: light
            ? const Color(0xFFEEF0F7)
            : const Color(0xFF1D2030),
        surfaceContainerHigh: light
            ? const Color(0xFFE7E9F2)
            : const Color(0xFF272A3B),
        surfaceContainerHighest: light
            ? const Color(0xFFE0E3EE)
            : const Color(0xFF323548),
        onSurfaceVariant: light
            ? const Color(0xFF555B73)
            : const Color(0xFFB4B9D0),
        outlineVariant: light
            ? const Color(0xFFD5D8E5)
            : const Color(0xFF3A3E53),
      );
  TextStyle t(double size, double height, FontWeight w, [double ls = 0]) =>
      TextStyle(
        fontSize: size,
        height: height / size,
        fontWeight: w,
        letterSpacing: ls,
      );
  final r14 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  final base = ThemeData(brightness: b, colorScheme: cs);
  return base.copyWith(
    scaffoldBackgroundColor: cs.surface,
    extensions: [StudyColors.of(b)],
    textTheme: base.textTheme.merge(
      TextTheme(
        headlineMedium: t(26, 34, FontWeight.w800, -0.8),
        titleLarge: t(20, 28, FontWeight.w700, -0.4),
        titleMedium: t(16, 24, FontWeight.w700, -0.2),
        titleSmall: t(14, 20, FontWeight.w700, -0.1),
        bodyLarge: t(16, 24, FontWeight.w400),
        bodyMedium: t(14, 21, FontWeight.w400),
        bodySmall: t(12.5, 18, FontWeight.w400),
        labelLarge: t(14.5, 20, FontWeight.w700, -0.1),
        labelMedium: t(12, 16, FontWeight.w700),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: cs.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: base.textTheme.titleMedium?.merge(
        t(16, 24, FontWeight.w700, -0.2).copyWith(color: cs.onSurface),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      elevation: 0,
      backgroundColor: cs.surfaceContainerLow,
      indicatorColor: cs.primaryContainer,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cs.surfaceContainerHigh,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: cs.primary, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: r14,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: r14,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: cs.primary,
      foregroundColor: cs.onPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: true,
      backgroundColor: cs.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide.none,
      backgroundColor: cs.surfaceContainerHigh,
      labelStyle: t(12, 16, FontWeight.w700).copyWith(color: cs.onSurface),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearMinHeight: 6,
      linearTrackColor: cs.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(99),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.fromLTRB(14, 4, 8, 4),
      minVerticalPadding: 8,
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: r14,
    ),
    dividerTheme: DividerThemeData(
      color: cs.outlineVariant,
      space: 1,
      thickness: 1,
    ),
  );
}

/// 이해도(알아요·모르겠어요) 색. 라이트·다크 각각 대비 4.5:1 이상.
/// [클래스] 테마 확장으로 등록되는 이해도 색 묶음(known/unknown과 그 배경·글자색).
class StudyColors extends ThemeExtension<StudyColors> {
  const StudyColors({
    required this.known,
    required this.knownContainer,
    required this.onKnownContainer,
    required this.unknown,
    required this.unknownContainer,
    required this.onUnknownContainer,
  });

  final Color known;
  final Color knownContainer;
  final Color onKnownContainer;
  final Color unknown;
  final Color unknownContainer;
  final Color onUnknownContainer;

  /// [기능] 라이트 모드용 이해도 색.
  static const light = StudyColors(
    known: Color(0xFF0B7D4E),
    knownContainer: Color(0xFFD9F4E5),
    onKnownContainer: Color(0xFF064D30),
    unknown: Color(0xFFC7343A),
    unknownContainer: Color(0xFFFFE1E1),
    onUnknownContainer: Color(0xFF7A1218),
  );

  /// [기능] 다크 모드용 이해도 색.
  static const dark = StudyColors(
    known: Color(0xFF5FD9A0),
    knownContainer: Color(0xFF0F4A30),
    onKnownContainer: Color(0xFFC6F5DC),
    unknown: Color(0xFFFF9A9A),
    unknownContainer: Color(0xFF6B1C20),
    onUnknownContainer: Color(0xFFFFE1E1),
  );

  /// [기능] 밝기 b에 맞는 이해도 색(light 또는 dark)을 돌려준다.
  /// [UI/UX] 다크 모드에서도 초록·빨강 표시가 잘 읽히게 한다.
  /// [이전] buildTheme(), StudyColors.from()
  /// [이후] 없음(값만 돌려준다)
  static StudyColors of(Brightness b) => b == Brightness.light ? light : dark;

  /// 테마에 없으면(테스트 등) 밝기에 맞는 기본값.
  /// [기능] context의 테마에서 StudyColors 확장을 꺼내고, 없으면 밝기에 맞는 기본값을 돌려준다.
  /// [UI/UX] 점검표·퀴즈·지도에서 아는 것/모르는 것을 같은 초록·빨강으로 표시하게 한다.
  /// [이전] PillTone.colors(), StepTimeline.build(), SegmentProgress.build(), CheckTab,
  ///      _QuizPageState, _NodeSheetState 등
  /// [이후] StudyColors.of()
  static StudyColors from(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<StudyColors>() ?? of(theme.brightness);
  }

  /// [기능] 바꿀 값이 없으므로 자기 자신을 그대로 돌려준다(ThemeExtension 규약).
  /// [UI/UX] 없음
  /// [이전] Flutter 프레임워크(테마 복사 시)
  /// [이후] 없음(값만 돌려준다)
  @override
  StudyColors copyWith() => this;

  /// [기능] 테마 전환 애니메이션 중간값으로, t가 0.5 미만이면 현재 색, 이상이면 other 색을 돌려준다.
  /// [UI/UX] 라이트↔다크 전환 시 이해도 색이 중간에 한 번에 바뀐다.
  /// [이전] Flutter 프레임워크(테마 애니메이션 중)
  /// [이후] 없음(값만 돌려준다)
  @override
  StudyColors lerp(StudyColors? other, double t) =>
      other == null || t < 0.5 ? this : other;
}
