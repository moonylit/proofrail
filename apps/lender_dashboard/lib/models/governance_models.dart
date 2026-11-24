import 'case_models.dart';

class AuditLedgerEntry {
  final int sequence;
  final String timestamp;
  final String eventType;
  final String caseId;
  final String payloadHash;
  final String prevHash;
  final String entryHash;
  final Map<String, dynamic> metadata;

  AuditLedgerEntry({
    required this.sequence,
    required this.timestamp,
    required this.eventType,
    required this.caseId,
    required this.payloadHash,
    required this.prevHash,
    required this.entryHash,
    required this.metadata,
  });

  factory AuditLedgerEntry.fromJson(Map<String, dynamic> json) {
    return AuditLedgerEntry(
      sequence: (json['sequence'] as num?)?.toInt() ?? 0,
      timestamp: json['timestamp'] as String? ?? '',
      eventType: json['event_type'] as String? ?? '',
      caseId: json['case_id'] as String? ?? '',
      payloadHash: json['payload_hash'] as String? ?? '',
      prevHash: json['prev_hash'] as String? ?? '',
      entryHash: json['entry_hash'] as String? ?? '',
      metadata: (json['metadata'] as Map<String, dynamic>?) ?? {},
    );
  }

  Map<String, dynamic> toJson() => {
        'sequence': sequence,
        'timestamp': timestamp,
        'event_type': eventType,
        'case_id': caseId,
        'payload_hash': payloadHash,
        'prev_hash': prevHash,
        'entry_hash': entryHash,
        'metadata': metadata,
      };
}

class ChainVerificationResult {
  final bool valid;
  final int totalEntries;
  final String latestHash;
  final String genesisHash;
  final String verifiedAt;

  ChainVerificationResult({
    required this.valid,
    required this.totalEntries,
    required this.latestHash,
    required this.genesisHash,
    required this.verifiedAt,
  });

  factory ChainVerificationResult.fromJson(Map<String, dynamic> json) {
    return ChainVerificationResult(
      valid: json['valid'] as bool? ?? false,
      totalEntries: (json['total_entries'] as num?)?.toInt() ?? 0,
      latestHash: json['latest_hash'] as String? ?? '',
      genesisHash: json['genesis_hash'] as String? ?? '',
      verifiedAt: json['verified_at'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'valid': valid,
        'total_entries': totalEntries,
        'latest_hash': latestHash,
        'genesis_hash': genesisHash,
        'verified_at': verifiedAt,
      };
}

class CaseAuditResponse {
  final String caseId;
  final bool chainValid;
  final int totalEntries;
  final List<AuditLedgerEntry> entries;

  CaseAuditResponse({
    required this.caseId,
    this.chainValid = true,
    required this.totalEntries,
    required this.entries,
  });

  factory CaseAuditResponse.fromJson(Map<String, dynamic> json) {
    return CaseAuditResponse(
      caseId: json['case_id'] as String? ?? '',
      chainValid: (json['chain_valid'] ?? true) as bool,
      totalEntries: (json['total_entries'] as num?)?.toInt() ?? 0,
      entries: (json['entries'] as List<dynamic>?)
              ?.map((e) => AuditLedgerEntry.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }

  Map<String, dynamic> toJson() => {
        'case_id': caseId,
        'chain_valid': chainValid,
        'total_entries': totalEntries,
        'entries': entries.map((e) => e.toJson()).toList(),
      };
}

class RevocationRecord {
  final String tokenId;
  final String caseId;
  final String reason;
  final String revokedAt;
  final String revokedBy;

  RevocationRecord({
    required this.tokenId,
    required this.caseId,
    required this.reason,
    required this.revokedAt,
    required this.revokedBy,
  });

  factory RevocationRecord.fromJson(Map<String, dynamic> json) {
    return RevocationRecord(
      tokenId: json['token_id'] as String? ?? '',
      caseId: json['case_id'] as String? ?? '',
      reason: json['reason'] as String? ?? '',
      revokedAt: json['revoked_at'] as String? ?? '',
      revokedBy: json['revoked_by'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'token_id': tokenId,
        'case_id': caseId,
        'reason': reason,
        'revoked_at': revokedAt,
        'revoked_by': revokedBy,
      };
}

class RevokeTokenResponse {
  final bool success;
  final String tokenId;
  final String caseId;
  final String reason;
  final String revokedAt;

  RevokeTokenResponse({
    required this.success,
    required this.tokenId,
    required this.caseId,
    required this.reason,
    required this.revokedAt,
  });

  factory RevokeTokenResponse.fromJson(Map<String, dynamic> json) {
    return RevokeTokenResponse(
      success: json['success'] as bool? ?? false,
      tokenId: json['token_id'] as String? ?? '',
      caseId: json['case_id'] as String? ?? '',
      reason: json['reason'] as String? ?? '',
      revokedAt: json['revoked_at'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'success': success,
        'token_id': tokenId,
        'case_id': caseId,
        'reason': reason,
        'revoked_at': revokedAt,
      };
}

class PolicyRules {
  final double mathViolationPenalty;
  final double fontOutlierPenaltyPerUnit;
  final int fontOutlierThreshold;
  final double whiteoutPenalty;
  final double incrementalEditPenalty;
  final double repeatSubmissionPenalty;
  final double circularCashflowPenalty;
  final double identityMismatchPenalty;
  final double identityPartialPenalty;
  final double elaAnomalyPenalty;
  final double livenessFailedPenalty;
  final double moirePenalty;
  final double staticFacePenalty;
  final double dpdpNoncompliantPenalty;
  final double minPassScore;
  final double reviewThreshold;

  PolicyRules({
    required this.mathViolationPenalty,
    required this.fontOutlierPenaltyPerUnit,
    required this.fontOutlierThreshold,
    required this.whiteoutPenalty,
    required this.incrementalEditPenalty,
    required this.repeatSubmissionPenalty,
    required this.circularCashflowPenalty,
    required this.identityMismatchPenalty,
    required this.identityPartialPenalty,
    required this.elaAnomalyPenalty,
    required this.livenessFailedPenalty,
    required this.moirePenalty,
    required this.staticFacePenalty,
    required this.dpdpNoncompliantPenalty,
    required this.minPassScore,
    required this.reviewThreshold,
  });

  factory PolicyRules.fromJson(Map<String, dynamic> json) {
    return PolicyRules(
      mathViolationPenalty:
          (json['math_violation_penalty'] as num?)?.toDouble() ?? 35.0,
      fontOutlierPenaltyPerUnit:
          (json['font_outlier_penalty_per_unit'] as num?)?.toDouble() ?? 5.0,
      fontOutlierThreshold:
          (json['font_outlier_threshold'] as num?)?.toInt() ?? 3,
      whiteoutPenalty: (json['whiteout_penalty'] as num?)?.toDouble() ?? 30.0,
      incrementalEditPenalty:
          (json['incremental_edit_penalty'] as num?)?.toDouble() ?? 25.0,
      repeatSubmissionPenalty:
          (json['repeat_submission_penalty'] as num?)?.toDouble() ?? 40.0,
      circularCashflowPenalty:
          (json['circular_cashflow_penalty'] as num?)?.toDouble() ?? 30.0,
      identityMismatchPenalty:
          (json['identity_mismatch_penalty'] as num?)?.toDouble() ?? 35.0,
      identityPartialPenalty:
          (json['identity_partial_penalty'] as num?)?.toDouble() ?? 15.0,
      elaAnomalyPenalty:
          (json['ela_anomaly_penalty'] as num?)?.toDouble() ?? 25.0,
      livenessFailedPenalty:
          (json['liveness_failed_penalty'] as num?)?.toDouble() ?? 40.0,
      moirePenalty: (json['moire_penalty'] as num?)?.toDouble() ?? 20.0,
      staticFacePenalty:
          (json['static_face_penalty'] as num?)?.toDouble() ?? 25.0,
      dpdpNoncompliantPenalty:
          (json['dpdp_noncompliant_penalty'] as num?)?.toDouble() ?? 20.0,
      minPassScore: (json['min_pass_score'] as num?)?.toDouble() ?? 70.0,
      reviewThreshold: (json['review_threshold'] as num?)?.toDouble() ?? 50.0,
    );
  }

  Map<String, dynamic> toJson() => {
        'math_violation_penalty': mathViolationPenalty,
        'font_outlier_penalty_per_unit': fontOutlierPenaltyPerUnit,
        'font_outlier_threshold': fontOutlierThreshold,
        'whiteout_penalty': whiteoutPenalty,
        'incremental_edit_penalty': incrementalEditPenalty,
        'repeat_submission_penalty': repeatSubmissionPenalty,
        'circular_cashflow_penalty': circularCashflowPenalty,
        'identity_mismatch_penalty': identityMismatchPenalty,
        'identity_partial_penalty': identityPartialPenalty,
        'ela_anomaly_penalty': elaAnomalyPenalty,
        'liveness_failed_penalty': livenessFailedPenalty,
        'moire_penalty': moirePenalty,
        'static_face_penalty': staticFacePenalty,
        'dpdp_noncompliant_penalty': dpdpNoncompliantPenalty,
        'min_pass_score': minPassScore,
        'review_threshold': reviewThreshold,
      };
}

class UnderwritingPolicy {
  final String id;
  final String name;
  final String description;
  final bool isActive;
  final PolicyRules rules;

  UnderwritingPolicy({
    required this.id,
    required this.name,
    required this.description,
    required this.isActive,
    required this.rules,
  });

  factory UnderwritingPolicy.fromJson(Map<String, dynamic> json) {
    return UnderwritingPolicy(
      id: (json['policy_id'] ?? json['id'] ?? '') as String,
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      isActive: (json['is_active'] ?? false) as bool,
      rules: PolicyRules.fromJson(json['rules'] as Map<String, dynamic>? ?? {}),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'policy_id': id,
        'name': name,
        'description': description,
        'is_active': isActive,
        'rules': rules.toJson(),
      };
}

class ListPoliciesResponse {
  final String activePolicyId;
  final List<UnderwritingPolicy> policies;
  final int total;

  ListPoliciesResponse({
    required this.activePolicyId,
    required this.policies,
    required this.total,
  });

  factory ListPoliciesResponse.fromJson(Map<String, dynamic> json) {
    final rawPolicies = (json['policies'] as List<dynamic>?) ?? [];
    return ListPoliciesResponse(
      activePolicyId: json['active_policy_id'] as String? ?? '',
      policies: rawPolicies
          .map((e) => UnderwritingPolicy.fromJson(e as Map<String, dynamic>))
          .toList(),
      total: (json['total'] as num?)?.toInt() ?? rawPolicies.length,
    );
  }
}

class RescoreCaseResponse {
  final bool success;
  final String caseId;
  final String policyId;
  final String policyName;
  final RiskVerdict oldVerdict;
  final RiskVerdict newVerdict;
  final double oldScore;
  final double newScore;
  final List<ScoreSignal> scoreBreakdown;
  final TrustToken? trustToken;

  RescoreCaseResponse({
    required this.success,
    required this.caseId,
    required this.policyId,
    required this.policyName,
    required this.oldVerdict,
    required this.newVerdict,
    required this.oldScore,
    required this.newScore,
    required this.scoreBreakdown,
    this.trustToken,
  });

  factory RescoreCaseResponse.fromJson(Map<String, dynamic> json) {
    return RescoreCaseResponse(
      success: json['success'] as bool? ?? false,
      caseId: json['case_id'] as String? ?? '',
      policyId: json['policy_id'] as String? ?? '',
      policyName: json['policy_name'] as String? ?? '',
      oldVerdict: RiskVerdict.fromString(json['old_verdict'] as String?) ??
          RiskVerdict.allow,
      newVerdict: RiskVerdict.fromString(json['new_verdict'] as String?) ??
          RiskVerdict.allow,
      oldScore: (json['old_score'] as num?)?.toDouble() ?? 0.0,
      newScore: (json['new_score'] as num?)?.toDouble() ?? 0.0,
      scoreBreakdown: (json['score_breakdown'] as List<dynamic>?)
              ?.map((e) => ScoreSignal.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      trustToken: json['trust_token'] != null
          ? TrustToken.fromJson(json['trust_token'] as Map<String, dynamic>)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'success': success,
        'case_id': caseId,
        'policy_id': policyId,
        'policy_name': policyName,
        'old_verdict': oldVerdict.toApiString(),
        'new_verdict': newVerdict.toApiString(),
        'old_score': oldScore,
        'new_score': newScore,
        'score_breakdown': scoreBreakdown.map((e) => e.toJson()).toList(),
        if (trustToken != null) 'trust_token': trustToken!.toJson(),
      };
}

class WebhookEndpoint {
  final String id;
  final String url;
  final List<String> events;
  final bool active;
  final String createdAt;
  final String? secret;
  final String? maskedSecret;

  WebhookEndpoint({
    required this.id,
    required this.url,
    required this.events,
    required this.active,
    required this.createdAt,
    this.secret,
    this.maskedSecret,
  });

  factory WebhookEndpoint.fromJson(Map<String, dynamic> json) {
    return WebhookEndpoint(
      id: (json['webhook_id'] ?? json['id'] ?? '') as String,
      url: json['url'] as String? ?? '',
      events: (json['events'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      active: json['active'] as bool? ?? true,
      createdAt: json['created_at'] as String? ?? '',
      secret: json['secret'] as String?,
      maskedSecret: json['masked_secret'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'webhook_id': id,
        'url': url,
        'events': events,
        'active': active,
        'created_at': createdAt,
        if (secret != null) 'secret': secret,
        if (maskedSecret != null) 'masked_secret': maskedSecret,
      };
}

class WebhookDelivery {
  final String id;
  final String endpointId;
  final String event;
  final String caseId;
  final int responseCode;
  final bool success;
  final String signatureHeader;
  final String deliveredAt;
  final int durationMs;
  final String? error;

  WebhookDelivery({
    required this.id,
    required this.endpointId,
    required this.event,
    required this.caseId,
    required this.responseCode,
    required this.success,
    required this.signatureHeader,
    required this.deliveredAt,
    required this.durationMs,
    this.error,
  });

  factory WebhookDelivery.fromJson(Map<String, dynamic> json) {
    return WebhookDelivery(
      id: (json['delivery_id'] ?? json['id'] ?? '') as String,
      endpointId: (json['webhook_id'] ?? json['endpoint_id'] ?? '') as String,
      event: json['event'] as String? ?? '',
      caseId: json['case_id'] as String? ?? '',
      responseCode: (json['response_code'] as num?)?.toInt() ?? 0,
      success: json['success'] as bool? ?? false,
      signatureHeader: json['signature_header'] as String? ?? '',
      deliveredAt: json['delivered_at'] as String? ?? '',
      durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
      error: json['error'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'delivery_id': id,
        'endpoint_id': endpointId,
        'webhook_id': endpointId,
        'event': event,
        'case_id': caseId,
        'response_code': responseCode,
        'success': success,
        'signature_header': signatureHeader,
        'delivered_at': deliveredAt,
        'duration_ms': durationMs,
        if (error != null) 'error': error,
      };
}

class JwkKey {
  final String kty;
  final String crv;
  final String x;
  final String kid;
  final String keyUse;
  final String alg;

  JwkKey({
    required this.kty,
    required this.crv,
    required this.x,
    required this.kid,
    required this.keyUse,
    required this.alg,
  });

  factory JwkKey.fromJson(Map<String, dynamic> json) {
    return JwkKey(
      kty: json['kty'] as String? ?? 'OKP',
      crv: json['crv'] as String? ?? 'Ed25519',
      x: json['x'] as String? ?? '',
      kid: json['kid'] as String? ?? '',
      keyUse: (json['use'] ?? json['key_use'] ?? 'sig') as String,
      alg: json['alg'] as String? ?? 'EdDSA',
    );
  }

  Map<String, dynamic> toJson() => {
        'kty': kty,
        'crv': crv,
        'x': x,
        'kid': kid,
        'use': keyUse,
        'alg': alg,
      };
}

class JwksResponse {
  final List<JwkKey> keys;

  JwksResponse({required this.keys});

  factory JwksResponse.fromJson(Map<String, dynamic> json) {
    return JwksResponse(
      keys: (json['keys'] as List<dynamic>?)
              ?.map((e) => JwkKey.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }

  Map<String, dynamic> toJson() => {
        'keys': keys.map((e) => e.toJson()).toList(),
      };
}
