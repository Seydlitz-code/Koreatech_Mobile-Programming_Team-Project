import 'package:material_ui/material_ui.dart';

import '../db.dart';
import 'theme.dart';

/// 진행 중인 색인 작업 표시용.
class IndexJob {
  IndexJob(this.title, {this.note});
  final String title;

  /// 제목 아래 한 줄 설명(예: "기본 대학요람 2/6권").
  final String? note;
  int done = 0;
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
IconData folderIcon(DocFolder f) => switch (f.kind) {
  FolderKind.handbook => Icons.school_outlined,
  FolderKind.lecture => Icons.menu_book_outlined,
  FolderKind.course => Icons.folder_outlined,
};

/// 간격 규칙(4의 배수). 화면 좌우 여백은 [screen].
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

enum PillTone {
  primary,
  known,
  unknown,
  warn,
  neutral;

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

enum StepStatus { done, running, waiting, failed }

class TimelineStep {
  const TimelineStep(this.title, this.state, {this.detail});
  final String title;
  final StepStatus state;
  final String? detail;
}

/// 선으로 이어진 단계 목록(완료·진행·대기·실패).
class StepTimeline extends StatelessWidget {
  const StepTimeline({super.key, required this.steps});

  final List<TimelineStep> steps;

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
Future<String?> askPdfPassword(
  BuildContext context,
  String fileName, {
  bool retry = false,
}) => showDialog<String>(
  context: context,
  builder: (_) => _PasswordDialog(fileName: fileName, retry: retry),
);

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.fileName, required this.retry});

  final String fileName;
  final bool retry;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _controller.text;
    if (v.isEmpty) return;
    Navigator.pop(context, v);
  }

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
