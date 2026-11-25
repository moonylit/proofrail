import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../models/case_models.dart';
import '../models/governance_models.dart';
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

  // Global Audit Chain
  bool _isVerifyingChain = false;
  ChainVerificationResult? _chainResult;
  String? _chainError;

  // JWKS Discovery
  bool _isLoadingJwks = false;
  JwksResponse? _jwksResult;
  String? _jwksError;

  // Revocations
  bool _isLoadingRevocations = false;
  List<RevocationRecord> _revocations = [];
  String? _revocationsError;

  @override
  void initState() {
    super.initState();
    _jsonController = TextEditingController();
    _fetchChainStatus();
    _fetchJwks();
    _fetchRevocations();
  }

  @override
  void dispose() {
    _jsonController.dispose();
    super.dispose();
  }

  Future<void> _fetchChainStatus() async {
    setState(() {
      _isVerifyingChain = true;
      _chainError = null;
    });
    try {
      final res = await widget.gatewayClient.verifyAuditChain();
      if (mounted) {
        setState(() {
          _chainResult = res;
          _isVerifyingChain = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _chainError = e.toString().replaceFirst('Exception: ', '');
          _isVerifyingChain = false;
        });
      }
    }
  }

  Future<void> _fetchJwks() async {
    setState(() {
      _isLoadingJwks = true;
      _jwksError = null;
    });
    try {
      final res = await widget.gatewayClient.getJwks();
      if (mounted) {
        setState(() {
          _jwksResult = res;
          _isLoadingJwks = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _jwksError = e.toString().replaceFirst('Exception: ', '');
          _isLoadingJwks = false;
        });
      }
    }
  }

  Future<void> _fetchRevocations() async {
    setState(() {
      _isLoadingRevocations = true;
      _revocationsError = null;
    });
    try {
      final res = await widget.gatewayClient.getRevocations();
      if (mounted) {
        setState(() {
          _revocations = res;
          _isLoadingRevocations = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _revocationsError = e.toString().replaceFirst('Exception: ', '');
          _isLoadingRevocations = false;
        });
      }
    }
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
      if (mounted) {
        setState(() {
          _jsonController.text = prettyString;
          _isLoadingLatest = false;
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
                        'Certificate & Tamper Verifier',
                        style: AppTypography.mono(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Verify that an approved ProofRail loan report has not been altered after issuance.',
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
                          'LOAN REPORT CERTIFICATE (JSON)',
                          style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          'DIGITAL SEAL: Ed25519 / PROOFRAIL-ATT',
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
                      maxLines: 10,
                      style: AppTypography.mono(fontSize: 12, color: AppColors.textPrimary),
                      decoration: InputDecoration(
                        hintText: 'Paste a ProofRail certificate JSON here or click "Load Latest Case Certificate" above...',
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
                          icon: const Icon(Icons.security_update_warning_outlined, size: 16, color: AppColors.crimson),
                          label: Text(
                            'Test Tampering (Edit 1 Char)',
                            style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.crimson),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.crimson,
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
            if (_verificationResult != null) ...[
              _buildResultCard(_verificationResult!),
              const SizedBox(height: 24),
            ],

            // Section 2: Global Audit Chain Verifier Card
            _buildChainVerifierCard(),
            const SizedBox(height: 24),

            // Section 3: Public JWKS Discovery Card
            _buildJwksCard(),
            const SizedBox(height: 24),

            // Section 4: Revocation Registry Table
            _buildRevocationsCard(),
          ],
        ),
      ),
    );
  }

  Widget _buildResultCard(VerifyTrustTokenResponse res) {
    final isRevoked = res.revoked;
    final isValid = res.isValid && !isRevoked;

    final color = isRevoked
        ? AppColors.crimson
        : (isValid ? AppColors.emerald : AppColors.crimson);
    final bgColor = isRevoked
        ? AppColors.crimsonLight
        : (isValid ? AppColors.emeraldLight : AppColors.crimsonLight);

    final statusText = isRevoked
        ? 'CERTIFICATE REVOKED — INVALIDATED IN REGISTRY'
        : (isValid
            ? 'CERTIFICATE AUTHENTIC — REPORT UNCHANGED'
            : 'VERIFICATION FAILED — TAMPERING DETECTED');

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
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: color.withValues(alpha: 0.3)),
                ),
                child: Text(
                  statusText,
                  style: AppTypography.mono(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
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
          if (res.tokenId != null) _resultRow('TOKEN IDENTIFIER', res.tokenId!),
          if (res.keyId != null) _resultRow('KEY IDENTIFIER', res.keyId!),
          if (res.policyId != null) _resultRow('POLICY PROFILE', res.policyId!),
          _resultRow('EMBEDDED VERDICT', res.verdict.toApiString()),
          _resultRow('SIGNED TIMESTAMP', Formatters.compactDateTime(res.signedAt)),
          _resultRow('CRYPTOGRAPHIC AUDIT NOTES', res.verificationNotes),
          if (isRevoked) ...[
            _resultRow('REVOCATION STATUS', 'PERMANENTLY REVOKED'),
            if (res.revocationReason != null) _resultRow('REVOCATION REASON', res.revocationReason!),
            if (res.revokedAt != null) _resultRow('REVOCATION TIMESTAMP', Formatters.compactDateTime(res.revokedAt!)),
          ],
        ],
      ),
    );
  }

  Widget _buildChainVerifierCard() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tamper-Proof Audit Trail',
                      style: AppTypography.mono(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Confirms no past case decision or record was silently edited in the database.',
                      style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _isVerifyingChain ? null : _fetchChainStatus,
                icon: _isVerifyingChain
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh, size: 14),
                label: Text('Verify Audit Trail', style: AppTypography.mono(fontSize: 11)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 16),
          if (_chainError != null)
            Text('Error: $_chainError', style: AppTypography.mono(fontSize: 11, color: AppColors.crimson))
          else if (_chainResult != null) ...[
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: _chainResult!.valid ? AppColors.emeraldLight : AppColors.crimsonLight,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: _chainResult!.valid
                          ? AppColors.emerald.withValues(alpha: 0.3)
                          : AppColors.crimson.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    _chainResult!.valid ? 'AUDIT TRAIL INTACT' : 'INTEGRITY COMPROMISED',
                    style: AppTypography.mono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _chainResult!.valid ? AppColors.emerald : AppColors.crimson,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Text(
                  'TOTAL RECORDS: ${_chainResult!.totalEntries}',
                  style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                Text(
                  'Verified: ${Formatters.compactDateTime(_chainResult!.verifiedAt)}',
                  style: AppTypography.mono(fontSize: 10, color: AppColors.textTertiary),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _resultRow(
              'LATEST BLOCK HASH',
              _chainResult!.headHash.isNotEmpty ? _chainResult!.headHash : 'GENESIS',
            ),
            if (_chainResult!.brokenAtSeq != null)
              _resultRow('BROKEN AT RECORD', '#${_chainResult!.brokenAtSeq}'),
            if (_chainResult!.reason != null && _chainResult!.reason!.isNotEmpty)
              _resultRow('AUDIT NOTE', _chainResult!.reason!),
          ],
        ],
      ),
    );
  }

  Widget _buildJwksCard() {
    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          title: Text(
            'Developer / Partner Bank Key (JWKS)',
            style: AppTypography.mono(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            'Public verification key endpoint (/.well-known/jwks.json) for external bank integration.',
            style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton.icon(
                onPressed: _isLoadingJwks ? null : _fetchJwks,
                icon: const Icon(Icons.vpn_key_outlined, size: 14),
                label: Text('Refresh Key', style: AppTypography.mono(fontSize: 11)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.expand_more, color: AppColors.textSecondary),
            ],
          ),
          children: [
            const Divider(height: 1, color: AppColors.border),
            const SizedBox(height: 14),
            if (_jwksError != null)
              Text('Error: $_jwksError', style: AppTypography.mono(fontSize: 11, color: AppColors.crimson))
            else if (_jwksResult != null && _jwksResult!.keys.isNotEmpty) ...[
              ..._jwksResult!.keys.map((k) {
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.canvas,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('KID: ${k.kid}',
                              style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700)),
                          const SizedBox(width: 12),
                          Text('KTY: ${k.kty}', style: AppTypography.mono(fontSize: 10, color: AppColors.textSecondary)),
                          const SizedBox(width: 8),
                          Text('CRV: ${k.crv}', style: AppTypography.mono(fontSize: 10, color: AppColors.textSecondary)),
                          const SizedBox(width: 8),
                          Text('USE: ${k.keyUse}', style: AppTypography.mono(fontSize: 10, color: AppColors.textSecondary)),
                          const SizedBox(width: 8),
                          Text('ALG: ${k.alg}', style: AppTypography.mono(fontSize: 10, color: AppColors.textSecondary)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      _resultRow('PUBLIC KEY (X)', k.x),
                      const SizedBox(height: 4),
                      _resultRow(
                        'RAW JWKS JSON',
                        const JsonEncoder.withIndent('  ').convert(_jwksResult!.toJson()),
                      ),
                    ],
                  ),
                );
              }),
            ] else ...[
              Text('No active public keys discovered.', style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRevocationsCard() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Revoked Certificates Registry',
                      style: AppTypography.mono(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Certificates invalidated due to post-approval fraud or compliance holds.',
                      style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _isLoadingRevocations ? null : _fetchRevocations,
                icon: const Icon(Icons.refresh, size: 14),
                label: Text('Refresh Registry', style: AppTypography.mono(fontSize: 11)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 16),
          if (_revocationsError != null)
            Text('Error: $_revocationsError', style: AppTypography.mono(fontSize: 11, color: AppColors.crimson))
          else if (_revocations.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: Text(
                  'No revoked tokens recorded in registry. All issued tokens are valid.',
                  style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
                ),
              ),
            )
          else ...[
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Table(
                columnWidths: const {
                  0: FlexColumnWidth(1.8),
                  1: FlexColumnWidth(1.5),
                  2: FlexColumnWidth(2.5),
                  3: FlexColumnWidth(1.4),
                  4: FlexColumnWidth(1.4),
                },
                children: [
                  TableRow(
                    decoration: const BoxDecoration(color: AppColors.canvas),
                    children: [
                      _th('Token ID'),
                      _th('Case ID'),
                      _th('Revocation Reason'),
                      _th('Revoked At'),
                      _th('Revoked By'),
                    ],
                  ),
                  ..._revocations.map((r) {
                    return TableRow(
                      children: [
                        _td(r.tokenId, bold: true, color: AppColors.crimson),
                        _td(r.caseId),
                        _td(r.reason),
                        _td(Formatters.compactDateTime(r.revokedAt)),
                        _td(r.revokedBy),
                      ],
                    );
                  }),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _th(String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Text(
        label,
        style: AppTypography.mono(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
      ),
    );
  }

  Widget _td(String value, {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Text(
        value,
        style: AppTypography.mono(
          fontSize: 10,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          color: color ?? AppColors.textPrimary,
        ),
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
              style: AppTypography.mono(fontSize: 11, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
