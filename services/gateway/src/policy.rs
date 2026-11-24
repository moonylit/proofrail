use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PolicyRules {
    pub flag_threshold: f64,
    pub block_threshold: f64,
    pub weight_math_failure: f64,
    pub weight_font_outlier: f64,
    pub weight_metadata_tamper: f64,
    pub weight_whiteout_or_incremental: f64,
    pub weight_id_ela_tamper: f64,
    pub weight_id_ela_suspicious: f64,
    pub weight_liveness_spoof: f64,
    pub weight_duplicate_hash: f64,
    pub weight_circular_fraud: f64,
    pub weight_circular_suspicious: f64,
    pub weight_identity_mismatch: f64,
    pub weight_identity_partial_mismatch: f64,
    pub hard_block_on_math_failure: bool,
    pub hard_block_on_spoof: bool,
    pub hard_block_on_identity_mismatch: bool,
}

impl Default for PolicyRules {
    fn default() -> Self {
        Self::balanced_standard()
    }
}

impl PolicyRules {
    /// Default standard balanced policy profile
    pub fn balanced_standard() -> Self {
        Self {
            flag_threshold: 25.0,
            block_threshold: 70.0,
            weight_math_failure: 40.0,
            weight_font_outlier: 25.0,
            weight_metadata_tamper: 20.0,
            weight_whiteout_or_incremental: 45.0,
            weight_id_ela_tamper: 50.0,
            weight_id_ela_suspicious: 25.0,
            weight_liveness_spoof: 50.0,
            weight_duplicate_hash: 60.0,
            weight_circular_fraud: 45.0,
            weight_circular_suspicious: 25.0,
            weight_identity_mismatch: 55.0,
            weight_identity_partial_mismatch: 20.0,
            hard_block_on_math_failure: true,
            hard_block_on_spoof: true,
            hard_block_on_identity_mismatch: true,
        }
    }

    /// Strict zero-tolerance institutional underwriting profile
    #[allow(dead_code)]
    pub fn strict_nbfc() -> Self {
        Self {
            flag_threshold: 15.0,
            block_threshold: 45.0,
            weight_math_failure: 50.0,
            weight_font_outlier: 35.0,
            weight_metadata_tamper: 35.0,
            weight_whiteout_or_incremental: 50.0,
            weight_id_ela_tamper: 55.0,
            weight_id_ela_suspicious: 35.0,
            weight_liveness_spoof: 55.0,
            weight_duplicate_hash: 65.0,
            weight_circular_fraud: 50.0,
            weight_circular_suspicious: 45.0,
            weight_identity_mismatch: 60.0,
            weight_identity_partial_mismatch: 40.0,
            hard_block_on_math_failure: true,
            hard_block_on_spoof: true,
            hard_block_on_identity_mismatch: true,
        }
    }

    /// Instant micro-loan velocity underwriting profile
    #[allow(dead_code)]
    pub fn instant_micro_loan() -> Self {
        Self {
            flag_threshold: 35.0,
            block_threshold: 80.0,
            weight_math_failure: 40.0,
            weight_font_outlier: 15.0,
            weight_metadata_tamper: 15.0,
            weight_whiteout_or_incremental: 35.0,
            weight_id_ela_tamper: 40.0,
            weight_id_ela_suspicious: 15.0,
            weight_liveness_spoof: 45.0,
            weight_duplicate_hash: 50.0,
            weight_circular_fraud: 35.0,
            weight_circular_suspicious: 15.0,
            weight_identity_mismatch: 50.0,
            weight_identity_partial_mismatch: 10.0,
            hard_block_on_math_failure: true,
            hard_block_on_spoof: true,
            hard_block_on_identity_mismatch: true,
        }
    }

    /// Validate policy thresholds and non-negative weights
    pub fn validate(&self) -> Result<(), String> {
        if self.flag_threshold <= 0.0 {
            return Err("flag_threshold must be strictly greater than 0".to_string());
        }
        if self.flag_threshold >= self.block_threshold {
            return Err(format!(
                "flag_threshold ({}) must be strictly less than block_threshold ({})",
                self.flag_threshold, self.block_threshold
            ));
        }
        if self.block_threshold > 100.0 {
            return Err("block_threshold cannot exceed 100".to_string());
        }

        let weights = [
            ("weight_math_failure", self.weight_math_failure),
            ("weight_font_outlier", self.weight_font_outlier),
            ("weight_metadata_tamper", self.weight_metadata_tamper),
            ("weight_whiteout_or_incremental", self.weight_whiteout_or_incremental),
            ("weight_id_ela_tamper", self.weight_id_ela_tamper),
            ("weight_id_ela_suspicious", self.weight_id_ela_suspicious),
            ("weight_liveness_spoof", self.weight_liveness_spoof),
            ("weight_duplicate_hash", self.weight_duplicate_hash),
            ("weight_circular_fraud", self.weight_circular_fraud),
            ("weight_circular_suspicious", self.weight_circular_suspicious),
            ("weight_identity_mismatch", self.weight_identity_mismatch),
            ("weight_identity_partial_mismatch", self.weight_identity_partial_mismatch),
        ];

        for (name, val) in weights {
            if val < 0.0 {
                return Err(format!("{} cannot be negative (found {})", name, val));
            }
        }

        Ok(())
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UnderwritingPolicy {
    pub policy_id: String,
    pub name: String,
    pub description: String,
    pub is_active: bool,
    pub rules: PolicyRules,
    pub updated_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CreatePolicyRequest {
    pub policy_id: String,
    pub name: String,
    pub description: String,
    pub rules: PolicyRules,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ListPoliciesResponse {
    pub active_policy_id: String,
    pub policies: Vec<UnderwritingPolicy>,
    pub total: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RescoreCaseRequest {
    #[serde(default)]
    pub policy_id: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RescoreCaseResponse {
    pub case_id: String,
    pub policy_id: String,
    pub policy_name: String,
    pub previous_verdict: Option<crate::models::RiskVerdict>,
    pub new_verdict: crate::models::RiskVerdict,
    pub previous_score: Option<f64>,
    pub new_score: f64,
    pub score_breakdown: Vec<crate::models::ScoreSignal>,
    pub case: crate::models::Case,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_builtin_policy_rules_validity() {
        assert!(PolicyRules::balanced_standard().validate().is_ok());
        assert!(PolicyRules::strict_nbfc().validate().is_ok());
        assert!(PolicyRules::instant_micro_loan().validate().is_ok());
    }

    #[test]
    fn test_policy_validation_catches_invalid_thresholds() {
        let mut invalid = PolicyRules::balanced_standard();
        invalid.flag_threshold = 80.0;
        invalid.block_threshold = 50.0; // flag > block
        assert!(invalid.validate().is_err());

        let mut negative_weight = PolicyRules::balanced_standard();
        negative_weight.weight_math_failure = -10.0;
        assert!(negative_weight.validate().is_err());
    }

    #[test]
    fn test_strict_nbfc_vs_instant_micro_thresholds() {
        let strict = PolicyRules::strict_nbfc();
        let micro = PolicyRules::instant_micro_loan();
        assert!(strict.flag_threshold < micro.flag_threshold);
        assert!(strict.block_threshold < micro.block_threshold);
    }
}
