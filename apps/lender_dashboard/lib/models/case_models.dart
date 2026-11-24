import 'dart:convert';

enum RiskVerdict {
  allow,
  flag,
  block;

  static RiskVerdict? fromString(String? val) {
    if (val == null) return null;
    switch (val.toUpperCase()) {
      case 'ALLOW':
        return RiskVerdict.allow;
      case 'FLAG':
        return RiskVerdict.flag;
      case 'BLOCK':
        return RiskVerdict.block;
      default:
        return null;
    }
  }

  String toApiString() {
    switch (this) {
      case RiskVerdict.allow:
        return 'ALLOW';
      case RiskVerdict.flag:
        return 'FLAG';
      case RiskVerdict.block:
        return 'BLOCK';
    }
  }
}

enum CaseStatus {
  pending,
  inProgress,
  verdictReady,
  approved,
  rejected;

  static CaseStatus fromString(String val) {
    switch (val.toUpperCase()) {
      case 'PENDING':
        return CaseStatus.pending;
      case 'IN_PROGRESS':
        return CaseStatus.inProgress;
      case 'VERDICT_READY':
        return CaseStatus.verdictReady;
      case 'APPROVED':
        return CaseStatus.approved;
      case 'REJECTED':
        return CaseStatus.rejected;
      default:
        return CaseStatus.pending;
    }
  }

  String toApiString() {
    switch (this) {
      case CaseStatus.pending:
        return 'PENDING';
      case CaseStatus.inProgress:
        return 'IN_PROGRESS';
      case CaseStatus.verdictReady:
        return 'VERDICT_READY';
      case CaseStatus.approved:
        return 'APPROVED';
      case CaseStatus.rejected:
        return 'REJECTED';
    }
  }
}

enum LenderDecision {
  approve,
  reject;

  static LenderDecision? fromString(String? val) {
    if (val == null) return null;
    switch (val.toUpperCase()) {
      case 'APPROVE':
      case 'APPROVED':
        return LenderDecision.approve;
      case 'REJECT':
      case 'REJECTED':
        return LenderDecision.reject;
      default:
        return null;
    }
  }

  String toApiString() {
    switch (this) {
      case LenderDecision.approve:
        return 'APPROVE';
      case LenderDecision.reject:
        return 'REJECT';
    }
  }
}

enum CheckStatus {
  passed,
  flagged,
  failed;

  static CheckStatus fromString(String val) {
    switch (val.toUpperCase()) {
      case 'PASSED':
        return CheckStatus.passed;
      case 'FLAGGED':
        return CheckStatus.flagged;
      case 'FAILED':
        return CheckStatus.failed;
      default:
        return CheckStatus.flagged;
    }
  }

  String toApiString() {
    switch (this) {
      case CheckStatus.passed:
        return 'PASSED';
      case CheckStatus.flagged:
        return 'FLAGGED';
      case CheckStatus.failed:
        return 'FAILED';
    }
  }
}

enum WebSocketEventType {
  caseCreated,
  pdfAnalyzed,
  idMaskedUploaded,
  livenessAnalyzed,
  verdictIssued,
  lenderDecision,
  caseRescored,
  policyActivated,
  webhookRegistered,
  trustTokenRevoked,
  unknown;

  static WebSocketEventType fromString(String val) {
    switch (val.toUpperCase()) {
      case 'CASE_CREATED':
        return WebSocketEventType.caseCreated;
      case 'PDF_ANALYZED':
        return WebSocketEventType.pdfAnalyzed;
      case 'ID_MASKED_UPLOADED':
        return WebSocketEventType.idMaskedUploaded;
      case 'LIVENESS_ANALYZED':
        return WebSocketEventType.livenessAnalyzed;
      case 'VERDICT_ISSUED':
        return WebSocketEventType.verdictIssued;
      case 'LENDER_DECISION':
        return WebSocketEventType.lenderDecision;
      case 'CASE_RESCORED':
        return WebSocketEventType.caseRescored;
      case 'POLICY_ACTIVATED':
        return WebSocketEventType.policyActivated;
      case 'WEBHOOK_REGISTERED':
        return WebSocketEventType.webhookRegistered;
      case 'TRUST_TOKEN_REVOKED':
        return WebSocketEventType.trustTokenRevoked;
      default:
        return WebSocketEventType.unknown;
    }
  }

  String toApiString() {
    switch (this) {
      case WebSocketEventType.caseCreated:
        return 'CASE_CREATED';
      case WebSocketEventType.pdfAnalyzed:
        return 'PDF_ANALYZED';
      case WebSocketEventType.idMaskedUploaded:
        return 'ID_MASKED_UPLOADED';
      case WebSocketEventType.livenessAnalyzed:
        return 'LIVENESS_ANALYZED';
      case WebSocketEventType.verdictIssued:
        return 'VERDICT_ISSUED';
      case WebSocketEventType.lenderDecision:
        return 'LENDER_DECISION';
      case WebSocketEventType.caseRescored:
        return 'CASE_RESCORED';
      case WebSocketEventType.policyActivated:
        return 'POLICY_ACTIVATED';
      case WebSocketEventType.webhookRegistered:
        return 'WEBHOOK_REGISTERED';
      case WebSocketEventType.trustTokenRevoked:
        return 'TRUST_TOKEN_REVOKED';
      case WebSocketEventType.unknown:
        return 'UNKNOWN';
    }
  }
}

class QrPayload {
  final String gatewayUrl;
  final String caseId;
  final List<String> flashChallenge;
  final String expiresAt;
  final String? qrUrl;
  final String? lanUrl;

  QrPayload({
    required this.gatewayUrl,
    required this.caseId,
    required this.flashChallenge,
    required this.expiresAt,
    this.qrUrl,
    this.lanUrl,
  });

  factory QrPayload.fromJson(Map<String, dynamic> json) {
    return QrPayload(
      gatewayUrl: json['gateway_url'] as String? ?? '',
      caseId: json['case_id'] as String? ?? '',
      flashChallenge: (json['flash_challenge'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      expiresAt: json['expires_at'] as String? ?? '',
      qrUrl: json['qr_url'] as String?,
      lanUrl: json['lan_url'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'gateway_url': gatewayUrl,
        'case_id': caseId,
        'flash_challenge': flashChallenge,
        'expires_at': expiresAt,
        if (qrUrl != null) 'qr_url': qrUrl,
        if (lanUrl != null) 'lan_url': lanUrl,
      };

  String toQrString() {
    if (qrUrl != null && qrUrl!.isNotEmpty) {
      return qrUrl!;
    }
    return jsonEncode(toJson());
  }
}

class FontOutlier {
  final int page;
  final String fontName;
  final double fontSize;
  final List<double> bbox;
  final String text;

  FontOutlier({
    required this.page,
    required this.fontName,
    required this.fontSize,
    required this.bbox,
    required this.text,
  });

  factory FontOutlier.fromJson(Map<String, dynamic> json) {
    return FontOutlier(
      page: (json['page'] as num?)?.toInt() ?? 1,
      fontName: json['font_name'] as String? ?? '',
      fontSize: (json['font_size'] as num?)?.toDouble() ?? 0.0,
      bbox: (json['bbox'] as List<dynamic>?)
              ?.map((e) => (e as num).toDouble())
              .toList() ??
          [0.0, 0.0, 0.0, 0.0],
      text: json['text'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'page': page,
        'font_name': fontName,
        'font_size': fontSize,
        'bbox': bbox,
        'text': text,
      };
}

class BalanceAuditRow {
  final int rowIndex;
  final String date;
  final String description;
  final double amount;
  final String transactionType;
  final double previousBalance;
  final double calculatedBalance;
  final double reportedBalance;
  final double discrepancy;
  final bool isMathValid;

  BalanceAuditRow({
    required this.rowIndex,
    required this.date,
    required this.description,
    required this.amount,
    required this.transactionType,
    required this.previousBalance,
    required this.calculatedBalance,
    required this.reportedBalance,
    required this.discrepancy,
    required this.isMathValid,
  });

  factory BalanceAuditRow.fromJson(Map<String, dynamic> json) {
    return BalanceAuditRow(
      rowIndex: (json['row_index'] as num?)?.toInt() ?? 0,
      date: json['date'] as String? ?? '',
      description: json['description'] as String? ?? '',
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      transactionType: json['transaction_type'] as String? ?? 'CREDIT',
      previousBalance: (json['previous_balance'] as num?)?.toDouble() ?? 0.0,
      calculatedBalance:
          (json['calculated_balance'] as num?)?.toDouble() ?? 0.0,
      reportedBalance: (json['reported_balance'] as num?)?.toDouble() ?? 0.0,
      discrepancy: (json['discrepancy'] as num?)?.toDouble() ?? 0.0,
      isMathValid: json['is_math_valid'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'row_index': rowIndex,
        'date': date,
        'description': description,
        'amount': amount,
        'transaction_type': transactionType,
        'previous_balance': previousBalance,
        'calculated_balance': calculatedBalance,
        'reported_balance': reportedBalance,
        'discrepancy': discrepancy,
        'is_math_valid': isMathValid,
      };
}

class ScoreSignal {
  final String signal;
  final double points;
  final String detail;

  ScoreSignal({
    required this.signal,
    required this.points,
    required this.detail,
  });

  factory ScoreSignal.fromJson(Map<String, dynamic> json) {
    return ScoreSignal(
      signal: json['signal'] as String? ?? '',
      points: (json['points'] as num?)?.toDouble() ?? 0.0,
      detail: json['detail'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'signal': signal,
        'points': points,
        'detail': detail,
      };
}

class CircularTransfer {
  final String counterparty;
  final String creditDate;
  final String debitDate;
  final double creditAmount;
  final double debitAmount;
  final int gapDays;
  final String note;

  CircularTransfer({
    required this.counterparty,
    required this.creditDate,
    required this.debitDate,
    required this.creditAmount,
    required this.debitAmount,
    required this.gapDays,
    required this.note,
  });

  factory CircularTransfer.fromJson(Map<String, dynamic> json) {
    return CircularTransfer(
      counterparty: json['counterparty'] as String? ?? '',
      creditDate: json['credit_date'] as String? ?? '',
      debitDate: json['debit_date'] as String? ?? '',
      creditAmount: (json['credit_amount'] as num?)?.toDouble() ?? 0.0,
      debitAmount: (json['debit_amount'] as num?)?.toDouble() ?? 0.0,
      gapDays: (json['gap_days'] as num?)?.toInt() ?? 0,
      note: json['note'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'counterparty': counterparty,
        'credit_date': creditDate,
        'debit_date': debitDate,
        'credit_amount': creditAmount,
        'debit_amount': debitAmount,
        'gap_days': gapDays,
        'note': note,
      };
}

class CashflowAnalysis {
  final List<CircularTransfer> circularTransfers;
  final bool windowDressingDetected;
  final bool salaryReversalDetected;
  final double totalInflow;
  final double totalOutflow;
  final double roundTripVolume;
  final double roundTripRatio;
  final double cashflowRiskScore;
  final String verdict;
  final List<String> reasons;

  CashflowAnalysis({
    required this.circularTransfers,
    required this.windowDressingDetected,
    required this.salaryReversalDetected,
    required this.totalInflow,
    required this.totalOutflow,
    required this.roundTripVolume,
    required this.roundTripRatio,
    required this.cashflowRiskScore,
    required this.verdict,
    required this.reasons,
  });

  factory CashflowAnalysis.fromJson(Map<String, dynamic> json) {
    return CashflowAnalysis(
      circularTransfers: (json['circular_transfers'] as List<dynamic>?)
              ?.map((e) => CircularTransfer.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      windowDressingDetected:
          json['window_dressing_detected'] as bool? ?? false,
      salaryReversalDetected:
          json['salary_reversal_detected'] as bool? ?? false,
      totalInflow: (json['total_inflow'] as num?)?.toDouble() ?? 0.0,
      totalOutflow: (json['total_outflow'] as num?)?.toDouble() ?? 0.0,
      roundTripVolume:
          (json['round_trip_volume'] as num?)?.toDouble() ?? 0.0,
      roundTripRatio:
          (json['round_trip_ratio'] as num?)?.toDouble() ?? 0.0,
      cashflowRiskScore:
          (json['cashflow_risk_score'] as num?)?.toDouble() ?? 0.0,
      verdict: json['verdict'] as String? ?? 'CLEAN',
      reasons: (json['reasons'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
    );
  }

  Map<String, dynamic> toJson() => {
        'circular_transfers': circularTransfers.map((e) => e.toJson()).toList(),
        'window_dressing_detected': windowDressingDetected,
        'salary_reversal_detected': salaryReversalDetected,
        'total_inflow': totalInflow,
        'total_outflow': totalOutflow,
        'round_trip_volume': roundTripVolume,
        'round_trip_ratio': roundTripRatio,
        'cashflow_risk_score': cashflowRiskScore,
        'verdict': verdict,
        'reasons': reasons,
      };
}

class CrossDocConsistency {
  final double matchScore;
  final String status;
  final List<String> comparedSources;
  final List<String> reasons;

  CrossDocConsistency({
    required this.matchScore,
    required this.status,
    required this.comparedSources,
    required this.reasons,
  });

  factory CrossDocConsistency.fromJson(Map<String, dynamic> json) {
    return CrossDocConsistency(
      matchScore: (json['match_score'] as num?)?.toDouble() ?? 0.0,
      status: json['status'] as String? ?? 'INSUFFICIENT_DATA',
      comparedSources: (json['compared_sources'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      reasons: (json['reasons'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
    );
  }

  Map<String, dynamic> toJson() => {
        'match_score': matchScore,
        'status': status,
        'compared_sources': comparedSources,
        'reasons': reasons,
      };
}

class FontDetected {
  final String font;
  final int count;

  FontDetected({
    required this.font,
    required this.count,
  });

  factory FontDetected.fromJson(Map<String, dynamic> json) {
    return FontDetected(
      font: json['font'] as String? ?? 'Unknown',
      count: (json['count'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'font': font,
        'count': count,
      };
}

class ForensicPdfReport {
  final String caseId;
  final String fileName;
  final String sha256;
  final bool tamperingDetected;
  final bool producerCheckPassed;
  final String pdfProducer;
  final List<FontOutlier> fontOutliers;
  final bool mathAuditPassed;
  final List<BalanceAuditRow> balanceRows;
  final List<String> annotatedPages;
  final double riskScore;
  final String? verdict;
  final List<String>? reasons;
  final bool? incrementalEditsDetected;
  final int? eofCount;
  final bool? whiteoutDetected;
  final bool? repeatSubmission;
  final List<String>? matchedCaseIds;
  final String? accountHolderName;
  final CashflowAnalysis? cashflowAnalysis;
  final CrossDocConsistency? crossDocConsistency;
  final Map<String, dynamic>? rawMetadata;
  final List<FontDetected> fontsDetected;
  final int? pageCount;
  final int? parsedRowCount;

  ForensicPdfReport({
    required this.caseId,
    required this.fileName,
    required this.sha256,
    required this.tamperingDetected,
    required this.producerCheckPassed,
    required this.pdfProducer,
    required this.fontOutliers,
    required this.mathAuditPassed,
    required this.balanceRows,
    required this.annotatedPages,
    required this.riskScore,
    this.verdict,
    this.reasons,
    this.incrementalEditsDetected,
    this.eofCount,
    this.whiteoutDetected,
    this.repeatSubmission,
    this.matchedCaseIds,
    this.accountHolderName,
    this.cashflowAnalysis,
    this.crossDocConsistency,
    this.rawMetadata,
    this.fontsDetected = const [],
    this.pageCount,
    this.parsedRowCount,
  });

  factory ForensicPdfReport.fromJson(Map<String, dynamic> json) {
    return ForensicPdfReport(
      caseId: json['case_id'] as String? ?? '',
      fileName: json['file_name'] as String? ?? '',
      sha256: json['sha256'] as String? ?? '',
      tamperingDetected: json['tampering_detected'] as bool? ?? false,
      producerCheckPassed: json['producer_check_passed'] as bool? ?? true,
      pdfProducer: json['pdf_producer'] as String? ?? '',
      fontOutliers: (json['font_outliers'] as List<dynamic>?)
              ?.map((e) => FontOutlier.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      mathAuditPassed: json['math_audit_passed'] as bool? ?? true,
      balanceRows: (json['balance_rows'] as List<dynamic>?)
              ?.map((e) => BalanceAuditRow.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      annotatedPages: (json['annotated_pages'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      riskScore: (json['risk_score'] as num?)?.toDouble() ?? 0.0,
      verdict: json['verdict'] as String?,
      reasons: (json['reasons'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
      incrementalEditsDetected: json['incremental_edits_detected'] as bool?,
      eofCount: (json['eof_count'] as num?)?.toInt(),
      whiteoutDetected: json['whiteout_detected'] as bool?,
      repeatSubmission: json['repeat_submission'] as bool?,
      matchedCaseIds: (json['matched_case_ids'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
      accountHolderName: json['account_holder_name'] as String?,
      cashflowAnalysis: json['cashflow_analysis'] != null
          ? CashflowAnalysis.fromJson(
              json['cashflow_analysis'] as Map<String, dynamic>)
          : null,
      crossDocConsistency: json['cross_doc_consistency'] != null
          ? CrossDocConsistency.fromJson(
              json['cross_doc_consistency'] as Map<String, dynamic>)
          : null,
      rawMetadata: json['raw_metadata'] as Map<String, dynamic>?,
      fontsDetected: (json['fonts_detected'] as List<dynamic>?)
              ?.map((e) => FontDetected.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      pageCount: (json['page_count'] as num?)?.toInt(),
      parsedRowCount: (json['parsed_row_count'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'case_id': caseId,
        'file_name': fileName,
        'sha256': sha256,
        'tampering_detected': tamperingDetected,
        'producer_check_passed': producerCheckPassed,
        'pdf_producer': pdfProducer,
        'font_outliers': fontOutliers.map((e) => e.toJson()).toList(),
        'math_audit_passed': mathAuditPassed,
        'balance_rows': balanceRows.map((e) => e.toJson()).toList(),
        'annotated_pages': annotatedPages,
        'risk_score': riskScore,
        if (verdict != null) 'verdict': verdict,
        if (reasons != null) 'reasons': reasons,
        if (incrementalEditsDetected != null)
          'incremental_edits_detected': incrementalEditsDetected,
        if (eofCount != null) 'eof_count': eofCount,
        if (whiteoutDetected != null) 'whiteout_detected': whiteoutDetected,
        if (repeatSubmission != null) 'repeat_submission': repeatSubmission,
        if (matchedCaseIds != null) 'matched_case_ids': matchedCaseIds,
        if (accountHolderName != null) 'account_holder_name': accountHolderName,
        if (cashflowAnalysis != null)
          'cashflow_analysis': cashflowAnalysis!.toJson(),
        if (crossDocConsistency != null)
          'cross_doc_consistency': crossDocConsistency!.toJson(),
        if (rawMetadata != null) 'raw_metadata': rawMetadata,
        if (fontsDetected.isNotEmpty)
          'fonts_detected': fontsDetected.map((e) => e.toJson()).toList(),
        if (pageCount != null) 'page_count': pageCount,
        if (parsedRowCount != null) 'parsed_row_count': parsedRowCount,
      };
}

class LivenessReport {
  final String caseId;
  final bool passed;
  final bool faceDetected;
  final double reflectionConfidence;
  final List<String> expectedSequence;
  final List<String> detectedSequence;
  final double riskScore;
  final String? verdict;
  final List<String>? reasons;
  final double? moireScore;
  final bool? motionDetected;
  final List<String>? antiSpoofNotes;

  LivenessReport({
    required this.caseId,
    required this.passed,
    required this.faceDetected,
    required this.reflectionConfidence,
    required this.expectedSequence,
    required this.detectedSequence,
    required this.riskScore,
    this.verdict,
    this.reasons,
    this.moireScore,
    this.motionDetected,
    this.antiSpoofNotes,
  });

  factory LivenessReport.fromJson(Map<String, dynamic> json) {
    return LivenessReport(
      caseId: json['case_id'] as String? ?? '',
      passed: json['passed'] as bool? ?? false,
      faceDetected: json['face_detected'] as bool? ?? false,
      reflectionConfidence:
          (json['reflection_confidence'] as num?)?.toDouble() ?? 0.0,
      expectedSequence: (json['expected_sequence'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      detectedSequence: (json['detected_sequence'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      riskScore: (json['risk_score'] as num?)?.toDouble() ?? 0.0,
      verdict: json['verdict'] as String?,
      reasons: (json['reasons'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
      moireScore: (json['moire_score'] as num?)?.toDouble(),
      motionDetected: json['motion_detected'] as bool?,
      antiSpoofNotes: (json['anti_spoof_notes'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'case_id': caseId,
        'passed': passed,
        'face_detected': faceDetected,
        'reflection_confidence': reflectionConfidence,
        'expected_sequence': expectedSequence,
        'detected_sequence': detectedSequence,
        'risk_score': riskScore,
        if (verdict != null) 'verdict': verdict,
        if (reasons != null) 'reasons': reasons,
        if (moireScore != null) 'moire_score': moireScore,
        if (motionDetected != null) 'motion_detected': motionDetected,
        if (antiSpoofNotes != null) 'anti_spoof_notes': antiSpoofNotes,
      };
}

class IdMaskingReport {
  final String caseId;
  final String sha256;
  final bool dpdpCompliant;
  final List<String> maskedAttributes;
  final bool facePreserved;
  final List<String>? softwareFlags;
  final double? elaScore;
  final int? suspiciousBlocksCount;
  final double? dpdpMaskedAreaPct;
  final String? verdict;
  final List<String>? reasons;
  final String? elaHeatmapBase64;
  final bool? repeatSubmission;
  final List<String>? matchedCaseIds;

  IdMaskingReport({
    required this.caseId,
    required this.sha256,
    required this.dpdpCompliant,
    required this.maskedAttributes,
    required this.facePreserved,
    this.softwareFlags,
    this.elaScore,
    this.suspiciousBlocksCount,
    this.dpdpMaskedAreaPct,
    this.verdict,
    this.reasons,
    this.elaHeatmapBase64,
    this.repeatSubmission,
    this.matchedCaseIds,
  });

  factory IdMaskingReport.fromJson(Map<String, dynamic> json) {
    return IdMaskingReport(
      caseId: json['case_id'] as String? ?? '',
      sha256: json['sha256'] as String? ?? '',
      dpdpCompliant: json['dpdp_compliant'] as bool? ?? true,
      maskedAttributes: (json['masked_attributes'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      facePreserved: json['face_preserved'] as bool? ?? true,
      softwareFlags: (json['software_flags'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
      elaScore: (json['ela_score'] as num?)?.toDouble(),
      suspiciousBlocksCount: (json['suspicious_blocks_count'] as num?)?.toInt(),
      dpdpMaskedAreaPct: (json['dpdp_masked_area_pct'] as num?)?.toDouble(),
      verdict: json['verdict'] as String?,
      reasons: (json['reasons'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
      elaHeatmapBase64: json['ela_heatmap_base64'] as String?,
      repeatSubmission: json['repeat_submission'] as bool?,
      matchedCaseIds: (json['matched_case_ids'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'case_id': caseId,
        'sha256': sha256,
        'dpdp_compliant': dpdpCompliant,
        'masked_attributes': maskedAttributes,
        'face_preserved': facePreserved,
        if (softwareFlags != null) 'software_flags': softwareFlags,
        if (elaScore != null) 'ela_score': elaScore,
        if (suspiciousBlocksCount != null)
          'suspicious_blocks_count': suspiciousBlocksCount,
        if (dpdpMaskedAreaPct != null)
          'dpdp_masked_area_pct': dpdpMaskedAreaPct,
        if (verdict != null) 'verdict': verdict,
        if (reasons != null) 'reasons': reasons,
        if (elaHeatmapBase64 != null) 'ela_heatmap_base64': elaHeatmapBase64,
        if (repeatSubmission != null) 'repeat_submission': repeatSubmission,
        if (matchedCaseIds != null) 'matched_case_ids': matchedCaseIds,
      };
}

class TrustTokenHeader {
  final String alg;
  final String typ;

  TrustTokenHeader({required this.alg, required this.typ});

  factory TrustTokenHeader.fromJson(Map<String, dynamic> json) {
    return TrustTokenHeader(
      alg: json['alg'] as String? ?? 'Ed25519',
      typ: json['typ'] as String? ?? 'PROOFRAIL-ATT',
    );
  }

  Map<String, dynamic> toJson() => {
        'alg': alg,
        'typ': typ,
      };
}

class PdfForensicsCheck {
  final CheckStatus status;
  final bool producerMatch;
  final int outliersCount;

  PdfForensicsCheck({
    required this.status,
    required this.producerMatch,
    required this.outliersCount,
  });

  factory PdfForensicsCheck.fromJson(Map<String, dynamic> json) {
    return PdfForensicsCheck(
      status: CheckStatus.fromString(json['status'] as String? ?? 'PASSED'),
      producerMatch: json['producer_match'] as bool? ?? true,
      outliersCount: (json['outliers_count'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'status': status.toApiString(),
        'producer_match': producerMatch,
        'outliers_count': outliersCount,
      };
}

class BalanceAuditCheck {
  final CheckStatus status;
  final int rowsEvaluated;
  final int mathViolations;

  BalanceAuditCheck({
    required this.status,
    required this.rowsEvaluated,
    required this.mathViolations,
  });

  factory BalanceAuditCheck.fromJson(Map<String, dynamic> json) {
    return BalanceAuditCheck(
      status: CheckStatus.fromString(json['status'] as String? ?? 'PASSED'),
      rowsEvaluated: (json['rows_evaluated'] as num?)?.toInt() ?? 0,
      mathViolations: (json['math_violations'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'status': status.toApiString(),
        'rows_evaluated': rowsEvaluated,
        'math_violations': mathViolations,
      };
}

class IdRedactionCheck {
  final CheckStatus status;
  final bool dpdpRedacted;

  IdRedactionCheck({
    required this.status,
    required this.dpdpRedacted,
  });

  factory IdRedactionCheck.fromJson(Map<String, dynamic> json) {
    return IdRedactionCheck(
      status: CheckStatus.fromString(json['status'] as String? ?? 'PASSED'),
      dpdpRedacted: json['dpdp_redacted'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'status': status.toApiString(),
        'dpdp_redacted': dpdpRedacted,
      };
}

class LivenessCheck {
  final CheckStatus status;
  final bool sequenceVerified;
  final double confidence;

  LivenessCheck({
    required this.status,
    required this.sequenceVerified,
    required this.confidence,
  });

  factory LivenessCheck.fromJson(Map<String, dynamic> json) {
    return LivenessCheck(
      status: CheckStatus.fromString(json['status'] as String? ?? 'PASSED'),
      sequenceVerified: json['sequence_verified'] as bool? ?? true,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toJson() => {
        'status': status.toApiString(),
        'sequence_verified': sequenceVerified,
        'confidence': confidence,
      };
}

class TrustTokenChecks {
  final PdfForensicsCheck pdfForensics;
  final BalanceAuditCheck balanceAudit;
  final IdRedactionCheck idRedaction;
  final LivenessCheck liveness;

  TrustTokenChecks({
    required this.pdfForensics,
    required this.balanceAudit,
    required this.idRedaction,
    required this.liveness,
  });

  factory TrustTokenChecks.fromJson(Map<String, dynamic> json) {
    return TrustTokenChecks(
      pdfForensics: PdfForensicsCheck.fromJson(
          json['pdf_forensics'] as Map<String, dynamic>? ?? {}),
      balanceAudit: BalanceAuditCheck.fromJson(
          json['balance_audit'] as Map<String, dynamic>? ?? {}),
      idRedaction: IdRedactionCheck.fromJson(
          json['id_redaction'] as Map<String, dynamic>? ?? {}),
      liveness: LivenessCheck.fromJson(
          json['liveness'] as Map<String, dynamic>? ?? {}),
    );
  }

  Map<String, dynamic> toJson() => {
        'pdf_forensics': pdfForensics.toJson(),
        'balance_audit': balanceAudit.toJson(),
        'id_redaction': idRedaction.toJson(),
        'liveness': liveness.toJson(),
      };
}

class TrustTokenHashes {
  final String pdfSha256;
  final String idCardSha256;
  final String livenessSha256;

  TrustTokenHashes({
    required this.pdfSha256,
    required this.idCardSha256,
    required this.livenessSha256,
  });

  factory TrustTokenHashes.fromJson(Map<String, dynamic> json) {
    return TrustTokenHashes(
      pdfSha256: json['pdf_sha256'] as String? ?? '',
      idCardSha256: json['id_card_sha256'] as String? ?? '',
      livenessSha256: json['liveness_sha256'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'pdf_sha256': pdfSha256,
        'id_card_sha256': idCardSha256,
        'liveness_sha256': livenessSha256,
      };
}

class TrustTokenPayload {
  final String issuer;
  final String caseId;
  final String borrowerId;
  final String issuedAt;
  final RiskVerdict verdict;
  final double compositeScore;
  final TrustTokenChecks checks;
  final TrustTokenHashes dataHashes;
  final List<ScoreSignal> scoreBreakdown;
  final String keyId;
  final String tokenId;
  final String policyId;
  final String? policyName;

  TrustTokenPayload({
    required this.issuer,
    required this.caseId,
    required this.borrowerId,
    required this.issuedAt,
    required this.verdict,
    required this.compositeScore,
    required this.checks,
    required this.dataHashes,
    this.scoreBreakdown = const [],
    this.keyId = 'proofrail-ed25519-v1',
    this.tokenId = '',
    this.policyId = 'balanced_standard',
    this.policyName,
  });

  factory TrustTokenPayload.fromJson(Map<String, dynamic> json) {
    return TrustTokenPayload(
      issuer: json['issuer'] as String? ?? '',
      caseId: json['case_id'] as String? ?? '',
      borrowerId: json['borrower_id'] as String? ?? '',
      issuedAt: json['issued_at'] as String? ?? '',
      verdict: RiskVerdict.fromString(json['verdict'] as String?) ??
          RiskVerdict.allow,
      compositeScore: (json['composite_score'] as num?)?.toDouble() ?? 0.0,
      checks: TrustTokenChecks.fromJson(
          json['checks'] as Map<String, dynamic>? ?? {}),
      dataHashes: TrustTokenHashes.fromJson(
          json['data_hashes'] as Map<String, dynamic>? ?? {}),
      scoreBreakdown: (json['score_breakdown'] as List<dynamic>?)
              ?.map((e) => ScoreSignal.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      keyId: json['key_id'] as String? ?? 'proofrail-ed25519-v1',
      tokenId: json['token_id'] as String? ?? '',
      policyId: json['policy_id'] as String? ?? 'balanced_standard',
      policyName: json['policy_name'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'issuer': issuer,
        'case_id': caseId,
        'borrower_id': borrowerId,
        'issued_at': issuedAt,
        'verdict': verdict.toApiString(),
        'composite_score': compositeScore,
        'checks': checks.toJson(),
        'data_hashes': dataHashes.toJson(),
        'score_breakdown': scoreBreakdown.map((e) => e.toJson()).toList(),
        'key_id': keyId,
        'token_id': tokenId,
        'policy_id': policyId,
        if (policyName != null) 'policy_name': policyName,
      };
}

class TrustToken {
  final TrustTokenHeader header;
  final TrustTokenPayload payload;
  final String signature;
  final String publicKey;
  final String tokenId;
  final String keyId;

  TrustToken({
    required this.header,
    required this.payload,
    required this.signature,
    required this.publicKey,
    this.tokenId = '',
    this.keyId = 'proofrail-ed25519-v1',
  });

  factory TrustToken.fromJson(Map<String, dynamic> json) {
    final payload = TrustTokenPayload.fromJson(
        json['payload'] as Map<String, dynamic>? ?? {});
    return TrustToken(
      header: TrustTokenHeader.fromJson(
          json['header'] as Map<String, dynamic>? ?? {}),
      payload: payload,
      signature: json['signature'] as String? ?? '',
      publicKey: json['public_key'] as String? ?? '',
      tokenId: json['token_id'] as String? ?? payload.tokenId,
      keyId: json['key_id'] as String? ?? payload.keyId,
    );
  }

  Map<String, dynamic> toJson() => {
        'header': header.toJson(),
        'payload': payload.toJson(),
        'signature': signature,
        'public_key': publicKey,
        'token_id': tokenId,
        'key_id': keyId,
      };

  String toFormattedJson() {
    const encoder = JsonEncoder.withIndent('  ');
    return encoder.convert(toJson());
  }
}

class Case {
  final String id;
  final String borrowerId;
  final String borrowerName;
  final double requestedAmount;
  final String createdAt;
  final CaseStatus status;
  final RiskVerdict? verdict;
  final double? compositeScore;
  final LenderDecision? finalDecision;
  final String? decisionReason;
  final String? decisionTimestamp;
  final QrPayload qrPayload;
  final ForensicPdfReport? pdfReport;
  final LivenessReport? livenessReport;
  final IdMaskingReport? idReport;
  final TrustToken? trustToken;
  final List<ScoreSignal> scoreBreakdown;
  final String policyId;
  final String? policyName;
  final CrossDocConsistency? crossDocConsistency;
  final String? lanUrl;
  final String? qrUrl;

  Case({
    required this.id,
    required this.borrowerId,
    required this.borrowerName,
    required this.requestedAmount,
    required this.createdAt,
    required this.status,
    this.verdict,
    this.compositeScore,
    this.finalDecision,
    this.decisionReason,
    this.decisionTimestamp,
    required this.qrPayload,
    this.pdfReport,
    this.livenessReport,
    this.idReport,
    this.trustToken,
    this.scoreBreakdown = const [],
    this.policyId = 'balanced_standard',
    this.policyName,
    this.crossDocConsistency,
    this.lanUrl,
    this.qrUrl,
  });

  factory Case.fromJson(Map<String, dynamic> json) {
    final qr = QrPayload.fromJson(
        json['qr_payload'] as Map<String, dynamic>? ?? {});
    return Case(
      id: json['id'] as String? ?? '',
      borrowerId: json['borrower_id'] as String? ?? '',
      borrowerName: json['borrower_name'] as String? ?? '',
      requestedAmount: (json['requested_amount'] as num?)?.toDouble() ?? 0.0,
      createdAt: json['created_at'] as String? ?? '',
      status: CaseStatus.fromString(json['status'] as String? ?? 'PENDING'),
      verdict: RiskVerdict.fromString(json['verdict'] as String?),
      compositeScore: (json['composite_score'] as num?)?.toDouble(),
      finalDecision:
          LenderDecision.fromString(json['final_decision'] as String?),
      decisionReason: json['decision_reason'] as String?,
      decisionTimestamp: json['decision_timestamp'] as String?,
      qrPayload: qr,
      pdfReport: json['pdf_report'] != null
          ? ForensicPdfReport.fromJson(
              json['pdf_report'] as Map<String, dynamic>)
          : null,
      livenessReport: json['liveness_report'] != null
          ? LivenessReport.fromJson(
              json['liveness_report'] as Map<String, dynamic>)
          : null,
      idReport: json['id_report'] != null
          ? IdMaskingReport.fromJson(json['id_report'] as Map<String, dynamic>)
          : null,
      trustToken: json['trust_token'] != null
          ? TrustToken.fromJson(json['trust_token'] as Map<String, dynamic>)
          : null,
      scoreBreakdown: (json['score_breakdown'] as List<dynamic>?)
              ?.map((e) => ScoreSignal.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      policyId: json['policy_id'] as String? ?? 'balanced_standard',
      policyName: json['policy_name'] as String?,
      crossDocConsistency: json['cross_doc_consistency'] != null
          ? CrossDocConsistency.fromJson(
              json['cross_doc_consistency'] as Map<String, dynamic>)
          : null,
      lanUrl: json['lan_url'] as String? ?? qr.lanUrl,
      qrUrl: json['qr_url'] as String? ?? qr.qrUrl,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'borrower_id': borrowerId,
        'borrower_name': borrowerName,
        'requested_amount': requestedAmount,
        'created_at': createdAt,
        'status': status.toApiString(),
        if (verdict != null) 'verdict': verdict!.toApiString(),
        if (compositeScore != null) 'composite_score': compositeScore,
        if (finalDecision != null)
          'final_decision': finalDecision!.toApiString(),
        if (decisionReason != null) 'decision_reason': decisionReason,
        if (decisionTimestamp != null)
          'decision_timestamp': decisionTimestamp,
        'qr_payload': qrPayload.toJson(),
        if (pdfReport != null) 'pdf_report': pdfReport!.toJson(),
        if (livenessReport != null) 'liveness_report': livenessReport!.toJson(),
        if (idReport != null) 'id_report': idReport!.toJson(),
        if (trustToken != null) 'trust_token': trustToken!.toJson(),
        if (scoreBreakdown.isNotEmpty)
          'score_breakdown': scoreBreakdown.map((e) => e.toJson()).toList(),
        'policy_id': policyId,
        if (policyName != null) 'policy_name': policyName,
        if (crossDocConsistency != null)
          'cross_doc_consistency': crossDocConsistency!.toJson(),
        if (lanUrl != null) 'lan_url': lanUrl,
        if (qrUrl != null) 'qr_url': qrUrl,
      };

  Case copyWith({
    String? id,
    String? borrowerId,
    String? borrowerName,
    double? requestedAmount,
    String? createdAt,
    CaseStatus? status,
    RiskVerdict? verdict,
    double? compositeScore,
    LenderDecision? finalDecision,
    String? decisionReason,
    String? decisionTimestamp,
    QrPayload? qrPayload,
    ForensicPdfReport? pdfReport,
    LivenessReport? livenessReport,
    IdMaskingReport? idReport,
    TrustToken? trustToken,
    List<ScoreSignal>? scoreBreakdown,
    String? policyId,
    String? policyName,
    CrossDocConsistency? crossDocConsistency,
    String? lanUrl,
    String? qrUrl,
  }) {
    return Case(
      id: id ?? this.id,
      borrowerId: borrowerId ?? this.borrowerId,
      borrowerName: borrowerName ?? this.borrowerName,
      requestedAmount: requestedAmount ?? this.requestedAmount,
      createdAt: createdAt ?? this.createdAt,
      status: status ?? this.status,
      verdict: verdict ?? this.verdict,
      compositeScore: compositeScore ?? this.compositeScore,
      finalDecision: finalDecision ?? this.finalDecision,
      decisionReason: decisionReason ?? this.decisionReason,
      decisionTimestamp: decisionTimestamp ?? this.decisionTimestamp,
      qrPayload: qrPayload ?? this.qrPayload,
      pdfReport: pdfReport ?? this.pdfReport,
      livenessReport: livenessReport ?? this.livenessReport,
      idReport: idReport ?? this.idReport,
      trustToken: trustToken ?? this.trustToken,
      scoreBreakdown: scoreBreakdown ?? this.scoreBreakdown,
      policyId: policyId ?? this.policyId,
      policyName: policyName ?? this.policyName,
      crossDocConsistency: crossDocConsistency ?? this.crossDocConsistency,
      lanUrl: lanUrl ?? this.lanUrl,
      qrUrl: qrUrl ?? this.qrUrl,
    );
  }
}

class VerifyTrustTokenResponse {
  final bool isValid;
  final String issuer;
  final String caseId;
  final RiskVerdict verdict;
  final String signedAt;
  final String verificationNotes;
  final String? keyId;
  final String? tokenId;
  final String? policyId;
  final bool revoked;
  final String? revocationReason;
  final String? revokedAt;

  VerifyTrustTokenResponse({
    required this.isValid,
    required this.issuer,
    required this.caseId,
    required this.verdict,
    required this.signedAt,
    required this.verificationNotes,
    this.keyId,
    this.tokenId,
    this.policyId,
    this.revoked = false,
    this.revocationReason,
    this.revokedAt,
  });

  factory VerifyTrustTokenResponse.fromJson(Map<String, dynamic> json) {
    return VerifyTrustTokenResponse(
      isValid: (json['is_valid'] ?? json['valid'] ?? false) as bool,
      issuer: json['issuer'] as String? ?? '',
      caseId: json['case_id'] as String? ?? '',
      verdict: RiskVerdict.fromString(json['verdict'] as String?) ??
          RiskVerdict.allow,
      signedAt: json['signed_at'] as String? ?? '',
      verificationNotes: json['verification_notes'] as String? ?? '',
      keyId: json['key_id'] as String?,
      tokenId: json['token_id'] as String?,
      policyId: json['policy_id'] as String?,
      revoked: json['revoked'] as bool? ?? false,
      revocationReason: json['revocation_reason'] as String?,
      revokedAt: json['revoked_at'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'valid': isValid,
        'issuer': issuer,
        'case_id': caseId,
        'verdict': verdict.toApiString(),
        'signed_at': signedAt,
        'verification_notes': verificationNotes,
        if (keyId != null) 'key_id': keyId,
        if (tokenId != null) 'token_id': tokenId,
        if (policyId != null) 'policy_id': policyId,
        'revoked': revoked,
        if (revocationReason != null) 'revocation_reason': revocationReason,
        if (revokedAt != null) 'revoked_at': revokedAt,
      };
}

class WebSocketMessage {
  final WebSocketEventType event;
  final String caseId;
  final String timestamp;
  final Map<String, dynamic> payload;

  WebSocketMessage({
    required this.event,
    required this.caseId,
    required this.timestamp,
    required this.payload,
  });

  factory WebSocketMessage.fromJson(Map<String, dynamic> json) {
    return WebSocketMessage(
      event: WebSocketEventType.fromString(json['event'] as String? ?? ''),
      caseId: json['case_id'] as String? ?? '',
      timestamp: json['timestamp'] as String? ?? '',
      payload: (json['payload'] as Map<String, dynamic>?) ?? {},
    );
  }
}
