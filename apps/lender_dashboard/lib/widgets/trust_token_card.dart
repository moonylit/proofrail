import 'package:material_ui/material_ui.dart';
import '../models/case_models.dart';
import '../services/gateway_client.dart';
import '../theme/app_theme.dart';

class TrustTokenCard extends StatefulWidget {
  final TrustToken? trustToken;
  final GatewayClient gatewayClient;
  final VoidCallback? onTokenRevoked;

  const TrustTokenCard({
    super.key,
    required this.trustToken,
    required this.gatewayClient,
    this.onTokenRevoked,
  });

  @override
  State<TrustTokenCard> createState() => _TrustTokenCardState();
}

class _TrustTokenCardState extends State<TrustTokenCard> {
  bool _isVerifying = false;
  VerifyTrustTokenResponse? _verifyResult;
  String? _tamperSimulationMessage;
  bool _isTampered = false;
  bool _isRevoking = false;

  Future<void> _verifyAuthentic() async {
    final token = widget.trustToken;
    if (token == null) return;

    setState(() {
      _isVerifying = true;
      _tamperSimulationMessage = null;
      _isTampered = false;
    });

    try {
      final res = await widget.gatewayClient.verifyTrustToken(token);
      if (mounted) {
        setState(() {
          _verifyResult = res;
          _isVerifying = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _tamperSimulationMessage = 'Verification error: $e';
          _isVerifying = false;
        });
      }
    }
  }

  Future<void> _simulateTamper() async {
    final token = widget.trustToken;
    if (token == null) return;

    setState(() {
      _isVerifying = true;
      _tamperSimulationMessage = null;
      _isTampered = true;
    });

    try {
      final tokenJson = token.toJson();
      final payload = Map<String, dynamic>.from(tokenJson['payload'] as Map<String, dynamic>);

      final originalBorrower = payload['borrower_id'] as String? ?? 'BOR-0000';
      payload['borrower_id'] = '${originalBorrower}X';
      tokenJson['payload'] = payload;

      final res = await widget.gatewayClient.verifyRawTrustToken(tokenJson);
      if (mounted) {
        setState(() {
          _verifyResult = res;
          _isVerifying = false;
          _tamperSimulationMessage =
              'Simulated 1-character mutation on borrower_id: "$originalBorrower" -> "${payload['borrower_id']}"';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _tamperSimulationMessage = 'Tamper simulation error: $e';
          _isVerifying = false;
        });
      }
    }
  }

  Future<void> _showRevokeDialog() async {
    final token = widget.trustToken;
    if (token == null) return;

    final controller = TextEditingController(
      text: 'Discrepancy detected during secondary compliance audit',
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: const BorderSide(color: AppColors.border),
        ),
        title: Text(
          'REVOKE TRUST TOKEN',
          style: AppTypography.mono(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Revoking will immediately mark this token as invalid in the registry and publish a revocation event on the audit ledger.',
              style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            Text(
              'TOKEN ID: ${token.tokenId}',
              style: AppTypography.mono(fontSize: 11, color: AppColors.textTertiary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              style: AppTypography.mono(fontSize: 11),
              decoration: const InputDecoration(
                labelText: 'Revocation Reason',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: AppTypography.mono(fontSize: 11)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.crimson,
              foregroundColor: Colors.white,
            ),
            child: Text('Confirm Revocation',
                style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      setState(() => _isRevoking = true);
      try {
        final res = await widget.gatewayClient.revokeToken(
          token.tokenId,
          caseId: token.payload.caseId,
          reason: controller.text.trim(),
        );
        if (mounted) {
          setState(() => _isRevoking = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Token ${res.tokenId} successfully revoked',
                style: AppTypography.mono(fontSize: 11),
              ),
              backgroundColor: AppColors.crimson,
            ),
          );
          _verifyAuthentic();
          widget.onTokenRevoked?.call();
        }
      } catch (e) {
        if (mounted) {
          setState(() => _isRevoking = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Revocation failed: $e', style: AppTypography.mono(fontSize: 11)),
              backgroundColor: AppColors.crimson,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final token = widget.trustToken;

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
                      'ED25519 CRYPTOGRAPHIC TRUST TOKEN',
                      style: AppTypography.mono(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: token != null
                            ? (_verifyResult?.revoked == true
                                ? AppColors.crimsonLight
                                : AppColors.emeraldLight)
                            : AppColors.canvas,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: token != null
                              ? (_verifyResult?.revoked == true
                                  ? AppColors.crimson.withValues(alpha: 0.3)
                                  : AppColors.emerald.withValues(alpha: 0.3))
                              : AppColors.border,
                        ),
                      ),
                      child: Text(
                        token != null
                            ? (_verifyResult?.revoked == true ? 'REVOKED' : 'SIGNED')
                            : 'UNISSUED',
                        style: AppTypography.mono(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: token != null
                              ? (_verifyResult?.revoked == true
                                  ? AppColors.crimson
                                  : AppColors.emerald)
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (token != null)
                  Text(
                    'ALG: ${token.header.alg}',
                    style: AppTypography.mono(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),

          if (token == null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'Trust attestation token will be signed automatically by Rust Gateway once verification stages complete.',
                  style: AppTypography.sans(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            )
          else ...[
            // Verification status banner
            if (_verifyResult != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                color: _verifyResult!.revoked
                    ? AppColors.crimsonLight
                    : (_verifyResult!.isValid
                        ? AppColors.emeraldLight
                        : AppColors.crimsonLight),
                child: Row(
                  children: [
                    Icon(
                      _verifyResult!.revoked
                          ? Icons.block_outlined
                          : (_verifyResult!.isValid
                              ? Icons.check_circle_outline
                              : Icons.error_outline),
                      size: 16,
                      color: _verifyResult!.revoked
                          ? AppColors.crimson
                          : (_verifyResult!.isValid ? AppColors.emerald : AppColors.crimson),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _verifyResult!.revoked
                                ? 'TRUST TOKEN HAS BEEN REVOKED'
                                : (_verifyResult!.isValid
                                    ? 'CRYPTOGRAPHIC SIGNATURE VERIFIED AUTHENTIC'
                                    : 'CRYPTOGRAPHIC TAMPER DETECTED — REJECTED'),
                            style: AppTypography.mono(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _verifyResult!.revoked
                                  ? AppColors.crimson
                                  : (_verifyResult!.isValid
                                      ? AppColors.emerald
                                      : AppColors.crimson),
                            ),
                          ),
                          Text(
                            _verifyResult!.revoked
                                ? 'Reason: ${_verifyResult!.revocationReason ?? "Administrative revocation"} (${_verifyResult!.revokedAt ?? ""})'
                                : _verifyResult!.verificationNotes,
                            style: AppTypography.mono(
                              fontSize: 10,
                              color: _verifyResult!.revoked
                                  ? AppColors.crimson
                                  : (_verifyResult!.isValid
                                      ? AppColors.emerald
                                      : AppColors.crimson),
                            ),
                          ),
                          if (_tamperSimulationMessage != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                _tamperSimulationMessage!,
                                style: AppTypography.mono(
                                  fontSize: 10,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.border),
            ],

            // Body
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Metadata Pills: Token ID, Key ID, Policy
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      _metaPill('TOKEN ID', token.tokenId.isEmpty ? token.payload.tokenId : token.tokenId),
                      _metaPill('KEY ID', token.keyId.isEmpty ? token.payload.keyId : token.keyId),
                      _metaPill('POLICY', token.payload.policyName ?? token.payload.policyId),
                    ],
                  ),
                  const SizedBox(height: 12),

                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ISSUER PUBLIC KEY',
                              style: AppTypography.mono(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            SelectableText(
                              token.publicKey,
                              style: AppTypography.mono(
                                fontSize: 11,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'SIGNATURE (HEX)',
                    style: AppTypography.mono(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  SelectableText(
                    token.signature,
                    style: AppTypography.mono(
                      fontSize: 11,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Actions
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton(
                        onPressed: _isVerifying ? null : _verifyAuthentic,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.textPrimary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4)),
                        ),
                        child: _isVerifying && !_isTampered
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                'Verify Signature',
                                style: AppTypography.mono(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                      ),
                      OutlinedButton(
                        onPressed: _isVerifying ? null : _simulateTamper,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.crimson,
                          side: BorderSide(
                              color: AppColors.crimson.withValues(alpha: 0.5)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4)),
                        ),
                        child: _isVerifying && _isTampered
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.crimson,
                                ),
                              )
                            : Text(
                                'Simulate 1-Char Tamper',
                                style: AppTypography.mono(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _isRevoking ? null : _showRevokeDialog,
                        icon: const Icon(Icons.block, size: 14),
                        label: Text(
                          'Revoke Token',
                          style: AppTypography.mono(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.crimson,
                          side: BorderSide(
                              color: AppColors.crimson.withValues(alpha: 0.7)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Raw canonical JSON toggle / preview
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.canvas,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'CANONICAL PAYLOAD AUDIT TRAIL',
                          style: AppTypography.mono(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          token.toFormattedJson(),
                          style: AppTypography.mono(
                            fontSize: 10,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metaPill(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: AppTypography.mono(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
          Text(
            value,
            style: AppTypography.mono(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
