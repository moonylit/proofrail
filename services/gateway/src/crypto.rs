use std::fs;
use std::path::Path;
use ed25519_dalek::{Signature, Signer, SigningKey, Verifier, VerifyingKey};
use rand::rngs::OsRng;
use sha2::{Digest, Sha256};
use crate::models::{TrustToken, TrustTokenHeader, TrustTokenPayload};

#[derive(Clone)]
pub struct CryptoService {
    signing_key: SigningKey,
    verifying_key: VerifyingKey,
    public_key_hex: String,
    fingerprint_hex: String,
}

impl CryptoService {
    /// Initialize CryptoService, loading keypair from file or generating and saving new one.
    pub fn init_or_load<P: AsRef<Path>>(key_path: P) -> Result<Self, Box<dyn std::error::Error + Send + Sync>> {
        let path = key_path.as_ref();
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)?;
        }

        let signing_key = if path.exists() {
            let key_bytes = fs::read(path)?;
            if key_bytes.len() != 32 {
                return Err(format!("Invalid key length in {:?}: expected 32 bytes, got {}", path, key_bytes.len()).into());
            }
            let mut arr = [0u8; 32];
            arr.copy_from_slice(&key_bytes);
            SigningKey::from_bytes(&arr)
        } else {
            let mut csprng = OsRng;
            let key = SigningKey::generate(&mut csprng);
            fs::write(path, key.to_bytes())?;
            key
        };

        let verifying_key = signing_key.verifying_key();
        let public_key_hex = hex::encode(verifying_key.to_bytes());
        let mut hasher = Sha256::new();
        hasher.update(verifying_key.as_bytes());
        let fingerprint_hex = hex::encode(hasher.finalize());

        Ok(Self {
            signing_key,
            verifying_key,
            public_key_hex,
            fingerprint_hex,
        })
    }

    pub fn public_key_hex(&self) -> &str {
        &self.public_key_hex
    }

    pub fn verifying_key(&self) -> &VerifyingKey {
        &self.verifying_key
    }

    pub fn fingerprint_hex(&self) -> &str {
        &self.fingerprint_hex
    }

    /// Key ID for JWKS and tokens: first 16 hex chars of SHA-256(public_key)
    pub fn kid(&self) -> String {
        format!("proofrail-ed25519-{}", &self.fingerprint_hex[..16])
    }

    /// Construct standard RFC 8037 OKP JWK for this public key
    pub fn jwk(&self) -> crate::models::JwkKey {
        use base64::engine::general_purpose::URL_SAFE_NO_PAD;
        use base64::Engine;

        let x = URL_SAFE_NO_PAD.encode(self.verifying_key.as_bytes());
        crate::models::JwkKey {
            kty: "OKP".to_string(),
            crv: "Ed25519".to_string(),
            r#use: "sig".to_string(),
            alg: "EdDSA".to_string(),
            kid: self.kid(),
            x,
        }
    }

    /// Construct JWKS response containing active verification key
    pub fn jwks(&self) -> crate::models::JwksResponse {
        crate::models::JwksResponse {
            keys: vec![self.jwk()],
        }
    }

    /// Sign a TrustTokenPayload by serializing it to deterministic canonical JSON.
    pub fn sign_trust_token(&self, mut payload: TrustTokenPayload) -> Result<TrustToken, Box<dyn std::error::Error + Send + Sync>> {
        if payload.token_id.is_none() {
            payload.token_id = Some(uuid::Uuid::new_v4().to_string());
        }
        if payload.key_id.is_none() {
            payload.key_id = Some(self.kid());
        }

        let token_id = payload.token_id.clone();
        let key_id = payload.key_id.clone();
        let canonical_json = to_canonical_json_string(&payload)?;
        let signature: Signature = self.signing_key.sign(canonical_json.as_bytes());
        let signature_hex = hex::encode(signature.to_bytes());

        Ok(TrustToken {
            header: TrustTokenHeader {
                alg: "Ed25519".to_string(),
                typ: "PROOFRAIL-ATT".to_string(),
                kid: Some(self.kid()),
            },
            token_id,
            key_id,
            payload,
            signature: signature_hex,
            public_key: self.public_key_hex.clone(),
        })
    }

    /// Verify any TrustToken against its embedded public key and canonical payload.
    pub fn verify_trust_token(token: &TrustToken) -> Result<bool, Box<dyn std::error::Error + Send + Sync>> {
        // Decode public key
        let pk_bytes = hex::decode(&token.public_key)?;
        if pk_bytes.len() != 32 {
            return Ok(false);
        }
        let mut pk_arr = [0u8; 32];
        pk_arr.copy_from_slice(&pk_bytes);
        let verifying_key = match VerifyingKey::from_bytes(&pk_arr) {
            Ok(vk) => vk,
            Err(_) => return Ok(false),
        };

        // Decode signature
        let sig_bytes = hex::decode(&token.signature)?;
        if sig_bytes.len() != 64 {
            return Ok(false);
        }
        let mut sig_arr = [0u8; 64];
        sig_arr.copy_from_slice(&sig_bytes);
        let signature = Signature::from_bytes(&sig_arr);

        // Serialize payload to canonical JSON
        let canonical_json = to_canonical_json_string(&token.payload)?;

        // Verify
        match verifying_key.verify(canonical_json.as_bytes(), &signature) {
            Ok(()) => Ok(true),
            Err(_) => Ok(false),
        }
    }
}

/// Recursively sort all JSON object keys to produce deterministic canonical JSON.
pub fn canonicalize_json_value(val: &serde_json::Value) -> serde_json::Value {
    match val {
        serde_json::Value::Object(map) => {
            let mut sorted: std::collections::BTreeMap<String, serde_json::Value> = std::collections::BTreeMap::new();
            for (k, v) in map {
                sorted.insert(k.clone(), canonicalize_json_value(v));
            }
            serde_json::to_value(sorted).unwrap()
        }
        serde_json::Value::Array(arr) => {
            let canonical_arr: Vec<serde_json::Value> = arr.iter().map(canonicalize_json_value).collect();
            serde_json::Value::Array(canonical_arr)
        }
        _ => val.clone(),
    }
}

/// Serialize any serde Serialize type into deterministic canonical JSON (sorted keys, compact).
pub fn to_canonical_json_string<T: serde::Serialize>(val: &T) -> Result<String, serde_json::Error> {
    let raw_val = serde_json::to_value(val)?;
    let canonical_val = canonicalize_json_value(&raw_val);
    serde_json::to_string(&canonical_val)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::*;

    fn sample_payload() -> TrustTokenPayload {
        TrustTokenPayload {
            token_id: None,
            key_id: None,
            policy_id: Some("balanced_standard".to_string()),
            policy_name: Some("Balanced Standard".to_string()),
            issuer: "ProofRail-Gateway-v1".to_string(),
            case_id: "d3b07384-d113-46fb-a0ef-2fcb0fa8ffb0".to_string(),
            borrower_id: "BOR-123".to_string(),
            issued_at: "2026-11-24T12:00:00Z".to_string(),
            verdict: RiskVerdict::Allow,
            composite_score: 5.0,
            score_breakdown: vec![],
            checks: TrustTokenChecks {
                pdf_forensics: PdfForensicsCheck {
                    status: CheckStatus::Passed,
                    producer_match: true,
                    outliers_count: 0,
                },
                balance_audit: BalanceAuditCheck {
                    status: CheckStatus::Passed,
                    rows_evaluated: 10,
                    math_violations: 0,
                },
                id_redaction: IdRedactionCheck {
                    status: CheckStatus::Passed,
                    dpdp_redacted: true,
                },
                liveness: LivenessCheck {
                    status: CheckStatus::Passed,
                    sequence_verified: true,
                    confidence: 0.95,
                },
            },
            data_hashes: TrustTokenHashes {
                pdf_sha256: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855".to_string(),
                id_card_sha256: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855".to_string(),
                liveness_sha256: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855".to_string(),
            },
        }
    }

    #[test]
    fn test_sign_and_verify_trust_token() {
        let temp_dir = std::env::temp_dir().join(format!("test_key_{}", uuid::Uuid::new_v4()));
        let key_path = temp_dir.join("test.key");

        let crypto = CryptoService::init_or_load(&key_path).expect("failed to init crypto service");
        let payload = sample_payload();

        let token = crypto.sign_trust_token(payload).expect("failed to sign token");
        assert_eq!(token.header.alg, "Ed25519");

        // Authentic token verifies
        let valid = CryptoService::verify_trust_token(&token).expect("verification error");
        assert!(valid, "authentic token should verify");

        // Tamper 1 character in case_id
        let mut tampered = token.clone();
        tampered.payload.case_id = "d3b07384-d113-46fb-a0ef-2fcb0fa8ffb1".to_string();
        let valid_tampered = CryptoService::verify_trust_token(&tampered).expect("verification error");
        assert!(!valid_tampered, "tampered payload must fail verification");

        // Tamper 1 number in composite_score
        let mut tampered_score = token.clone();
        tampered_score.payload.composite_score = 5.1;
        let valid_score = CryptoService::verify_trust_token(&tampered_score).expect("verification error");
        assert!(!valid_score, "tampered score must fail verification");

        let _ = fs::remove_dir_all(temp_dir);
    }

    #[test]
    fn test_jwks_discovery_and_key_id() {
        let temp_dir = std::env::temp_dir().join(format!("test_jwks_{}", uuid::Uuid::new_v4()));
        let key_path = temp_dir.join("test.key");

        let crypto = CryptoService::init_or_load(&key_path).expect("failed to init crypto service");
        let jwks = crypto.jwks();

        assert_eq!(jwks.keys.len(), 1);
        let jwk = &jwks.keys[0];
        assert_eq!(jwk.kty, "OKP");
        assert_eq!(jwk.crv, "Ed25519");
        assert_eq!(jwk.r#use, "sig");
        assert_eq!(jwk.alg, "EdDSA");
        assert!(jwk.kid.starts_with("proofrail-ed25519-"));
        assert!(!jwk.x.is_empty());

        let payload = sample_payload();
        let token = crypto.sign_trust_token(payload).expect("sign failed");
        assert!(token.token_id.is_some());
        assert_eq!(token.key_id, Some(crypto.kid()));
        assert_eq!(token.header.kid, Some(crypto.kid()));

        let _ = fs::remove_dir_all(temp_dir);
    }
}
