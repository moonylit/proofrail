import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../config/api_config.dart';
import '../models/case_models.dart';
import '../theme/app_theme.dart';

class IdCardSection extends StatefulWidget {
  final IdMaskingReport? report;
  final String caseId;

  const IdCardSection({
    super.key,
    required this.report,
    required this.caseId,
  });

  @override
  State<IdCardSection> createState() => _IdCardSectionState();
}

class _IdCardSectionState extends State<IdCardSection> {
  int _viewIndex = 0; // 0: Redacted ID, 1: ELA Heatmap

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final isDone = report != null;
    final idImageUrl = ApiConfig.instance.resolveUrl('/static/${widget.caseId}_id_card.png');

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
                      'DPDP ON-DEVICE IDENTITY REDACTION',
                      style: AppTypography.mono(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (isDone) ...[
                      Builder(builder: (_) {
                        final v = (report.verdict ?? 'AUTHENTIC').toUpperCase();
                        final label = v == 'TAMPERED'
                            ? 'Tampered'
                            : (v == 'SUSPICIOUS' ? 'Suspicious' : 'Authentic');
                        final isBad = v == 'TAMPERED' || v == 'SUSPICIOUS';
                        return Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: isBad
                                ? AppColors.crimsonLight
                                : AppColors.emeraldLight,
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(
                              color: isBad
                                  ? AppColors.crimson.withValues(alpha: 0.3)
                                  : AppColors.emerald.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            label,
                            style: AppTypography.mono(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: isBad
                                  ? AppColors.crimson
                                  : AppColors.emerald,
                            ),
                          ),
                        );
                      }),
                    ],
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: isDone && report.dpdpCompliant
                            ? AppColors.emeraldLight
                            : AppColors.canvas,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: isDone && report.dpdpCompliant
                              ? AppColors.emerald.withValues(alpha: 0.3)
                              : AppColors.border,
                        ),
                      ),
                      child: Text(
                        isDone && report.dpdpCompliant
                            ? 'DPDP VERIFIED'
                            : 'AWAITING UPLOAD',
                        style: AppTypography.mono(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: isDone && report.dpdpCompliant
                              ? AppColors.emerald
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (isDone)
                  Text(
                    'Face: ${report.facePreserved ? "PRESERVED" : "ABSENT"}',
                    style: AppTypography.mono(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),

          // Compliance Banner
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: AppColors.canvas,
            child: Row(
              children: [
                const Icon(
                  Icons.shield_outlined,
                  size: 14,
                  color: AppColors.emerald,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'DPDP COMPLIANT — SENSITIVE DIGITS REDACTED ON-DEVICE BEFORE TRANSMISSION',
                    style: AppTypography.mono(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),

          // Content body
          Padding(
            padding: const EdgeInsets.all(16),
            child: isDone
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // View toggle bar
                      Row(
                        children: [
                          _buildToggleButton(0, 'Original (Masked ID)'),
                          const SizedBox(width: 8),
                          _buildToggleButton(1, 'Forgery Heatmap (ELA)'),
                        ],
                      ),
                      const SizedBox(height: 14),

                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Card Preview Container
                          Container(
                            width: 220,
                            height: 140,
                            decoration: BoxDecoration(
                              color: const Color(0xFF18181B),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: _viewIndex == 0
                                  ? Image.network(
                                      idImageUrl,
                                      fit: BoxFit.cover,
                                      errorBuilder: (context, error, stackTrace) =>
                                          _buildPlaceholder(
                                              Icons.badge_outlined, 'Redacted ID Cached'),
                                    )
                                  : _buildElaView(report),
                            ),
                          ),
                          const SizedBox(width: 16),

                          // Attributes, Forensics & hash details
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'SHA-256 AUDIT DIGEST',
                                  style: AppTypography.mono(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                SelectableText(
                                  report.sha256,
                                  style: AppTypography.mono(
                                    fontSize: 10,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 10),

                                // Forensics Metrics Row
                                Row(
                                  children: [
                                    if (report.elaScore != null) ...[
                                      _badgePill(
                                        'ELA RISK: ${(report.elaScore! * 100).toStringAsFixed(1)}%',
                                        isError: (report.elaScore ?? 0) > 0.25,
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    if (report.suspiciousBlocksCount != null) ...[
                                      _badgePill(
                                        'SUSPICIOUS BLOCKS: ${report.suspiciousBlocksCount}',
                                        isError: (report.suspiciousBlocksCount ?? 0) > 0,
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    if (report.dpdpMaskedAreaPct != null) ...[
                                      _badgePill(
                                        'MASKED: ${report.dpdpMaskedAreaPct!.toStringAsFixed(1)}%',
                                        isError: false,
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 10),

                                // Software Flags
                                if (report.softwareFlags != null &&
                                    report.softwareFlags!.isNotEmpty) ...[
                                  Text(
                                    'SOFTWARE FORGERY FLAGS',
                                    style: AppTypography.mono(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.crimson,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: report.softwareFlags!.map((flag) {
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: AppColors.crimsonLight,
                                          borderRadius: BorderRadius.circular(3),
                                          border: Border.all(
                                            color: AppColors.crimson
                                                .withValues(alpha: 0.3),
                                          ),
                                        ),
                                        child: Text(
                                          flag,
                                          style: AppTypography.mono(
                                            fontSize: 9,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.crimson,
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                  const SizedBox(height: 10),
                                ],

                                Text(
                                  'ON-DEVICE REDACTION TAGS',
                                  style: AppTypography.mono(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: report.maskedAttributes.map((attr) {
                                    return Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.canvas,
                                        borderRadius: BorderRadius.circular(3),
                                        border: Border.all(color: AppColors.border),
                                      ),
                                      child: Text(
                                        attr,
                                        style: AppTypography.mono(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'Awaiting borrower ID photo submission with local client-side ML masking.',
                        style: AppTypography.sans(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildToggleButton(int index, String label) {
    final isSelected = _viewIndex == index;
    return InkWell(
      onTap: () => setState(() => _viewIndex = index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.textPrimary : AppColors.canvas,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: isSelected ? AppColors.textPrimary : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: AppTypography.mono(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildElaView(IdMaskingReport report) {
    final rawBase64 = report.elaHeatmapBase64;
    if (rawBase64 == null || rawBase64.isEmpty) {
      return _buildPlaceholder(
          Icons.grain_outlined, 'No ELA Heatmap Generated');
    }

    try {
      final clean = rawBase64.contains(',') ? rawBase64.split(',').last : rawBase64;
      final bytes = base64Decode(clean);
      return Image.memory(
        bytes,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) =>
            _buildPlaceholder(Icons.broken_image, 'Invalid ELA Heatmap Data'),
      );
    } catch (_) {
      return _buildPlaceholder(Icons.broken_image, 'Failed to Decode ELA');
    }
  }

  Widget _buildPlaceholder(IconData icon, String label) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 28, color: Colors.white38),
          const SizedBox(height: 4),
          Text(
            label,
            style: AppTypography.mono(
              fontSize: 9,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    );
  }

  Widget _badgePill(String label, {required bool isError}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: isError ? AppColors.crimsonLight : AppColors.canvas,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(
          color: isError
              ? AppColors.crimson.withValues(alpha: 0.3)
              : AppColors.border,
        ),
      ),
      child: Text(
        label,
        style: AppTypography.mono(
          fontSize: 9,
          fontWeight: FontWeight.w700,
          color: isError ? AppColors.crimson : AppColors.textPrimary,
        ),
      ),
    );
  }
}
