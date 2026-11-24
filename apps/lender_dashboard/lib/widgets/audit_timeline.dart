import 'package:material_ui/material_ui.dart';
import '../models/case_models.dart';
import '../theme/app_theme.dart';

class AuditTimeline extends StatelessWidget {
  final Case caseData;

  const AuditTimeline({super.key, required this.caseData});

  @override
  Widget build(BuildContext context) {
    final milestones = <_TimelineItem>[
      _TimelineItem(
        title: 'Case Initialized & Challenge Generated',
        subtitle: 'Borrower ID: ${caseData.borrowerId} • Amount: ${Formatters.inr(caseData.requestedAmount)}',
        timestamp: Formatters.compactDateTime(caseData.createdAt),
        isCompleted: true,
        statusColor: AppColors.emerald,
        details: [
          'Flash Challenge: [${caseData.qrPayload.flashChallenge.join(', ')}]',
          'Expires: ${Formatters.compactDateTime(caseData.qrPayload.expiresAt)}',
        ],
      ),
      _TimelineItem(
        title: 'Income-Proof PDF Forensics Audit',
        subtitle: caseData.pdfReport != null
            ? (caseData.pdfReport!.tamperingDetected
                ? 'Tampering Detected — Arithmetic Discrepancy or Font Outliers'
                : 'Pristine Statement — Running Balance Verified')
            : 'Pending Borrower Upload',
        timestamp: caseData.pdfReport != null ? 'Audit Passed/Failed at Ingestion' : '—',
        isCompleted: caseData.pdfReport != null,
        statusColor: caseData.pdfReport == null
            ? AppColors.textTertiary
            : (caseData.pdfReport!.tamperingDetected ? AppColors.crimson : AppColors.emerald),
        details: caseData.pdfReport != null
            ? [
                'File: ${caseData.pdfReport!.fileName}',
                'SHA-256: ${Formatters.truncateHash(caseData.pdfReport!.sha256, head: 10, tail: 10)}',
                'Producer: ${caseData.pdfReport!.pdfProducer.isEmpty ? "Standard Core Banking" : caseData.pdfReport!.pdfProducer}',
                'Math Audit: ${caseData.pdfReport!.mathAuditPassed ? "PASSED (0 errors)" : "FAILED (Violations Found)"}',
                'Font Outliers: ${caseData.pdfReport!.fontOutliers.length}',
              ]
            : null,
      ),
      _TimelineItem(
        title: 'On-Device DPDP Privacy Redaction',
        subtitle: caseData.idReport != null
            ? 'Aadhaar / ID Card Processed with Zero PII in Transit'
            : 'Pending Borrower Scan',
        timestamp: caseData.idReport != null ? 'Masked On-Device in RAM' : '—',
        isCompleted: caseData.idReport != null,
        statusColor: caseData.idReport == null ? AppColors.textTertiary : AppColors.emerald,
        details: caseData.idReport != null
            ? [
                'DPDP Compliant: ${caseData.idReport!.dpdpCompliant ? "TRUE" : "FALSE"}',
                'Masked Attributes: ${caseData.idReport!.maskedAttributes.join(', ')}',
                'Face Preserved: ${caseData.idReport!.facePreserved ? "TRUE" : "FALSE"}',
                'SHA-256: ${Formatters.truncateHash(caseData.idReport!.sha256, head: 10, tail: 10)}',
              ]
            : null,
      ),
      _TimelineItem(
        title: 'Active Multi-Spectral Screen-Flash Liveness',
        subtitle: caseData.livenessReport != null
            ? (caseData.livenessReport!.passed
                ? 'Live Human Confirmed via Facial Reflection Analysis'
                : 'Spoof Suspected — Replay or Static Attack Detected')
            : 'Pending Color Challenge Playback',
        timestamp: caseData.livenessReport != null ? 'Reflection Engine Complete' : '—',
        isCompleted: caseData.livenessReport != null,
        statusColor: caseData.livenessReport == null
            ? AppColors.textTertiary
            : (caseData.livenessReport!.passed ? AppColors.emerald : AppColors.crimson),
        details: caseData.livenessReport != null
            ? [
                'Verdict: ${caseData.livenessReport!.verdict ?? (caseData.livenessReport!.passed ? "LIVE_HUMAN" : "SPOOF_SUSPECTED")}',
                'Reflection Confidence: ${(caseData.livenessReport!.reflectionConfidence * 100).toStringAsFixed(1)}%',
                'Face Detected: ${caseData.livenessReport!.faceDetected ? "TRUE" : "FALSE"}',
                'Sequence Match: [${caseData.livenessReport!.detectedSequence.join(', ')}]',
              ]
            : null,
      ),
      _TimelineItem(
        title: 'Ed25519 Cryptographic Trust Attestation Sealed',
        subtitle: caseData.trustToken != null
            ? 'Tamper-Evident Ed25519 Signature Generated over Canonical Payload'
            : 'Awaiting Pipeline Completion',
        timestamp: caseData.trustToken != null
            ? Formatters.compactDateTime(caseData.trustToken!.payload.issuedAt)
            : '—',
        isCompleted: caseData.trustToken != null,
        statusColor: caseData.trustToken == null
            ? AppColors.textTertiary
            : (caseData.trustToken!.payload.verdict == RiskVerdict.allow
                ? AppColors.emerald
                : (caseData.trustToken!.payload.verdict == RiskVerdict.block
                    ? AppColors.crimson
                    : AppColors.amber)),
        details: caseData.trustToken != null
            ? [
                'Algorithm: ${caseData.trustToken!.header.alg} (${caseData.trustToken!.header.typ})',
                'Public Key: ${Formatters.truncateHash(caseData.trustToken!.publicKey, head: 12, tail: 12)}',
                'Signature: ${Formatters.truncateHash(caseData.trustToken!.signature, head: 12, tail: 12)}',
                'Composite Verdict: ${caseData.trustToken!.payload.verdict.toApiString()} (${caseData.trustToken!.payload.compositeScore.toStringAsFixed(1)}/100)',
              ]
            : null,
      ),
      _TimelineItem(
        title: 'Institutional Underwriter Judgment',
        subtitle: caseData.finalDecision != null
            ? 'Verdict: ${caseData.finalDecision!.toApiString()} — ${caseData.decisionReason ?? "No reason provided"}'
            : 'Awaiting Human Underwriter Approval',
        timestamp: caseData.decisionTimestamp != null
            ? Formatters.compactDateTime(caseData.decisionTimestamp!)
            : '—',
        isCompleted: caseData.finalDecision != null,
        statusColor: caseData.finalDecision == null
            ? AppColors.textTertiary
            : (caseData.finalDecision == LenderDecision.approve
                ? AppColors.emerald
                : AppColors.crimson),
        details: caseData.finalDecision != null
            ? [
                'Decision: ${caseData.finalDecision!.toApiString()}',
                'Recorded At: ${caseData.decisionTimestamp != null ? Formatters.compactDateTime(caseData.decisionTimestamp!) : "—"}',
                if (caseData.decisionReason != null) 'Reason: ${caseData.decisionReason}',
              ]
            : null,
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'FORENSIC AUDIT TIMELINE',
                style: AppTypography.mono(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.canvas,
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  'IMMUTABLE EVENT LOG',
                  style: AppTypography.mono(fontSize: 10, color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 20),
          ...List.generate(milestones.length, (i) {
            final item = milestones[i];
            final isLast = (i == milestones.length - 1);
            return _buildTimelineStep(item, isLast: isLast);
          }),
        ],
      ),
    );
  }

  Widget _buildTimelineStep(_TimelineItem item, {required bool isLast}) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Vertical line & marker column
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: item.statusColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: item.statusColor.withValues(alpha: 0.3),
                        blurRadius: 4,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      color: AppColors.border,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // Event content
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          item.title,
                          style: AppTypography.mono(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: item.isCompleted ? AppColors.textPrimary : AppColors.textSecondary,
                          ),
                        ),
                      ),
                      Text(
                        item.timestamp,
                        style: AppTypography.mono(
                          fontSize: 11,
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.subtitle,
                    style: AppTypography.sans(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (item.details != null && item.details!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.canvas,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: item.details!.map((d) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 1.5),
                            child: Text(
                              d,
                              style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimelineItem {
  final String title;
  final String subtitle;
  final String timestamp;
  final bool isCompleted;
  final Color statusColor;
  final List<String>? details;

  _TimelineItem({
    required this.title,
    required this.subtitle,
    required this.timestamp,
    required this.isCompleted,
    required this.statusColor,
    this.details,
  });
}
