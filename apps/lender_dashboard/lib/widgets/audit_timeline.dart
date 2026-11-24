import 'package:material_ui/material_ui.dart';
import '../models/case_models.dart';
import '../models/governance_models.dart';
import '../services/gateway_client.dart';
import '../theme/app_theme.dart';

class AuditTimeline extends StatefulWidget {
  final Case caseData;
  final GatewayClient? gatewayClient;

  const AuditTimeline({
    super.key,
    required this.caseData,
    this.gatewayClient,
  });

  @override
  State<AuditTimeline> createState() => _AuditTimelineState();
}

class _AuditTimelineState extends State<AuditTimeline> {
  int _viewIndex = 0; // 0: Milestones, 1: Hash Chain Ledger
  bool _isLoadingLedger = false;
  CaseAuditResponse? _caseAudit;
  String? _ledgerError;

  @override
  void initState() {
    super.initState();
    if (widget.gatewayClient != null) {
      _loadLedger();
    }
  }

  @override
  void didUpdateWidget(covariant AuditTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.caseData.id != widget.caseData.id &&
        widget.gatewayClient != null) {
      _loadLedger();
    }
  }

  Future<void> _loadLedger() async {
    if (widget.gatewayClient == null) return;
    setState(() {
      _isLoadingLedger = true;
      _ledgerError = null;
    });

    try {
      final res = await widget.gatewayClient!.getCaseAuditLedger(widget.caseData.id);
      if (mounted) {
        setState(() {
          _caseAudit = res;
          _isLoadingLedger = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _ledgerError = e.toString();
          _isLoadingLedger = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final caseData = widget.caseData;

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
              Row(
                children: [
                  _tabBtn(0, 'Milestones'),
                  const SizedBox(width: 6),
                  _tabBtn(1, 'Hash Chain'),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 16),
          if (_viewIndex == 0)
            _buildMilestones(caseData)
          else
            _buildHashChainView(),
        ],
      ),
    );
  }

  Widget _tabBtn(int index, String label) {
    final isSelected = _viewIndex == index;
    return InkWell(
      onTap: () {
        setState(() => _viewIndex = index);
        if (index == 1 && _caseAudit == null && !_isLoadingLedger) {
          _loadLedger();
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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

  Widget _buildHashChainView() {
    if (_isLoadingLedger) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.textPrimary),
        ),
      );
    }

    if (_ledgerError != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              'Failed to load audit chain: $_ledgerError',
              style: AppTypography.mono(fontSize: 11, color: AppColors.crimson),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _loadLedger,
              child: Text('Retry', style: AppTypography.mono(fontSize: 11)),
            ),
          ],
        ),
      );
    }

    final audit = _caseAudit;
    if (audit == null || audit.entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(
            'No hash-chained audit ledger events recorded for this case yet.',
            style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Chain verification status
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: audit.chainValid ? AppColors.emeraldLight : AppColors.crimsonLight,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: audit.chainValid
                  ? AppColors.emerald.withValues(alpha: 0.3)
                  : AppColors.crimson.withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            children: [
              Icon(
                audit.chainValid ? Icons.lock_outline : Icons.broken_image_outlined,
                size: 14,
                color: audit.chainValid ? AppColors.emerald : AppColors.crimson,
              ),
              const SizedBox(width: 8),
              Text(
                audit.chainValid
                    ? 'HASH CHAIN VERIFIED — ALL PREV HASH LINKS CRYPTOGRAPHICALLY VALID'
                    : 'CHAIN INTEGRITY COMPROMISED — HASH MISMATCH DETECTED',
                style: AppTypography.mono(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: audit.chainValid ? AppColors.emerald : AppColors.crimson,
                ),
              ),
              const Spacer(),
              Text(
                '${audit.totalEntries} ENTRIES',
                style: AppTypography.mono(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: audit.chainValid ? AppColors.emerald : AppColors.crimson,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Entries list
        ...audit.entries.map((entry) => _buildLedgerEntryRow(entry)),
      ],
    );
  }

  Widget _buildLedgerEntryRow(AuditLedgerEntry entry) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.textPrimary,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      '#${entry.sequence}',
                      style: AppTypography.mono(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    entry.eventType,
                    style: AppTypography.mono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              Text(
                Formatters.compactDateTime(entry.timestamp),
                style: AppTypography.mono(fontSize: 10, color: AppColors.textTertiary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _hashRow('ENTRY HASH', entry.entryHash),
          const SizedBox(height: 4),
          _hashRow('PREV HASH', entry.prevHash),
          if (entry.payloadHash.isNotEmpty) ...[
            const SizedBox(height: 4),
            _hashRow('PAYLOAD HASH', entry.payloadHash),
          ],
        ],
      ),
    );
  }

  Widget _hashRow(String label, String hash) {
    return Row(
      children: [
        SizedBox(
          width: 90,
          child: Text(
            label,
            style: AppTypography.mono(fontSize: 9, color: AppColors.textTertiary, fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: Text(
            hash,
            style: AppTypography.mono(fontSize: 10, color: AppColors.textSecondary),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildMilestones(Case caseData) {
    final milestones = <_TimelineItem>[
      _TimelineItem(
        title: 'Case Initialized & Challenge Generated',
        subtitle:
            'Borrower ID: ${caseData.borrowerId} • Amount: ${Formatters.inr(caseData.requestedAmount)}',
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

    return Column(
      children: List.generate(milestones.length, (i) {
        final item = milestones[i];
        final isLast = (i == milestones.length - 1);
        return _buildTimelineStep(item, isLast: isLast);
      }),
    );
  }

  Widget _buildTimelineStep(_TimelineItem item, {required bool isLast}) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
                      ),
                    ],
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      color: AppColors.border,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        item.title,
                        style: AppTypography.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        item.timestamp,
                        style: AppTypography.mono(
                          fontSize: 10,
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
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
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.canvas,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: item.details!.map((detail) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 1),
                            child: Text(
                              detail,
                              style: AppTypography.mono(
                                fontSize: 10,
                                color: AppColors.textSecondary,
                              ),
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
