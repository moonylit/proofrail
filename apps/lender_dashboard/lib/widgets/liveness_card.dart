import 'package:material_ui/material_ui.dart';
import '../models/case_models.dart';
import '../theme/app_theme.dart';

class LivenessCard extends StatelessWidget {
  final LivenessReport? report;
  final List<String> fallbackChallenge;

  const LivenessCard({
    super.key,
    required this.report,
    this.fallbackChallenge = const ['#00FF00', '#0066FF', '#FF00AA'],
  });

  Color _parseHex(String hex) {
    var c = hex.replaceAll('#', '');
    if (c.length == 6) {
      c = 'FF$c';
    }
    return Color(int.tryParse(c, radix: 16) ?? 0xFF000000);
  }

  @override
  Widget build(BuildContext context) {
    final isDone = report != null;
    final isHuman = report?.passed ?? false;
    final challenge = isDone && report!.expectedSequence.isNotEmpty
        ? report!.expectedSequence
        : fallbackChallenge;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Text(
                      'OPTICAL REFLECTION LIVENESS',
                      style: AppTypography.mono(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (isDone)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: isHuman
                              ? AppColors.emeraldLight
                              : AppColors.crimsonLight,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(
                            color: isHuman
                                ? AppColors.emerald.withValues(alpha: 0.3)
                                : AppColors.crimson.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          isHuman ? 'LIVE_HUMAN' : 'SPOOF_SUSPECTED',
                          style: AppTypography.mono(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: isHuman
                                ? AppColors.emerald
                                : AppColors.crimson,
                          ),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.canvas,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Text(
                          'AWAITING UPLOAD',
                          style: AppTypography.mono(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
                if (isDone)
                  Text(
                    'Score: ${report!.riskScore.toStringAsFixed(1)}/100',
                    style: AppTypography.mono(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),

          // Body
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ACTIVE FLASH CHALLENGE SEQUENCE',
                  style: AppTypography.mono(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: challenge.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final hex = entry.value;
                    final swatchColor = _parseHex(hex);

                    return Expanded(
                      child: Container(
                        margin: EdgeInsets.only(right: idx == challenge.length - 1 ? 0 : 8),
                        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                        decoration: BoxDecoration(
                          color: AppColors.canvas,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          children: [
                            Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: swatchColor,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.black12,
                                  width: 1,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'FLASH ${idx + 1}',
                              style: AppTypography.mono(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            Text(
                              hex,
                              style: AppTypography.mono(
                                fontSize: 10,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),

                if (isDone) ...[
                  Row(
                    children: [
                      Expanded(
                        child: _metricBox(
                          'REFLECTION CONFIDENCE',
                          '${(report!.reflectionConfidence * 100).toStringAsFixed(1)}%',
                          isPositive: report!.reflectionConfidence > 0.8,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _metricBox(
                          'FACE BIOMETRIC',
                          report!.faceDetected ? 'DETECTED' : 'NOT DETECTED',
                          isPositive: report!.faceDetected,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _metricBox(
                          'REFLECTION DELTA',
                          isHuman ? 'RGB SYNCED' : 'SPECTRUM MISMATCH',
                          isPositive: isHuman,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (report!.moireScore != null) ...[
                        Expanded(
                          child: _metricBox(
                            'SCREEN MOIRÉ',
                            '${(report!.moireScore! * 100).toStringAsFixed(1)}%',
                            isPositive: (report!.moireScore ?? 0) < 0.35,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (report!.motionDetected != null) ...[
                        Expanded(
                          child: _metricBox(
                            'MICRO-MOTION',
                            report!.motionDetected == true ? 'DETECTED' : 'STATIC/ABSENT',
                            isPositive: report!.motionDetected == true,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (report!.antiSpoofNotes != null &&
                      report!.antiSpoofNotes!.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'ANTI-SPOOF NOTES',
                      style: AppTypography.mono(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: report!.antiSpoofNotes!.map((note) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.canvas,
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            note,
                            style: AppTypography.mono(
                              fontSize: 9,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ] else ...[
                  Text(
                    'Borrower Android client will flash screen colors at 250ms intervals while recording subtle facial dermis reflection.',
                    style: AppTypography.sans(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricBox(String label, String value, {required bool isPositive}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTypography.mono(
              fontSize: 9,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppTypography.mono(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: isPositive ? AppColors.emerald : AppColors.crimson,
            ),
          ),
        ],
      ),
    );
  }
}
