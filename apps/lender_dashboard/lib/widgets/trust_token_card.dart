import 'package:material_ui/material_ui.dart';
import '../models/case_models.dart';
import '../services/gateway_client.dart';
import '../theme/app_theme.dart';

class TrustTokenCard extends StatefulWidget {
  final TrustToken? trustToken;
  final GatewayClient gatewayClient;

  const TrustTokenCard({
    super.key,
    required this.trustToken,
    required this.gatewayClient,
  });

  @override
  State<TrustTokenCard> createState() => _TrustTokenCardState();
}

class _TrustTokenCardState extends State<TrustTokenCard> {
  bool _isVerifying = false;
  VerifyTrustTokenResponse? _verifyResult;
  String? _tamperSimulationMessage;
  bool _isTampered = false;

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
      setState(() {
        _verifyResult = res;
        _isVerifying = false;
      });
    } catch (e) {
      setState(() {
        _tamperSimulationMessage = 'Verification error: $e';
        _isVerifying = false;
      });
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
      // Create a mutated copy of the JSON: alter 1 character in borrower_id or composite_score
      final tokenJson = token.toJson();
      final payload = Map<String, dynamic>.from(tokenJson['payload'] as Map<String, dynamic>);

      // Alter 1 character
      final originalBorrower = payload['borrower_id'] as String? ?? 'BOR-0000';
      payload['borrower_id'] = '${originalBorrower}X'; // 1-char modification
      tokenJson['payload'] = payload;

      final res = await widget.gatewayClient.verifyRawTrustToken(tokenJson);
      setState(() {
        _verifyResult = res;
        _isVerifying = false;
        _tamperSimulationMessage =
            'Simulated 1-character mutation on borrower_id: "$originalBorrower" -> "${payload['borrower_id']}"';
      });
    } catch (e) {
      setState(() {
        _tamperSimulationMessage = 'Tamper simulation error: $e';
        _isVerifying = false;
      });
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
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: token != null
                            ? AppColors.emeraldLight
                            : AppColors.canvas,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: token != null
                              ? AppColors.emerald.withValues(alpha: 0.3)
                              : AppColors.border,
                        ),
                      ),
                      child: Text(
                        token != null ? 'SIGNED' : 'UNISSUED',
                        style: AppTypography.mono(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: token != null
                              ? AppColors.emerald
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
                color: _verifyResult!.isValid
                    ? AppColors.emeraldLight
                    : AppColors.crimsonLight,
                child: Row(
                  children: [
                    Icon(
                      _verifyResult!.isValid
                          ? Icons.check_circle_outline
                          : Icons.error_outline,
                      size: 16,
                      color: _verifyResult!.isValid
                          ? AppColors.emerald
                          : AppColors.crimson,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _verifyResult!.isValid
                                ? 'CRYPTOGRAPHIC SIGNATURE VERIFIED AUTHENTIC'
                                : 'CRYPTOGRAPHIC TAMPER DETECTED — REJECTED',
                            style: AppTypography.mono(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _verifyResult!.isValid
                                  ? AppColors.emerald
                                  : AppColors.crimson,
                            ),
                          ),
                          Text(
                            _verifyResult!.verificationNotes,
                            style: AppTypography.mono(
                              fontSize: 10,
                              color: _verifyResult!.isValid
                                  ? AppColors.emerald
                                  : AppColors.crimson,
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
                  Row(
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
                                ),
                              ),
                      ),
                      const SizedBox(width: 8),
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
}
