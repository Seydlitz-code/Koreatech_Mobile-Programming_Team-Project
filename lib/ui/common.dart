// [파일] lib/ui/common.dart
// [역할] 여러 화면이 같이 쓰는 공통 UI 부품 모음(폴더 칩, 제목, 빈 화면, 묶음 카드, 알약, 인용 블록,
//        단계 타임라인, 진행 막대, 오류 카드, PDF 암호 대화상자, 상태 띠)과 간격 규칙(AppSpace).
//        화면마다 모양이 달라지지 않도록 한곳에서 정의한다.
import 'package:material_ui/material_ui.dart';

import '../db.dart';
import 'theme.dart';

/// 진행 중인 색인 작업 표시용.
/// [클래스] 색인 중인 PDF의 제목·설명·진행 쪽수(done/total)를 담는 상태 객체.
class IndexJob {
  /// [기능] 제목과 선택적 설명으로 색인 작업 표시 객체를 만든다(진행 수는 0에서 시작).
  IndexJob(this.title, {this.note});

  /// [기능] 진행 카드에 보일 작업 제목(보통 PDF 파일명).
  final String title;

  /// 제목 아래 한 줄 설명(예: "기본 대학요람 2/6권").
  final String? note;

  /// [기능] 지금까지 색인한 쪽 수.
  int done = 0;

  /// [기능] 전체 쪽 수. 0이면 아직 준비 중.
  int total = 0;
}

/// 폴더 고르기 칩: 전체 + 모든 폴더. 폴더가 많으면 옆으로 민다.
class FolderChips extends StatelessWidget {
  const FolderChips({
    super.key,
    required this.folders,
    required this.selected,
    required this.onSelected,
    this.counts,
    this.trailing,
  });

  final List<DocFolder> folders;

  /// 고른 폴더의 id. null이면 전체.
  final int? selected;
  final ValueChanged<DocFolder?> onSelected;

  /// 주면 이름 옆에 문서 수를 붙인다(폴더 id → 수, 전체는 합계).
  final Map<int, int>? counts;

  /// 칩 줄 끝에 붙일 것(예: 새 폴더 칩).
  final Widget? trailing;

  /// [기능] '전체' 칩과 폴더마다 칩을 가로로 늘어놓고, counts가 있으면 이름 옆에 문서 수를 붙인다.
  /// [UI/UX] 자료함·검색 범위에서 폴더를 한 번 눌러 고른다. 폴더가 많으면 옆으로 밀어 본다.
  ///      고른 칩이 강조되고 누르면 onSelected로 그 폴더(전체는 null)를 알린다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _DocumentTabState, ScopePicker
  /// [이후] 칩을 누르면 onSelected 콜백(부모가 넘긴 폴더 선택 처리)
  @override
  Widget build(BuildContext context) {
    String label(DocFolder? f) {
      final name = f?.name ?? '전체';
      final c = counts;
      if (c == null) return name;
      final n = f == null
          ? c.values.fold<int>(0, (a, b) => a + b)
          : (c[f.id] ?? 0);
      return '$name $n';
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final f in <DocFolder?>[null, ...folders])
            Padding(
              padding: const EdgeInsets.only(right: AppSpace.sm),
              child: ChoiceChip(
                label: Text(label(f)),
                selected: selected == f?.id,
                showCheckmark: false,
                onSelected: (_) => onSelected(f),
              ),
            ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 폴더 종류별 아이콘.
/// [기능] 폴더 종류(대학요람·강의자료·과목)를 받아 그에 맞는 아이콘을 돌려준다.
/// [UI/UX] 자료함 폴더 줄 앞 아이콘 타일로 폴더 종류를 한눈에 구분하게 한다.
/// [이전] _DocumentTabState(폴더 목록 줄의 IconTile)
/// [이후] 없음(값만 돌려준다)
IconData folderIcon(DocFolder f) => switch (f.kind) {
  FolderKind.handbook => Icons.school_outlined,
  FolderKind.lecture => Icons.menu_book_outlined,
  FolderKind.course => Icons.folder_outlined,
};

/// 간격 규칙(4의 배수). 화면 좌우 여백은 [screen].
/// [클래스] 앱 전체에서 쓰는 여백 상수 모음. 화면마다 간격이 들쭉날쭉하지 않게 한다.
abstract final class AppSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const section = 32.0;
  static const screen = 16.0;
}

/// 탭 맨 위의 큰 제목과 설명.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget? trailing;

  /// [기능] 큰 제목과 회색 설명을 세로로 쌓고, 오른쪽에 trailing을 붙인 머리 영역을 만든다.
  /// [UI/UX] 탭 맨 위에 "이 화면이 무엇인지"를 큰 글씨로 알려 준다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 현재 lib 안에는 PageHeader를 쓰는 화면이 없다.
  /// [이후] 없음(위젯만 돌려준다)
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm, bottom: AppSpace.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.headlineMedium),
                const SizedBox(height: AppSpace.xs),
                Text(
                  subtitle,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 소제목. 오른쪽에 "전체 보기" 같은 버튼을 둘 수 있다.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  /// [기능] 높이 40의 한 줄 소제목을 그리고, 오른쪽에 trailing(버튼 등)을 둔다. 길면 말줄임.
  /// [UI/UX] 목록 구역의 이름("최근 질문", "검색 결과 N건" 등)을 같은 모양으로 보여 준다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _AskTabState, _SearchTabState,
  ///      _DocumentTabState._sectionTitle(), _ComparePageState, PlanView 등
  /// [이후] 없음(위젯만 돌려준다)
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// 색인 진행 카드: 제목, 퍼센트, 쪽수, 막대.
class IndexProgress extends StatelessWidget {
  const IndexProgress({super.key, required this.job});

  final IndexJob job;

  /// [기능] job의 done/total로 진행률을 계산해 제목·퍼센트·설명·진행 막대를 그린다.
  ///      total이 0이면 "준비 중…"과 움직이는 막대를 보인다.
  /// [UI/UX] PDF를 추가할 때 자료함 위에 "'파일명' 색인 중 (3/10쪽) 30%" 카드가 떠서
  ///      얼마나 남았는지 알려 준다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _DocumentTabState
  /// [이후] 없음(위젯만 돌려준다)
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final value = job.total == 0 ? null : job.done / job.total;
    return Container(
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: cs.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  job.total == 0
                      ? "'${job.title}' 준비 중…"
                      : "'${job.title}' 색인 중 (${job.done}/${job.total}쪽)",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: cs.onPrimaryContainer,
                  ),
                ),
              ),
              if (value != null)
                Text(
                  '${(value * 100).round()}%',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: cs.onPrimaryContainer,
                  ),
                ),
            ],
          ),
          if (job.note != null) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              job.note!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onPrimaryContainer,
              ),
            ),
          ],
          const SizedBox(height: AppSpace.md),
          LinearProgressIndicator(
            value: value,
            backgroundColor: cs.surfaceContainerLowest.withValues(alpha: 0.6),
          ),
        ],
      ),
    );
  }
}

/// 빈 화면: 원형 아이콘 타일, 설명, 버튼.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String message;
  final Widget? action;

  /// [기능] 원형 아이콘 타일, 가운데 정렬 설명, 선택적 action 버튼을 세로로 그린다.
  /// [UI/UX] 목록이 비었을 때 빈 화면 대신 "무엇을 하면 되는지" 안내를 가운데에 보여 준다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _AskTabState, _SearchTabState,
  ///      _DocumentTabState, CheckTab, MapsTab, _TrashPageState
  /// [이후] 없음(위젯만 돌려준다)
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
      // 목록 밖(예: Scaffold body)에 바로 놓여도 가운데 오도록 가로를 채운다.
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 30, color: cs.onPrimaryContainer),
            ),
            const SizedBox(height: AppSpace.lg),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: AppSpace.xl),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// 여러 줄을 한 면으로 묶고 사이에 구분선을 넣는다. 줄마다 카드를 두르지 않는다.
class GroupCard extends StatelessWidget {
  const GroupCard({super.key, required this.children, this.outlined = false});

  final List<Widget> children;

  /// 흰 면 + 1px 테두리(누르는 카드). 아니면 옅은 색 면.
  final bool outlined;

  /// [기능] children을 둥근 면 하나에 세로로 넣고 사이사이에 구분선을 끼운다.
  /// [UI/UX] 설정 메뉴·문서 목록·휴지통처럼 여러 줄을 카드 하나로 깔끔하게 묶어 보여 준다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _SettingsPageState,
  ///      _AiSettingsPageState, _TrashPageState, _AskTabState 등
  /// [이후] 없음(위젯만 돌려준다)
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: outlined ? cs.surfaceContainerLowest : cs.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: outlined ? BorderSide(color: cs.outlineVariant) : BorderSide.none,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(indent: 14, endIndent: 14),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// 40dp 아이콘 타일(자료·지도 종류).
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.tone = PillTone.primary});

  final IconData icon;
  final PillTone tone;

  /// [기능] tone 색으로 칠한 40x40 둥근 사각형 안에 아이콘을 넣어 돌려준다.
  /// [UI/UX] 목록 줄 앞에 같은 크기의 아이콘 타일을 두어 줄 종류를 알아보기 쉽게 한다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _MenuTile, _TrashRow,
  ///      _DocumentTabState, _AskTabState, MapsTab
  /// [이후] PillTone.colors()
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = tone.colors(context);
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 22, color: fg),
    );
  }
}

/// [클래스] 알약·아이콘 타일·상태 띠의 색 톤(기본, 앎, 모름, 경고, 중립).
enum PillTone {
  primary,
  known,
  unknown,
  warn,
  neutral;

  /// [기능] 현재 테마에서 이 톤에 맞는 (배경색, 글자색) 짝을 돌려준다.
  /// [UI/UX] 같은 톤이면 어느 화면에서든 같은 색으로 보이고, 다크 모드에서도 대비가 유지된다.
  /// [이전] IconTile.build(), StatusPill.build(), StatusBand.build()
  /// [이후] StudyColors.from()
  (Color, Color) colors(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final study = StudyColors.from(context);
    return switch (this) {
      PillTone.primary => (cs.primaryContainer, cs.onPrimaryContainer),
      PillTone.known => (study.knownContainer, study.onKnownContainer),
      PillTone.unknown => (study.unknownContainer, study.onUnknownContainer),
      PillTone.warn => (cs.tertiaryContainer, cs.onTertiaryContainer),
      PillTone.neutral => (cs.surfaceContainerHigh, cs.onSurfaceVariant),
    };
  }
}

/// 작은 알약 표시(쪽수, 상태).
class StatusPill extends StatelessWidget {
  const StatusPill(
    this.text, {
    super.key,
    this.tone = PillTone.neutral,
    this.icon,
  });

  final String text;
  final PillTone tone;
  final IconData? icon;

  /// [기능] tone 색의 둥근 알약 안에 선택적 아이콘과 한 줄 글자를 넣어 돌려준다.
  /// [UI/UX] "12쪽", "키 저장됨", "원문 확인됨" 같은 짧은 상태를 작은 배지로 보여 준다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: QuoteBlock, _ProviderCard,
  ///      SearchResultCard, _QuizPageState, _DocumentTabState 등
  /// [이후] PillTone.colors()
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = tone.colors(context);
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// 근거 블록: 인용문 + 원문 확인 알약 + "자료명 · 쪽".
/// 지도 시트, 퀴즈 피드백, 비교 화면이 같은 모양으로 쓴다.
class QuoteBlock extends StatelessWidget {
  const QuoteBlock({
    super.key,
    required this.quote,
    this.verified,
    this.source,
    this.verifiedText = '원문 확인됨',
    this.unverifiedText = '근거 미확인',
  });

  final String quote;

  /// true: 원문에서 찾음, false: 못 찾음, null: 알약 없음.
  final bool? verified;

  /// "자료명 · N쪽" 같은 출처.
  final String? source;
  final String verifiedText;
  final String unverifiedText;

  /// [기능] 왼쪽 파란 줄이 있는 상자에 인용문을 넣고, verified·source가 있으면
  ///      원문 확인 알약과 출처 글자를 아래에 붙인다.
  /// [UI/UX] AI가 뽑은 근거 문장이 실제 PDF에 있는지(원문 확인됨/근거 미확인)와
  ///      어느 자료 몇 쪽인지 함께 보여 줘 답을 믿을 수 있게 한다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _NodeSheetState(지도 시트),
  ///      _Feedback(퀴즈 피드백)
  /// [이후] StatusPill(원문 확인 알약)
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border(left: BorderSide(color: cs.primary, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('“$quote”', style: theme.textTheme.bodyMedium),
          if (verified != null || source != null) ...[
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (verified != null)
                  StatusPill(
                    verified! ? verifiedText : unverifiedText,
                    tone: verified! ? PillTone.known : PillTone.warn,
                    icon: verified! ? Icons.verified_outlined : Icons.help,
                  ),
                if (source != null)
                  Text(
                    source!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// [클래스] 타임라인 단계의 상태(완료, 진행 중, 대기, 실패).
enum StepStatus { done, running, waiting, failed }

/// [클래스] StepTimeline에 넣을 한 단계(제목, 상태, 선택적 설명).
class TimelineStep {
  /// [기능] 제목·상태·설명으로 단계 하나를 만든다.
  const TimelineStep(this.title, this.state, {this.detail});
  final String title;
  final StepStatus state;
  final String? detail;
}

/// 선으로 이어진 단계 목록(완료·진행·대기·실패).
class StepTimeline extends StatelessWidget {
  const StepTimeline({super.key, required this.steps});

  final List<TimelineStep> steps;

  /// [기능] steps를 위에서 아래로 그리며, 왼쪽에 상태 표시 원과 다음 단계까지 잇는 선을,
  ///      오른쪽에 제목(상태별 색)과 설명을 둔다.
  /// [UI/UX] AI 처리·퀴즈 준비가 지금 몇 번째 단계인지(완료 체크, 진행 중 회전, 실패 느낌표)
  ///      한눈에 보여 줘 기다리는 동안 답답하지 않게 한다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _ProgressView(결과 화면), _QuizPageState
  /// [이후] _mark(), StudyColors.from()
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final study = StudyColors.from(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < steps.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 28,
                  child: Column(
                    children: [
                      _mark(steps[i].state, cs, study),
                      if (i < steps.length - 1)
                        Expanded(
                          child: Container(
                            width: 2,
                            margin: const EdgeInsets.symmetric(vertical: 2),
                            color: steps[i].state == StepStatus.done
                                ? study.known
                                : cs.outlineVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 3),
                        Text(
                          steps[i].title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: switch (steps[i].state) {
                              StepStatus.waiting => cs.onSurfaceVariant,
                              StepStatus.running => cs.primary,
                              StepStatus.failed => cs.error,
                              StepStatus.done => cs.onSurface,
                            },
                          ),
                        ),
                        if (steps[i].detail != null)
                          Text(
                            steps[i].detail!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// [기능] 단계 상태 s에 맞는 26dp 원 표시(완료=체크, 진행=회전 표시, 실패=느낌표, 대기=빈 테두리)를 만든다.
  /// [UI/UX] 타임라인 왼쪽 동그라미로 각 단계의 상태를 색과 모양으로 구분해 준다.
  /// [이전] StepTimeline.build()
  /// [이후] 없음(위젯만 돌려준다)
  Widget _mark(StepStatus s, ColorScheme cs, StudyColors study) {
    Widget circle(Color bg, Widget child) => Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: child,
    );
    return switch (s) {
      StepStatus.done => circle(
        study.known,
        Icon(Icons.check, size: 16, color: cs.surface),
      ),
      StepStatus.running => circle(
        cs.primaryContainer,
        SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2.5, color: cs.primary),
        ),
      ),
      StepStatus.failed => circle(
        cs.error,
        Icon(Icons.priority_high, size: 16, color: cs.onError),
      ),
      StepStatus.waiting => Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: cs.outlineVariant, width: 2),
        ),
      ),
    };
  }
}

/// N칸 분할 진행 막대.
class SegmentProgress extends StatelessWidget {
  const SegmentProgress({
    super.key,
    required this.total,
    required this.done,
    this.active = true,
    this.marks,
  });

  final int total;
  final int done;

  /// done 다음 칸을 진행 중으로 칠한다.
  final bool active;

  /// 칸별 결과. true는 맞힘(초록), false는 틀림(빨강), null은 아직 안 푼 칸.
  /// 주면 done 대신 이 값으로 칸 색을 정한다.
  final List<bool?>? marks;

  /// [기능] total개의 칸을 가로로 나눠 그리고, done·active 또는 marks(맞힘/틀림)에 따라 칸 색을 정한다.
  /// [UI/UX] 퀴즈 몇 번째 문제인지, 맞힌 문제는 초록·틀린 문제는 빨강으로, AI 처리 단계는
  ///      채워진 칸으로 진행 정도를 보여 준다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _QuizPageState, _ProgressView
  /// [이후] StudyColors.from()
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final study = StudyColors.from(context);
    Color segment(int i) {
      final m = marks;
      if (m != null) {
        final v = i < m.length ? m[i] : null;
        if (v == true) return study.known;
        if (v == false) return study.unknown;
        return active && i == done
            ? cs.primary.withValues(alpha: 0.4)
            : cs.surfaceContainerHighest;
      }
      return i < done
          ? cs.primary
          : (active && i == done
                ? cs.primary.withValues(alpha: 0.4)
                : cs.surfaceContainerHighest);
    }

    return Row(
      children: [
        for (var i = 0; i < total; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: Container(
              height: 6,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                color: segment(i),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// 오류 카드 + [다시 시도].
class ErrorCard extends StatelessWidget {
  const ErrorCard({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = '다시 시도',
  });

  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;

  /// [기능] 오류 아이콘과 message를 붉은 카드에 넣고, onRetry가 있으면 [다시 시도] 버튼을 붙인다.
  /// [UI/UX] AI 호출 등이 실패했을 때 이유를 보여 주고 버튼 한 번으로 다시 시도하게 한다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _ProgressView(결과 화면), _QuizPageState
  /// [이후] 버튼을 누르면 onRetry 콜백(예: _QuizPageState._prepare())
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: cs.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, color: cs.onErrorContainer),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
          if (onRetry != null) ...[
            const SizedBox(height: AppSpace.md),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(retryLabel),
            ),
          ],
        ],
      ),
    );
  }
}

/// 암호 PDF의 암호를 묻는다. 취소하면 null.
/// pdfrx는 암호가 틀리면 같은 함수를 다시 부르므로 [retry]로 틀렸다는 안내를 띄운다.
/// [기능] 파일명과 재시도 여부를 받아 암호 입력 대화상자를 띄우고, 입력한 암호(취소 시 null)를 돌려준다.
/// [UI/UX] 암호 걸린 PDF를 추가하거나 열 때 "PDF 암호" 창이 뜨고, 틀리면 빨간 안내가 함께 보인다.
/// [이전] _AppShellState._passwordProvider()(PDF 추가·재색인 시), _ViewerPageState._passwordProvider()
/// [이후] showDialog(→ _PasswordDialog)
Future<String?> askPdfPassword(
  BuildContext context,
  String fileName, {
  bool retry = false,
}) => showDialog<String>(
  context: context,
  builder: (_) => _PasswordDialog(fileName: fileName, retry: retry),
);

/// [클래스] PDF 암호를 입력받는 대화상자 위젯(askPdfPassword가 띄운다).
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.fileName, required this.retry});

  final String fileName;
  final bool retry;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

/// [클래스] 암호 입력칸 상태를 가진 _PasswordDialog의 State.
class _PasswordDialogState extends State<_PasswordDialog> {
  /// [기능] 암호 입력칸의 글자를 담는 컨트롤러.
  final _controller = TextEditingController();

  /// [기능] 대화상자가 닫힐 때 입력 컨트롤러를 정리한다.
  /// [UI/UX] 없음(메모리 누수를 막는다)
  /// [이전] Flutter 프레임워크(위젯이 화면에서 빠질 때)
  /// [이후] 없음
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// [기능] 입력한 암호가 비어 있지 않으면 그 값을 결과로 대화상자를 닫는다.
  /// [UI/UX] [확인]이나 키보드 완료를 누르면 창이 닫히고 PDF 열기가 이어진다. 빈칸이면 아무 일도 없다.
  /// [이전] 사용자가 [확인] 버튼을 누를 때(onPressed), 입력칸에서 완료를 누를 때(onSubmitted)
  /// [이후] Navigator.pop(→ askPdfPassword()가 암호를 돌려받음)
  void _submit() {
    final v = _controller.text;
    if (v.isEmpty) return;
    Navigator.pop(context, v);
  }

  /// [기능] 파일명 안내, (재시도면) 틀렸다는 빨간 문구, 가려진 암호 입력칸, [취소]/[확인] 버튼을 그린다.
  /// [UI/UX] 암호 PDF를 열 때 뜨는 "PDF 암호" 창. 입력칸에 바로 커서가 가 있다.
  /// [이전] Flutter 프레임워크(대화상자를 그릴 때, setState 후 다시 그릴 때)
  /// [이후] _submit(), Navigator.pop(취소 → null)
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('PDF 암호'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("'${widget.fileName}'은(는) 암호가 걸려 있어요."),
          if (widget.retry) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              '암호가 맞지 않아요. 다시 입력해 주세요.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: AppSpace.md),
          TextField(
            controller: _controller,
            obscureText: true,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: '암호'),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(onPressed: _submit, child: const Text('확인')),
      ],
    );
  }
}

/// 상태 띠(사용 중 제공자, 검증 결과, 퀴즈 정답 여부).
class StatusBand extends StatelessWidget {
  const StatusBand({
    super.key,
    required this.icon,
    required this.text,
    this.tone = PillTone.primary,
    this.error = false,
    this.textKey,
  });

  final IconData icon;
  final String text;
  final PillTone tone;
  final bool error;
  final Key? textKey;

  /// [기능] 아이콘과 굵은 글자를 tone 색(error면 오류색) 띠에 넣어 돌려준다.
  /// [UI/UX] "현재 사용 중: Claude", 키 확인 결과, 퀴즈 정답 여부를 눈에 띄는 띠로 알려 준다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _AiSettingsPageState, _Feedback(퀴즈)
  /// [이후] PillTone.colors()
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final (bg, fg) = error
        ? (cs.errorContainer, cs.onErrorContainer)
        : tone.colors(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              text,
              key: textKey,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
