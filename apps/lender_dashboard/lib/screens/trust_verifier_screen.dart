import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../models/case_models.dart';
import '../services/gateway_client.dart';
import '../theme/app_theme.dart';

class TrustVerifierScreen extends StatefulWidget {
  final GatewayClient gatewayClient;

  const TrustVerifierScreen({super.key, required this.gatewayClient});

  @override
  State<TrustVerifierScreen> createState() => _TrustVerifierScreenState();
}

class _TrustVerifierScreenState extends State<TrustVerifierScreen> {
  late final TextEditingController _jsonController;
  bool _isVerifying = false;
  bool _isLoadingLatest = false;
  VerifyTrustTokenResponse? _verificationResult;
  String? _parseError;

  @override
  void initState() {
    super.initState();
    _jsonController = TextEditingController();
  }

  @override
  void dispose() {
    _jsonController.dispose();
    super.dispose();
  }

  Future<void> _loadLatestToken() async {
    setState(() {
      _isLoadingLatest = true;
      _parseError = null;
    });
    try {
      final cases = await widget.gatewayClient.listCases(limit: 50);
      final signedCase = cases.firstWhere(
        (c) => c.trustToken != null,
        orElse: () => throw Exception('No signed trust tokens found in active cases.'),
      );

      final tokenJson = signedCase.trustToken!.toJson();
      final prettyString = const JsonEncoder.withIndent('  ').convert(tokenJson);
      setState(() {
        _jsonController.text = prettyString;
        _isLoadingLatest = false;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Loaded Trust Token for Case ${signedCase.id}',
            style: AppTypography.mono(fontSize: 12),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      setState(() {
        _isLoadingLatest = false;
        _parseError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _verifyToken({bool mutateOneChar = false}) async {
    final rawText = _jsonController.text.trim();
    if (rawText.isEmpty) {
      setState(() => _parseError = 'Please paste a Trust Token JSON payload.');
      return;
    }

    Map<String, dynamic> tokenMap;
    try {
      tokenMap = jsonDecode(rawText) as Map<String, dynamic>;
    } catch (e) {
      setState(() => _parseError = 'Malformed JSON: $e');
      return;
    }

    if (mutateOneChar) {
      // Intentionally alter one character in the payload to prove cryptographic rejection
      if (tokenMap.containsKey('payload') && tokenMap['payload'] is Map) {
        final payload = Map<String, dynamic>.from(tokenMap['payload'] as Map);
        final currentBorrower = payload['borrower_id']?.toString() ?? 'BOR-000';
        payload['borrower_id'] = '${currentBorrower}_MUTATED';
        tokenMap['payload'] = payload;
      } else {
        tokenMap['signature'] = '0' * 128;
      }
      _jsonController.text = const JsonEncoder.withIndent('  ').convert(tokenMap);
    }

    setState(() {
      _isVerifying = true;
      _parseError = null;
      _verificationResult = null;
    });

    try {
      final res = await widget.gatewayClient.verifyRawTrustToken(tokenMap);
      if (mounted) {
        setState(() {
          _verificationResult = res;
          _isVerifying = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _parseError = e.toString().replaceFirst('Exception: ', '');
          _isVerifying = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'STANDALONE TRUST TOKEN AUDITOR',
                        style: AppTypography.mono(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Public Ed25519 signature verification engine for portable cross-lender compliance.',
                        style: AppTypography.sans(fontSize: 13, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                OutlinedButton.icon(
                  onPressed: _isLoadingLatest ? null : _loadLatestToken,
                  icon: const Icon(Icons.download_outlined, size: 15),
                  label: Text(
                    _isLoadingLatest ? 'Loading...' : 'Load Latest Case Token',
                    style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    side: const BorderSide(color: AppColors.border),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Token input card
            Container(
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'TRUST TOKEN PAYLOAD (JSON)',
                          style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          'ALGORITHM: Ed25519 / PROOFRAIL-ATT',
                          style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.border),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      controller: _jsonController,
                      maxLines: 12,
                      style: AppTypography.mono(fontSize: 12, color: AppColors.textPrimary),
                      decoration: InputDecoration(
                        hintText: 'Paste a ProofRail Trust Token JSON here or click "Load Latest Case Token" above...',
                        hintStyle: AppTypography.mono(fontSize: 12, color: AppColors.textTertiary),
                        filled: true,
                        fillColor: AppColors.canvas,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(4),
                          borderSide: const BorderSide(color: AppColors.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(4),
                          borderSide: const BorderSide(color: AppColors.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(4),
                          borderSide: const BorderSide(color: AppColors.textPrimary),
                        ),
                        contentPadding: const EdgeInsets.all(14),
                      ),
                    ),
                  ),
                  if (_parseError != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Text(
                        'Error: $_parseError',
                        style: AppTypography.mono(fontSize: 12, color: AppColors.crimson),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Row(
                      children: [
                        ElevatedButton.icon(
                          onPressed: _isVerifying ? null : () => _verifyToken(mutateOneChar: false),
                          icon: _isVerifying
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.verified_outlined, size: 16),
                          label: Text(
                            'Verify Ed25519 Signature',
                            style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.textPrimary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        OutlinedButton.icon(
                          onPressed: _isVerifying ? null : () => _verifyToken(mutateOneChar: true),
                          icon: const Icon(Icons.security_update_warning_outlined, size: 16, color: AppColors.crimson),
                          label: Text(
                            'Mutate 1 Char & Re-Verify',
                            style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.crimson),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: AppColors.crimson.withValues(alpha: 0.4)),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Verification Result Card
            if (_verificationResult != null) _buildResultCard(_verificationResult!),
          ],
        ),
      ),
    );
  }

  Widget _buildResultCard(VerifyTrustTokenResponse res) {
    final isValid = res.isValid;
    final color = isValid ? AppColors.emerald : AppColors.crimson;
    final bgColor = isValid ? AppColors.emeraldLight : AppColors.crimsonLight;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.4)),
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
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: color.withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      isValid ? 'CRYPTOGRAPHIC SIGNATURE AUTHENTIC' : 'VERIFICATION FAILED — TAMPER DETECTED',
                      style: AppTypography.mono(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                'RESPONSE: HTTP 200',
                style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 16),
          _resultRow('ISSUER INSTANCE', res.issuer),
          _resultRow('CASE IDENTIFIER', res.caseId),
          _resultRow('EMBEDDED VERDICT', res.verdict.toApiString()),
          _resultRow('SIGNED TIMESTAMP', Formatters.compactDateTime(res.signedAt)),
          _resultRow('CRYPTOGRAPHIC AUDIT NOTES', res.verificationNotes),
        ],
      ),
    );
  }

  Widget _resultRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 220,
            child: Text(
              label,
              style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: AppTypography.mono(fontSize: 12, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
