import 'package:material_ui/material_ui.dart';
import '../models/case_models.dart';
import '../theme/app_theme.dart';

class VerdictBadge extends StatelessWidget {
  final RiskVerdict? verdict;
  final bool compact;

  const VerdictBadge({super.key, required this.verdict, this.compact = false});

  @override
  Widget build(BuildContext context) {
    if (verdict == null) {
      return Container(
        padding: EdgeInsets.symmetric(
            horizontal: compact ? 6 : 8, vertical: compact ? 2 : 4),
        decoration: BoxDecoration(
          color: AppColors.canvas,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: AppColors.border),
        ),
        child: Text(
          'PENDING',
          style: AppTypography.mono(
            fontSize: compact ? 10 : 11,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
      );
    }

    Color bg;
    Color fg;
    Color border;
    String text;

    switch (verdict!) {
      case RiskVerdict.allow:
        bg = AppColors.emeraldLight;
        fg = AppColors.emerald;
        border = AppColors.emerald.withValues(alpha: 0.3);
        text = 'ALLOW';
        break;
      case RiskVerdict.flag:
        bg = AppColors.amberLight;
        fg = AppColors.amber;
        border = AppColors.amber.withValues(alpha: 0.3);
        text = 'FLAG';
        break;
      case RiskVerdict.block:
        bg = AppColors.crimsonLight;
        fg = AppColors.crimson;
        border = AppColors.crimson.withValues(alpha: 0.3);
        text = 'BLOCK';
        break;
    }

    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: compact ? 6 : 8, vertical: compact ? 2 : 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: border),
      ),
      child: Text(
        text,
        style: AppTypography.mono(
          fontSize: compact ? 10 : 11,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class CaseStatusBadge extends StatelessWidget {
  final CaseStatus status;

  const CaseStatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color fg;
    Color border;
    String text;

    switch (status) {
      case CaseStatus.pending:
        bg = AppColors.canvas;
        fg = AppColors.textSecondary;
        border = AppColors.border;
        text = 'PENDING';
        break;
      case CaseStatus.inProgress:
        bg = AppColors.amberLight;
        fg = AppColors.amber;
        border = AppColors.amber.withValues(alpha: 0.3);
        text = 'IN_PROGRESS';
        break;
      case CaseStatus.verdictReady:
        bg = AppColors.borderLight;
        fg = AppColors.textPrimary;
        border = AppColors.border;
        text = 'VERDICT_READY';
        break;
      case CaseStatus.approved:
        bg = AppColors.emeraldLight;
        fg = AppColors.emerald;
        border = AppColors.emerald.withValues(alpha: 0.3);
        text = 'APPROVED';
        break;
      case CaseStatus.rejected:
        bg = AppColors.crimsonLight;
        fg = AppColors.crimson;
        border = AppColors.crimson.withValues(alpha: 0.3);
        text = 'REJECTED';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: border),
      ),
      child: Text(
        text,
        style: AppTypography.mono(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

class DecisionBadge extends StatelessWidget {
  final LenderDecision? decision;

  const DecisionBadge({super.key, required this.decision});

  @override
  Widget build(BuildContext context) {
    if (decision == null) {
      return Text(
        '—',
        style: AppTypography.mono(color: AppColors.textSecondary),
      );
    }

    final isApproved = decision == LenderDecision.approve;
    final color = isApproved ? AppColors.emerald : AppColors.crimson;
    final bg = isApproved ? AppColors.emeraldLight : AppColors.crimsonLight;
    final border = isApproved
        ? AppColors.emerald.withValues(alpha: 0.3)
        : AppColors.crimson.withValues(alpha: 0.3);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: border),
      ),
      child: Text(
        isApproved ? 'APPROVED' : 'REJECTED',
        style: AppTypography.mono(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class CheckBadge extends StatelessWidget {
  final String label;
  final bool isCompleted;
  final bool? isFailed;

  const CheckBadge({
    super.key,
    required this.label,
    required this.isCompleted,
    this.isFailed,
  });

  @override
  Widget build(BuildContext context) {
    Color fg;
    Color bg;
    Color border;

    if (!isCompleted) {
      fg = AppColors.textTertiary;
      bg = AppColors.canvas;
      border = AppColors.border;
    } else if (isFailed == true) {
      fg = AppColors.crimson;
      bg = AppColors.crimsonLight;
      border = AppColors.crimson.withValues(alpha: 0.3);
    } else {
      fg = AppColors.emerald;
      bg = AppColors.emeraldLight;
      border = AppColors.emerald.withValues(alpha: 0.3);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: AppTypography.mono(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}
