import 'dart:convert';
import 'case_models.dart';

class AuditLedgerEntry {
  final int sequence;
  final String timestamp;
  final String eventType;
  final String caseId;
  final String actor;
  final String payloadHash;
  final String prevHash;
  final String entryHash;
  final Map<String, dynamic> metadata;

  AuditLedgerEntry({
    required this.sequence,
    required this.timestamp,
    required this.eventType,
    required this.caseId,
    this.actor = 'system',
    required this.payloadHash,
    required this.prevHash,
    required this.entryHash,
    required this.metadata,
  });

  factory AuditLedgerEntry.fromJson(Map<String, dynamic> json) {
    final rawMeta = json['metadata'] ?? json['payload'];
    Map<String, dynamic> metaMap = {};
    if (rawMeta is Map<String, dynamic>) {
      metaMap = rawMeta;
    } else if (rawMeta is Map) {
      metaMap = Map<String, dynamic>.from(rawMeta);
    }

    return AuditLedgerEntry(
      sequence: ((json['seq_id'] ?? json['sequence']) as num?)?.toInt() ?? 0,
      timestamp: (json['created_at'] ?? json['timestamp'] ?? '') as String,
      eventType: json['event_type'] as String? ?? '',
      caseId: json['case_id'] as String? ?? '',
      actor: json['actor'] as String? ?? 'system',
      payloadHash: json['payload_hash'] as String? ?? '',
      prevHash: json['prev_hash'] as String? ?? '',
      entryHash: json['entry_hash'] as String? ?? '',
      metadata: metaMap,
    );
  }

  Map<String, dynamic> toJson() => {
        'sequence': sequence,
        'seq_id': sequence,
        'timestamp': timestamp,
        'created_at': timestamp,
        'event_type': eventType,
        'case_id': caseId,
        'actor': actor,
        'payload_hash': payloadHash,
        'prev_hash': prevHash,
        'entry_hash': entryHash,
        'metadata': metadata,
      };
}

class ChainVerificationResult {
  final bool valid;
  final int totalEntries;
  final String headHash;
  final String genesisHash;
  final int? brokenAtSeq;
  final String? reason;
  final String verifiedAt;

  String get latestHash => headHash;

  ChainVerificationResult({
    required this.valid,
    required this.totalEntries,
    String? headHash,
    String? latestHash,
    this.genesisHash = 'GENESIS',
    this.brokenAtSeq,
    this.reason,
    required this.verifiedAt,
  }) : headHash = headHash ?? latestHash ?? '';

  factory ChainVerificationResult.fromJson(Map<String, dynamic> json) {
    final head = (json['head_hash'] ?? json['latest_hash'] ?? '') as String;
    final genesisRaw = json['genesis_hash'] as String?;
    final verifiedRaw = (json['checked_at'] ?? json['verified_at']) as String?;

    return ChainVerificationResult(
      valid: json['valid'] as bool? ?? false,
      totalEntries: (json['total_entries'] as num?)?.toInt() ?? 0,
      headHash: head,
      genesisHash: (genesisRaw != null && genesisRaw.isNotEmpty) ? genesisRaw : 'GENESIS',
      brokenAtSeq: (json['broken_at_seq'] as num?)?.toInt(),
      reason: json['reason'] as String?,
      verifiedAt: (verifiedRaw != null && verifiedRaw.isNotEmpty)
          ? verifiedRaw
          : DateTime.now().toUtc().toIso8601String(),
    );
  }

  Map<String, dynamic> toJson() => {
        'valid': valid,
        'total_entries': totalEntries,
        'head_hash': headHash,
        'latest_hash': headHash,
        'genesis_hash': genesisHash,
        if (brokenAtSeq != null) 'broken_at_seq': brokenAtSeq,
        if (reason != null) 'reason': reason,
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
  final double flagThreshold;
  final double blockThreshold;
  final double weightMathFailure;
  final double weightFontOutlier;
  final double weightMetadataTamper;
  final double weightWhiteoutOrIncremental;
  final double weightIdElaTamper;
  final double weightIdElaSuspicious;
  final double weightLivenessSpoof;
  final double weightDuplicateHash;
  final double weightCircularFraud;
  final double weightCircularSuspicious;
  final double weightIdentityMismatch;
  final double weightIdentityPartialMismatch;
  final bool hardBlockOnMathFailure;
  final bool hardBlockOnSpoof;
  final bool hardBlockOnIdentityMismatch;

  // Backward-compatible getters for existing tests & widgets
  double get minPassScore => blockThreshold;
  double get reviewThreshold => flagThreshold;
  double get mathViolationPenalty => weightMathFailure;
  double get whiteoutPenalty => weightWhiteoutOrIncremental;
  double get incrementalEditPenalty => weightWhiteoutOrIncremental;
  double get repeatSubmissionPenalty => weightDuplicateHash;
  double get circularCashflowPenalty => weightCircularFraud;
  double get identityMismatchPenalty => weightIdentityMismatch;
  double get identityPartialPenalty => weightIdentityPartialMismatch;
  double get elaAnomalyPenalty => weightIdElaTamper;
  double get livenessFailedPenalty => weightLivenessSpoof;
  double get moirePenalty => weightLivenessSpoof;

  PolicyRules({
    required this.flagThreshold,
    required this.blockThreshold,
    required this.weightMathFailure,
    required this.weightFontOutlier,
    required this.weightMetadataTamper,
    required this.weightWhiteoutOrIncremental,
    required this.weightIdElaTamper,
    required this.weightIdElaSuspicious,
    required this.weightLivenessSpoof,
    required this.weightDuplicateHash,
    required this.weightCircularFraud,
    required this.weightCircularSuspicious,
    required this.weightIdentityMismatch,
    required this.weightIdentityPartialMismatch,
    this.hardBlockOnMathFailure = true,
    this.hardBlockOnSpoof = true,
    this.hardBlockOnIdentityMismatch = true,
  });

  factory PolicyRules.fromJson(Map<String, dynamic> json) {
    double numOr(List<String> keys, double fallback) {
      for (final k in keys) {
        final v = json[k];
        if (v is num) return v.toDouble();
      }
      return fallback;
    }

    return PolicyRules(
      flagThreshold: numOr(['flag_threshold', 'review_threshold'], 25.0),
      blockThreshold: numOr(['block_threshold', 'min_pass_score'], 70.0),
      weightMathFailure: numOr(['weight_math_failure', 'math_violation_penalty'], 40.0),
      weightFontOutlier: numOr(['weight_font_outlier'], 25.0),
      weightMetadataTamper: numOr(['weight_metadata_tamper'], 20.0),
      weightWhiteoutOrIncremental: numOr(
        ['weight_whiteout_or_incremental', 'whiteout_penalty', 'incremental_edit_penalty'],
        45.0,
      ),
      weightIdElaTamper: numOr(['weight_id_ela_tamper', 'ela_anomaly_penalty'], 50.0),
      weightIdElaSuspicious: numOr(['weight_id_ela_suspicious'], 25.0),
      weightLivenessSpoof: numOr(['weight_liveness_spoof', 'liveness_failed_penalty'], 50.0),
      weightDuplicateHash: numOr(['weight_duplicate_hash', 'repeat_submission_penalty'], 60.0),
      weightCircularFraud: numOr(['weight_circular_fraud', 'circular_cashflow_penalty'], 45.0),
      weightCircularSuspicious: numOr(['weight_circular_suspicious'], 25.0),
      weightIdentityMismatch: numOr(['weight_identity_mismatch', 'identity_mismatch_penalty'], 55.0),
      weightIdentityPartialMismatch: numOr(
        ['weight_identity_partial_mismatch', 'identity_partial_penalty'],
        20.0,
      ),
      hardBlockOnMathFailure: (json['hard_block_on_math_failure'] as bool?) ?? true,
      hardBlockOnSpoof: (json['hard_block_on_spoof'] as bool?) ?? true,
      hardBlockOnIdentityMismatch: (json['hard_block_on_identity_mismatch'] as bool?) ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'flag_threshold': flagThreshold,
        'block_threshold': blockThreshold,
        'weight_math_failure': weightMathFailure,
        'weight_font_outlier': weightFontOutlier,
        'weight_metadata_tamper': weightMetadataTamper,
        'weight_whiteout_or_incremental': weightWhiteoutOrIncremental,
        'weight_id_ela_tamper': weightIdElaTamper,
        'weight_id_ela_suspicious': weightIdElaSuspicious,
        'weight_liveness_spoof': weightLivenessSpoof,
        'weight_duplicate_hash': weightDuplicateHash,
        'weight_circular_fraud': weightCircularFraud,
        'weight_circular_suspicious': weightCircularSuspicious,
        'weight_identity_mismatch': weightIdentityMismatch,
        'weight_identity_partial_mismatch': weightIdentityPartialMismatch,
        'hard_block_on_math_failure': hardBlockOnMathFailure,
        'hard_block_on_spoof': hardBlockOnSpoof,
        'hard_block_on_identity_mismatch': hardBlockOnIdentityMismatch,
      };
}

class UnderwritingPolicy {
  final String id;
  final String name;
  final String description;
  final bool isActive;
  final PolicyRules rules;
  final String updatedAt;

  UnderwritingPolicy({
    required this.id,
    required this.name,
    required this.description,
    required this.isActive,
    required this.rules,
    this.updatedAt = '',
  });

  factory UnderwritingPolicy.fromJson(Map<String, dynamic> json) {
    final rawRules = json['rules'] ?? json['rules_json'];
    Map<String, dynamic> rulesMap = {};
    if (rawRules is Map<String, dynamic>) {
      rulesMap = rawRules;
    } else if (rawRules is Map) {
      rulesMap = Map<String, dynamic>.from(rawRules);
    } else if (rawRules is String && rawRules.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawRules);
        if (decoded is Map) {
          rulesMap = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }

    return UnderwritingPolicy(
      id: (json['policy_id'] ?? json['id'] ?? '') as String,
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      isActive: (json['is_active'] ?? false) as bool,
      rules: PolicyRules.fromJson(rulesMap),
      updatedAt: json['updated_at'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'policy_id': id,
        'name': name,
        'description': description,
        'is_active': isActive,
        'rules': rules.toJson(),
        if (updatedAt.isNotEmpty) 'updated_at': updatedAt,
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
      success: json['success'] as bool? ?? true,
      caseId: json['case_id'] as String? ?? '',
      policyId: json['policy_id'] as String? ?? '',
      policyName: json['policy_name'] as String? ?? '',
      oldVerdict: RiskVerdict.fromString(
              (json['previous_verdict'] ?? json['old_verdict']) as String?) ??
          RiskVerdict.allow,
      newVerdict: RiskVerdict.fromString(json['new_verdict'] as String?) ??
          RiskVerdict.allow,
      oldScore: ((json['previous_score'] ?? json['old_score']) as num?)?.toDouble() ?? 0.0,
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
      maskedSecret: (json['secret_preview'] ?? json['masked_secret']) as String?,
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
    final statusStr = json['status'] as String?;
    return WebhookDelivery(
      id: (json['delivery_id'] ?? json['id'] ?? '') as String,
      endpointId: (json['webhook_id'] ?? json['endpoint_id'] ?? '') as String,
      event: (json['event_type'] ?? json['event'] ?? '') as String,
      caseId: (json['case_id'] as String?) ?? '',
      responseCode: ((json['http_status'] ?? json['response_code']) as num?)?.toInt() ?? 0,
      success: json['success'] as bool? ?? (statusStr == 'DELIVERED'),
      signatureHeader: (json['signature'] ?? json['signature_header'] ?? '') as String,
      deliveredAt: (json['created_at'] ?? json['delivered_at'] ?? '') as String,
      durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
      error: (json['error_message'] ?? json['error']) as String?,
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
