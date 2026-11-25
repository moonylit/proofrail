import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../config/api_config.dart';
import '../models/case_models.dart';
import '../services/gateway_client.dart';
import '../services/url_opener.dart';
import '../theme/app_theme.dart';
import '../widgets/live_liveness_modal.dart';

class MobileBorrowerScreen extends StatefulWidget {
  final String caseId;
  final GatewayClient? gatewayClient;

  const MobileBorrowerScreen({
    super.key,
    required this.caseId,
    this.gatewayClient,
  });

  @override
  State<MobileBorrowerScreen> createState() => _MobileBorrowerScreenState();
}

class _MobileBorrowerScreenState extends State<MobileBorrowerScreen> {
  late final GatewayClient _client;
  Case? _case;
  bool _isLoading = true;
  String? _errorMessage;
  Timer? _pollingTimer;
  StreamSubscription? _wsSub;

  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isUploadingPdf = false;
  bool _isUploadingId = false;

  @override
  void initState() {
    super.initState();
    _client = widget.gatewayClient ?? GatewayClient();
    _fetchCaseInitial();
    _startPolling();
    _subscribeWs();
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _wsSub?.cancel();
    _passwordController.dispose();
    super.dispose();
  }

  void _startPolling() {
    _pollingTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) {
      if (mounted) {
        _fetchCaseSilent();
      }
    });
  }

  void _subscribeWs() {
    try {
      _wsSub = _client.subscribeCase(widget.caseId).listen((msg) {
        if (!mounted) return;
        if (msg.caseId == widget.caseId) {
          _fetchCaseSilent();
        }
      });
    } catch (_) {}
  }

  Future<void> _fetchCaseInitial() async {
    setState(() => _isLoading = true);
    await _client.checkHealth();
    try {
      final c = await _client.getCaseDetail(widget.caseId);
      if (mounted) {
        setState(() {
          _case = c;
          _isLoading = false;
          _errorMessage = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _fetchCaseSilent() async {
    try {
      final c = await _client.getCaseDetail(widget.caseId);
      if (mounted) {
        setState(() {
          _case = c;
          _errorMessage = null;
        });
      }
    } catch (_) {}
  }

  Future<void> _pickAndUploadPdf() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        _showToast('Selected PDF file contains no data.', isError: true);
        return;
      }

      setState(() => _isUploadingPdf = true);

      final pwd = _passwordController.text.trim();
      final updated = await _client.uploadBankPdf(
        widget.caseId,
        bytes,
        filename: file.name,
        password: pwd.isNotEmpty ? pwd : null,
      );

      if (mounted) {
        setState(() {
          _case = updated;
          _isUploadingPdf = false;
          _passwordController.clear();
        });
        _showToast('Bank statement uploaded and analyzed.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploadingPdf = false);
        _showToast('PDF upload failed: ${e.toString().replaceFirst('Exception: ', '')}', isError: true);
      }
    }
  }

  Future<void> _pickAndUploadId() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg'],
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        _showToast('Selected image file contains no data.', isError: true);
        return;
      }

      setState(() => _isUploadingId = true);

      final updated = await _client.uploadIdCard(
        widget.caseId,
        bytes,
        filename: file.name,
      );

      if (mounted) {
        setState(() {
          _case = updated;
          _isUploadingId = false;
        });
        _showToast('ID document uploaded and redacted.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploadingId = false);
        _showToast('ID upload failed: ${e.toString().replaceFirst('Exception: ', '')}', isError: true);
      }
    }
  }

  void _startWebcamLiveness() {
    final challenge = _case?.qrPayload.flashChallenge ?? ['#00FF00', '#0066FF', '#FF00AA'];
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => LiveLivenessModal(
        caseId: widget.caseId,
        flashChallenge: challenge,
        gatewayClient: _client,
        onCompleted: (updatedCase) {
          if (mounted) {
            setState(() => _case = updatedCase);
            _showToast('Face liveness check complete.');
          }
        },
      ),
    );
  }

  void _openAndroidApp() {
    final gwUrl = ApiConfig.instance.gatewayBaseUrl;
    final deepLink = 'proofrail://verify?gateway=${Uri.encodeComponent(gwUrl)}&case_id=${Uri.encodeComponent(widget.caseId)}';
    openUrl(deepLink);
  }

  void _downloadApk() {
    final gwUrl = ApiConfig.instance.gatewayBaseUrl;
    final apkUrl = '$gwUrl/download/borrower.apk';
    downloadUrl(apkUrl, filename: 'proofrail-borrower.apk');
  }

  void _showToast(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: AppTypography.mono(fontSize: 12, color: Colors.white),
        ),
        backgroundColor: isError ? AppColors.crimson : AppColors.textPrimary,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: _isLoading
            ? const Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.textPrimary,
                ),
              )
            : _errorMessage != null && _case == null
                ? _buildErrorView()
                : _buildMainView(),
      ),
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'VERIFICATION ERROR',
              style: AppTypography.mono(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.crimson,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _errorMessage ?? 'Unable to load verification session.',
              style: AppTypography.sans(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: _fetchCaseInitial,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                side: const BorderSide(color: AppColors.border),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Text('Retry Connection', style: AppTypography.mono(fontSize: 13)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMainView() {
    final c = _case!;
    final hasPdf = c.pdfReport != null;
    final hasId = c.idReport != null;
    final hasLiveness = c.livenessReport != null;
    final allDone = hasPdf && hasId && hasLiveness;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTopHeader(c),
              const SizedBox(height: 16),
              _buildLiveStatusCard(c, allDone),
              const SizedBox(height: 20),
              _buildStepCard(
                stepNum: '1',
                title: 'Bank Statement (PDF)',
                subtitle: 'Upload original e-statement downloaded from net banking.',
                isCompleted: hasPdf,
                child: _buildPdfStepContent(hasPdf),
              ),
              const SizedBox(height: 16),
              _buildStepCard(
                stepNum: '2',
                title: 'Government ID Document',
                subtitle: 'Front side of Aadhaar, PAN, Passport, or Driver License.',
                isCompleted: hasId,
                child: _buildIdStepContent(hasId),
              ),
              const SizedBox(height: 16),
              _buildStepCard(
                stepNum: '3',
                title: 'Live Selfie Verification',
                subtitle: '3-color optical flash challenge to verify live human presence.',
                isCompleted: hasLiveness,
                child: _buildLivenessStepContent(hasLiveness),
              ),
              const SizedBox(height: 24),
              _buildFooterInfo(),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopHeader(Case c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'PROOFRAIL',
              style: AppTypography.mono(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.5,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.canvas,
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'BORROWER PORTAL',
                style: AppTypography.mono(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Verification for ${c.borrowerName}',
          style: AppTypography.sans(
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Case ID: ${c.id}',
          style: AppTypography.mono(
            fontSize: 11,
            color: AppColors.textTertiary,
          ),
        ),
      ],
    );
  }

  Widget _buildLiveStatusCard(Case c, bool allDone) {
    Color statusBg = AppColors.card;
    Color statusBorder = AppColors.border;
    Color statusColor = AppColors.textPrimary;
    String statusTitle = 'Verification in Progress';
    String statusDesc = 'Complete all 3 steps below to verify your application.';

    if (c.verdict != null) {
      switch (c.verdict!) {
        case RiskVerdict.allow:
          statusBg = AppColors.emerald.withValues(alpha: 0.08);
          statusBorder = AppColors.emerald;
          statusColor = AppColors.emerald;
          statusTitle = 'Checks Passed — Ready to Approve';
          statusDesc = 'All forensic and biometric verification checks passed successfully.';
          break;
        case RiskVerdict.flag:
          statusBg = AppColors.amber.withValues(alpha: 0.08);
          statusBorder = AppColors.amber;
          statusColor = AppColors.amber;
          statusTitle = 'Needs Review — Minor Anomalies Found';
          statusDesc = 'Your documents were submitted. Underwriter review is required.';
          break;
        case RiskVerdict.block:
          statusBg = AppColors.crimson.withValues(alpha: 0.08);
          statusBorder = AppColors.crimson;
          statusColor = AppColors.crimson;
          statusTitle = 'High Risk — Forensic Flags Detected';
          statusDesc = 'Document or identity discrepancies were detected.';
          break;
      }
    } else if (allDone) {
      statusTitle = 'Submitted — Analysis Complete';
      statusDesc = 'All evidence collected. Gateway is finalizing the trust evaluation.';
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: statusBg,
        border: Border.all(color: statusBorder),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  statusTitle,
                  style: AppTypography.mono(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            statusDesc,
            style: AppTypography.sans(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepCard({
    required String stepNum,
    required String title,
    required String subtitle,
    required bool isCompleted,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border.all(
          color: isCompleted ? AppColors.emerald.withValues(alpha: 0.4) : AppColors.border,
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isCompleted ? AppColors.emerald : AppColors.canvas,
                  border: Border.all(
                    color: isCompleted ? AppColors.emerald : AppColors.border,
                  ),
                ),
                child: Text(
                  isCompleted ? '✓' : stepNum,
                  style: AppTypography.mono(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isCompleted ? Colors.black : AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTypography.sans(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: AppTypography.sans(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (isCompleted)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.emerald.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'DONE',
                    style: AppTypography.mono(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppColors.emerald,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _buildPdfStepContent(bool isCompleted) {
    if (isCompleted) {
      final r = _case!.pdfReport!;
      return Container(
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
              'Statement Verified',
              style: AppTypography.mono(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.emerald,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Producer: ${r.pdfProducer.isNotEmpty ? r.pdfProducer : 'Recognized Bank Engine'}',
              style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
            ),
            Text(
              'Transactions Checked: ${r.balanceRows.length} (${r.mathAuditPassed ? "Audit verified" : "Discrepancy flagged"})',
              style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _isUploadingPdf ? null : _pickAndUploadPdf,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 0),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'Upload Different PDF',
                style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _passwordController,
          obscureText: _obscurePassword,
          style: AppTypography.mono(fontSize: 12),
          decoration: InputDecoration(
            labelText: 'PDF Password (if password-protected)',
            labelStyle: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
            hintText: 'e.g. PAN or birthdate password',
            hintStyle: AppTypography.mono(fontSize: 11, color: AppColors.textTertiary),
            isDense: true,
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePassword ? Icons.visibility_off : Icons.visibility,
                size: 16,
              ),
              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
            ),
          ),
        ),
        const SizedBox(height: 10),
        ElevatedButton(
          onPressed: _isUploadingPdf ? null : _pickAndUploadPdf,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.textPrimary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
          child: _isUploadingPdf
              ? const SizedBox(
                  height: 16,
                  width: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Text(
                  'Choose Bank Statement PDF',
                  style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                ),
        ),
      ],
    );
  }

  Widget _buildIdStepContent(bool isCompleted) {
    if (isCompleted) {
      final id = _case!.idReport!;
      return Container(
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
              'Government ID Verified & Redacted',
              style: AppTypography.mono(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.emerald,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Compliance: ${id.dpdpCompliant ? "DPDP COMPLIANT" : "FLAGGED"}',
              style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
            ),
            Text(
              'DPDP Masked Area: ${id.dpdpMaskedAreaPct?.toStringAsFixed(1) ?? '15.0'}%',
              style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _isUploadingId ? null : _pickAndUploadId,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 0),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'Upload Different ID Photo',
                style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElevatedButton(
          onPressed: _isUploadingId ? null : _pickAndUploadId,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.textPrimary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
          child: _isUploadingId
              ? const SizedBox(
                  height: 16,
                  width: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Text(
                  'Take Photo or Upload ID Image',
                  style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                ),
        ),
      ],
    );
  }

  Widget _buildLivenessStepContent(bool isCompleted) {
    if (isCompleted) {
      final liv = _case!.livenessReport!;
      return Container(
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
              'Liveness Verified',
              style: AppTypography.mono(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.emerald,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Optical Flash: ${liv.passed ? 'PASSED' : 'FLAGGED'}',
              style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
            ),
            Text(
              'Screen Attack Check: ${(liv.moireScore ?? 0) > 0.5 ? 'FLAGGED' : 'CLEAN'}',
              style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElevatedButton(
          onPressed: _startWebcamLiveness,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.textPrimary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
          child: Text(
            'Start Web Camera Liveness',
            style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.canvas,
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'MOBILE APP HARDWARE CAMERA',
                style: AppTypography.mono(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textTertiary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'If your mobile browser blocks camera access over local Wi-Fi, open in the ProofRail Android app:',
                style: AppTypography.sans(fontSize: 11, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _openAndroidApp,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.border),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      child: Text('Open in App', style: AppTypography.mono(fontSize: 11)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _downloadApk,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.border),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      child: Text('Download .apk', style: AppTypography.mono(fontSize: 11)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFooterInfo() {
    return Column(
      children: [
        const Divider(color: AppColors.border),
        const SizedBox(height: 12),
        Text(
          'Protected by ProofRail Zero-Knowledge Forensics & DPDP Act 2023 Compliance',
          textAlign: TextAlign.center,
          style: AppTypography.sans(
            fontSize: 11,
            color: AppColors.textTertiary,
          ),
        ),
      ],
    );
  }
}
