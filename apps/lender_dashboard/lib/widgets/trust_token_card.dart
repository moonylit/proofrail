import 'package:flutter/services.dart';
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
      final payload =
          Map<String, dynamic>.from(tokenJson['payload'] as Map<String, dynamic>);

      final originalBorrower = payload['borrower_id'] as String? ?? 'BOR-0000';
      payload['borrower_id'] = '${originalBorrower}X';
      tokenJson['payload'] = payload;

      final res = await widget.gatewayClient.verifyRawTrustToken(tokenJson);
      if (mounted) {
        setState(() {
          _verifyResult = res;
          _isVerifying = false;
          _tamperSimulationMessage =
              'Modified 1 character on borrower_id ("$originalBorrower" -> "${payload['borrower_id']}")';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _tamperSimulationMessage = 'Tamper test error: $e';
          _isVerifying = false;
        });
      }
    }
  }

  void _copyCertificate() {
    final token = widget.trustToken;
    if (token == null) return;
    Clipboard.setData(ClipboardData(text: token.toFormattedJson()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Trust certificate copied to clipboard',
          style: AppTypography.mono(fontSize: 11, color: Colors.white),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final token = widget.trustToken;
    final signatureStatus = token == null
        ? 'Waiting for documents'
        : (_verifyResult == null
            ? 'Signed (Ed25519)'
            : (_verifyResult!.isValid && !_verifyResult!.revoked
                ? 'Verified Authentic'
                : 'Invalid / Tampered'));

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
                      'TRUST CERTIFICATE',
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
                    'DIGITAL SEAL: ${token.header.alg}',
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
                  'A tamper-proof trust certificate will be issued automatically once all borrower documents are submitted.',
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                color: (_verifyResult!.isValid && !_verifyResult!.revoked)
                    ? AppColors.emeraldLight
                    : AppColors.crimsonLight,
                child: Row(
                  children: [
                    Icon(
                      (_verifyResult!.isValid && !_verifyResult!.revoked)
                          ? Icons.check_circle_outline
                          : Icons.error_outline,
                      size: 16,
                      color: (_verifyResult!.isValid && !_verifyResult!.revoked)
                          ? AppColors.emerald
                          : AppColors.crimson,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (_verifyResult!.isValid && !_verifyResult!.revoked)
                                ? 'AUTHENTIC CERTIFICATE — REPORT UNCHANGED'
                                : 'TAMPERING DETECTED — SIGNATURE INVALID',
                            style: AppTypography.mono(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: (_verifyResult!.isValid &&
                                      !_verifyResult!.revoked)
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

            // Certificate Details
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _infoRow('CASE ID', token.payload.caseId),
                  _infoRow('VERDICT', token.payload.verdict.toApiString()),
                  _infoRow('ISSUED AT',
                      Formatters.compactDateTime(token.payload.issuedAt)),
                  _infoRow('SIGNATURE STATUS', signatureStatus),
                  const SizedBox(height: 16),

                  // Actions
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _copyCertificate,
                        icon: const Icon(Icons.copy, size: 14),
                        label: Text(
                          'Copy Certificate',
                          style: AppTypography.mono(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          side: const BorderSide(color: AppColors.border),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4)),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: _isVerifying ? null : _verifyAuthentic,
                        icon: _isVerifying && !_isTampered
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.verified_outlined,
                                size: 14, color: Colors.white),
                        label: Text(
                          'Verify Signature',
                          style: AppTypography.mono(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.textPrimary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4)),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _isVerifying ? null : _simulateTamper,
                        icon: _isVerifying && _isTampered
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.crimson,
                                ),
                              )
                            : const Icon(
                                Icons.security_update_warning_outlined,
                                size: 14,
                                color: AppColors.crimson),
                        label: Text(
                          'Test 1-Char Tamper',
                          style: AppTypography.mono(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.crimson,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.crimson,
                          side: BorderSide(
                              color: AppColors.crimson.withValues(alpha: 0.5)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Collapsed Raw JSON
                  Material(
                    color: AppColors.canvas,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                      side: const BorderSide(color: AppColors.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Theme(
                      data: Theme.of(context)
                          .copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        tilePadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 2),
                        childrenPadding:
                            const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        title: Text(
                          'View Raw JSON',
                          style: AppTypography.mono(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: SelectableText(
                              token.toFormattedJson(),
                              style: AppTypography.mono(
                                fontSize: 10,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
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

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: AppTypography.mono(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: AppTypography.mono(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
