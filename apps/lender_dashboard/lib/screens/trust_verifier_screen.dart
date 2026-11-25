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
        orElse: () => throw Exception('No issued certificates found in active cases yet.'),
      );

      final tokenJson = signedCase.trustToken!.toJson();
      final prettyString = const JsonEncoder.withIndent('  ').convert(tokenJson);
      if (mounted) {
        setState(() {
          _jsonController.text = prettyString;
          _isLoadingLatest = false;
          _verificationResult = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Loaded certificate for Case ${signedCase.id}',
              style: AppTypography.mono(fontSize: 12, color: Colors.white),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingLatest = false;
          _parseError = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _verifyToken({bool mutateOneChar = false}) async {
    final rawText = _jsonController.text.trim();
    if (rawText.isEmpty) {
      setState(() => _parseError = 'Please paste a ProofRail certificate JSON or click "Load Latest Case Certificate".');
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
      if (tokenMap.containsKey('payload') && tokenMap['payload'] is Map) {
        final payload = Map<String, dynamic>.from(tokenMap['payload'] as Map);
        final currentBorrower = payload['borrower_id']?.toString() ?? 'BOR-000';
        payload['borrower_id'] = '${currentBorrower}_X';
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
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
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
                            'Verify Certificate',
                            style: AppTypography.mono(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Verify that an approved ProofRail loan report certificate has not been altered after issuance.',
                            style: AppTypography.sans(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    OutlinedButton.icon(
                      onPressed: _isLoadingLatest ? null : _loadLatestToken,
                      icon: const Icon(Icons.download_outlined, size: 15),
                      label: Text(
                        _isLoadingLatest ? 'Loading...' : 'Load Latest Case Certificate',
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

                // Certificate JSON Card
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
                              'LOAN REPORT CERTIFICATE (JSON)',
                              style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                            Text(
                              'DIGITAL SIGNATURE: Ed25519',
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
                            hintText:
                                'Paste a ProofRail certificate JSON here or click "Load Latest Case Certificate" above...',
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
                                  : const Icon(Icons.verified_outlined, size: 16, color: Colors.white),
                              label: Text(
                                'Verify Certificate',
                                style: AppTypography.mono(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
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
                              icon: const Icon(
                                Icons.security_update_warning_outlined,
                                size: 16,
                                color: AppColors.crimson,
                              ),
                              label: Text(
                                'Tamper 1 Char & Re-Verify',
                                style: AppTypography.mono(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.crimson,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.crimson,
                                side: BorderSide(color: AppColors.crimson.withValues(alpha: 0.5)),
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

                // Verification Result Banner & Details
                if (_verificationResult != null) _buildResultCard(_verificationResult!),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResultCard(VerifyTrustTokenResponse res) {
    final isValid = res.isValid && !res.revoked;
    final color = isValid ? AppColors.emerald : AppColors.crimson;
    final bgColor = isValid ? AppColors.emeraldLight : AppColors.crimsonLight;

    final statusText = isValid
        ? 'AUTHENTIC CERTIFICATE — NOT TAMPERED'
        : 'INVALID / TAMPERED CERTIFICATE';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: color.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                Icon(
                  isValid ? Icons.verified_outlined : Icons.gpp_bad_outlined,
                  size: 18,
                  color: color,
                ),
                const SizedBox(width: 10),
                Text(
                  statusText,
                  style: AppTypography.mono(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _resultRow('CASE ID', res.caseId),
          _resultRow('VERDICT', res.verdict.toApiString()),
          _resultRow('ISSUED AT', Formatters.compactDateTime(res.signedAt)),
          _resultRow('ISSUER', res.issuer),
          _resultRow('NOTES', res.verificationNotes),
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
              style: AppTypography.mono(fontSize: 11, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
