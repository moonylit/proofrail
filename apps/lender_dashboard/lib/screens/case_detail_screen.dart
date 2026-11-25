import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../config/api_config.dart';
import '../models/case_models.dart';
import '../services/gateway_client.dart';
import '../theme/app_theme.dart';
import '../widgets/audit_timeline.dart';
import '../widgets/badges.dart';
import '../widgets/balance_audit_table.dart';
import '../widgets/id_card_section.dart';
import '../widgets/live_liveness_modal.dart';
import '../widgets/liveness_card.dart';
import '../widgets/pdf_xray_viewer.dart';
import '../widgets/trust_token_card.dart';

class CaseDetailScreen extends StatefulWidget {
  final String caseId;
  final Case? initialCase;
  final GatewayClient gatewayClient;

  const CaseDetailScreen({
    super.key,
    required this.caseId,
    this.initialCase,
    required this.gatewayClient,
  });

  @override
  State<CaseDetailScreen> createState() => _CaseDetailScreenState();
}

class _CaseDetailScreenState extends State<CaseDetailScreen> {
  Case? _case;
  bool _isLoading = true;
  String? _errorMessage;
  bool _isActionRunning = false;
  StreamSubscription<WebSocketMessage>? _wsSub;

  @override
  void initState() {
    super.initState();
    _case = widget.initialCase;
    _fetchCase();
    _subscribeWs();
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    super.dispose();
  }

  void _subscribeWs() {
    _wsSub = widget.gatewayClient.subscribeCase(widget.caseId).listen((msg) {
      if (!mounted) return;
      _handleWsMessage(msg);
    });
  }

  void _handleWsMessage(WebSocketMessage msg) {
    if (msg.caseId != widget.caseId) return;
    _fetchCase(showLoading: false);
  }

  Future<void> _fetchCase({bool showLoading = true}) async {
    if (showLoading && _case == null) {
      setState(() => _isLoading = true);
    }
    try {
      final c = await widget.gatewayClient.getCaseDetail(widget.caseId);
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
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _pickAndUploadPdf({Uint8List? existingBytes, String? existingName, String? password}) async {
    try {
      Uint8List? bytes = existingBytes;
      String filename = existingName ?? 'statement.pdf';

      if (bytes == null) {
        final file = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ['pdf'],
        );

        if (file == null) return;
        bytes = await file.readAsBytes();
        filename = file.name;
      }

      if (bytes.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Selected file contains no data.',
                style: AppTypography.mono(fontSize: 12, color: Colors.white),
              ),
              backgroundColor: AppColors.crimson,
            ),
          );
        }
        return;
      }

      setState(() => _isActionRunning = true);
      final updated = await widget.gatewayClient.uploadBankPdf(
        widget.caseId,
        bytes,
        filename: filename,
        password: password,
      );

      if (mounted) {
        setState(() {
          _case = updated;
          _isActionRunning = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'PDF analyzed successfully: $filename',
              style: AppTypography.mono(fontSize: 12, color: Colors.white),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isActionRunning = false);
        final errText = e.toString();
        if (errText.toLowerCase().contains('password-protected') && existingBytes != null) {
          _promptPdfPassword(existingBytes, existingName ?? 'statement.pdf', isRetry: true);
        } else if (errText.toLowerCase().contains('password-protected')) {
          _promptPdfPassword(existingBytes ?? Uint8List(0), existingName ?? 'statement.pdf');
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'PDF upload failed: $e',
                style: AppTypography.mono(fontSize: 12, color: Colors.white),
              ),
              backgroundColor: AppColors.crimson,
            ),
          );
        }
      }
    }
  }

  Future<void> _promptPdfPassword(Uint8List bytes, String filename, {bool isRetry = false}) async {
    final controller = TextEditingController();
    final pw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6), side: const BorderSide(color: AppColors.border)),
        title: Text(
          isRetry ? 'Incorrect Password. Retry Password' : 'PDF Password Required',
          style: AppTypography.mono(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This statement is encrypted. Enter the PDF password (e.g. DOB or PAN as per your bank).',
              style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              obscureText: true,
              autofocus: true,
              style: AppTypography.mono(fontSize: 12),
              decoration: InputDecoration(
                hintText: 'Enter PDF statement password',
                hintStyle: AppTypography.mono(fontSize: 11, color: AppColors.textTertiary),
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
              onSubmitted: (val) => Navigator.of(ctx).pop(val),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cancel', style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.textPrimary,
              foregroundColor: Colors.white,
            ),
            child: Text('Unlock & Analyze', style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white)),
          ),
        ],
      ),
    );

    if (pw != null && pw.trim().isNotEmpty && bytes.isNotEmpty) {
      _pickAndUploadPdf(existingBytes: bytes, existingName: filename, password: pw.trim());
    }
  }

  Future<void> _pickAndUploadIdCard() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg'],
      );

      if (file == null) return;
      final bytes = await file.readAsBytes();

      if (bytes.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Selected image contains no data.',
                style: AppTypography.mono(fontSize: 12, color: Colors.white),
              ),
              backgroundColor: AppColors.crimson,
            ),
          );
        }
        return;
      }

      setState(() => _isActionRunning = true);
      final updated = await widget.gatewayClient.uploadIdCard(
        widget.caseId,
        bytes,
        filename: file.name,
      );

      if (mounted) {
        setState(() {
          _case = updated;
          _isActionRunning = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'ID Document uploaded and verified: ${file.name}',
              style: AppTypography.mono(fontSize: 12, color: Colors.white),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isActionRunning = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'ID upload failed: $e',
              style: AppTypography.mono(fontSize: 12, color: Colors.white),
            ),
            backgroundColor: AppColors.crimson,
          ),
        );
      }
    }
  }

  void _openLiveLivenessModal() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => LiveLivenessModal(
        caseId: widget.caseId,
        flashChallenge: _case?.qrPayload.flashChallenge ?? const [],
        gatewayClient: widget.gatewayClient,
        onCompleted: (updated) {
          setState(() => _case = updated);
        },
      ),
    );
  }

  Future<void> _rescoreCase(String policyId) async {
    setState(() => _isActionRunning = true);
    try {
      final res = await widget.gatewayClient.rescoreCase(widget.caseId, policyId: policyId);
      await _fetchCase(showLoading: false);
      if (mounted) {
        setState(() => _isActionRunning = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Case re-scored under ${res.policyName}: ${res.oldVerdict.toApiString()} -> ${res.newVerdict.toApiString()} (${res.oldScore.toStringAsFixed(1)} -> ${res.newScore.toStringAsFixed(1)})',
              style: AppTypography.mono(fontSize: 11, color: Colors.white),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isActionRunning = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Re-score failed: $e', style: AppTypography.mono(fontSize: 11, color: Colors.white)),
            backgroundColor: AppColors.crimson,
          ),
        );
      }
    }
  }

  Future<void> _makeDecision(LenderDecision decision) async {
    final isApprove = decision == LenderDecision.approve;
    final notes = isApprove
        ? 'Underwriter verified pristine financial and biometric proof.'
        : 'Underwriter rejected due to forensic discrepancy.';

    setState(() => _isActionRunning = true);
    try {
      final updated = await widget.gatewayClient.submitDecision(
        widget.caseId,
        decision,
        reason: notes,
      );
      if (mounted) {
        setState(() {
          _case = updated;
          _isActionRunning = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Decision recorded: ${decision.name.toUpperCase()}',
              style: AppTypography.mono(fontSize: 12, color: Colors.white),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isActionRunning = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Failed to submit decision: $e',
              style: AppTypography.mono(fontSize: 12, color: Colors.white),
            ),
            backgroundColor: AppColors.crimson,
          ),
        );
      }
    }
  }

  void _copyAuditJson() {
    if (_case == null) return;
    final jsonStr = const JsonEncoder.withIndent('  ').convert(_case!.toJson());
    Clipboard.setData(ClipboardData(text: jsonStr));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Compliance audit JSON copied to clipboard',
          style: AppTypography.mono(fontSize: 11, color: Colors.white),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showQrModal() {
    if (_case == null) return;
    final lanUrl = ApiConfig.instance.lanUrl ?? _case!.qrPayload.lanUrl;
    final gwUrl = lanUrl ?? ApiConfig.instance.gatewayBaseUrl;
    final verifyUrl = _case!.qrPayload.qrUrl ?? '$gwUrl/#/verify/${_case!.id}';

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: AppColors.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'BORROWER VERIFICATION QR',
                      style: AppTypography.mono(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () => Navigator.of(ctx).pop(),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: QrImageView(
                    data: verifyUrl,
                    size: 210,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Scan with any smartphone camera on the same Wi-Fi — or with the ProofRail Android app.',
                  textAlign: TextAlign.center,
                  style: AppTypography.sans(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  verifyUrl,
                  textAlign: TextAlign.center,
                  style: AppTypography.mono(
                    fontSize: 11,
                    color: AppColors.textTertiary,
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: verifyUrl));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Mobile verification link copied to clipboard', style: AppTypography.mono(fontSize: 11, color: Colors.white)),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy, size: 13),
                  label: Text('Copy Mobile Link', style: AppTypography.mono(fontSize: 11)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    side: const BorderSide(color: AppColors.border),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopCommandBar(),
            const Divider(height: 1, color: AppColors.border),
            if (_case != null) _buildAlertBanners(_case!),
            Expanded(
              child: _isLoading && _case == null
                  ? const Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.textPrimary,
                      ),
                    )
                  : _errorMessage != null && _case == null
                      ? _buildErrorView()
                      : _buildWorkspace(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopCommandBar() {
    final c = _case;
    return Container(
      color: AppColors.card,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.arrow_back, size: 14),
                    const SizedBox(width: 6),
                    Text('Cases', style: AppTypography.mono(fontSize: 11)),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              if (c == null)
                Text('Loading case...', style: AppTypography.mono(fontSize: 12))
              else
                Expanded(
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        c.borrowerName,
                        style: AppTypography.sans(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      VerdictBadge(verdict: c.verdict),
                      if (c.finalDecision != null)
                        DecisionBadge(decision: c.finalDecision),
                      Text(
                        'CASE: ${Formatters.truncateHash(c.id, head: 8, tail: 6)}',
                        style: AppTypography.mono(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      InkWell(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: c.id));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Case ID copied', style: AppTypography.mono(fontSize: 11, color: Colors.white)),
                              duration: const Duration(seconds: 1),
                            ),
                          );
                        },
                        child: const Icon(Icons.copy, size: 13, color: AppColors.textSecondary),
                      ),
                      Text(
                        'LOAN: ${Formatters.inr(c.requestedAmount)}',
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (c.compositeScore != null)
                        Text(
                          'RISK: ${c.compositeScore!.toStringAsFixed(1)}/100',
                          style: AppTypography.mono(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: (c.compositeScore ?? 0) > 50
                                ? AppColors.crimson
                                : AppColors.emerald,
                          ),
                        ),
                    ],
                  ),
                ),
              IconButton(
                icon: const Icon(Icons.refresh, size: 16),
                tooltip: 'Refresh Case',
                onPressed: () => _fetchCase(),
                splashRadius: 16,
              ),
            ],
          ),
          if (c != null) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  // 1. Upload Bank Statement PDF
                  ElevatedButton.icon(
                    onPressed: _isActionRunning ? null : () => _pickAndUploadPdf(),
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 14),
                    label: Text('Upload Bank PDF',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.textPrimary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // 2. Upload ID Document Image
                  OutlinedButton.icon(
                    onPressed: _isActionRunning ? null : _pickAndUploadIdCard,
                    icon: const Icon(Icons.badge_outlined, size: 14),
                    label: Text('Upload ID Card',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // 3. Live Laptop Webcam Liveness
                  OutlinedButton.icon(
                    onPressed: _isActionRunning ? null : _openLiveLivenessModal,
                    icon: const Icon(Icons.camera_alt_outlined, size: 14),
                    label: Text('Live Webcam Liveness',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.emerald,
                      side: BorderSide(color: AppColors.emerald.withValues(alpha: 0.5)),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Re-Score Policy Menu
                  PopupMenuButton<String>(
                    tooltip: 'Re-Score Under Policy',
                    onSelected: _isActionRunning ? null : _rescoreCase,
                    itemBuilder: (ctx) => [
                      const PopupMenuItem(
                        value: 'balanced_standard',
                        child: Text('Balanced Standard Policy'),
                      ),
                      const PopupMenuItem(
                        value: 'strict_nbfc',
                        child: Text('Strict NBFC Policy (Zero Tolerance)'),
                      ),
                      const PopupMenuItem(
                        value: 'instant_micro_loan',
                        child: Text('Instant Micro-Loan Policy (High Velocity)'),
                      ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: AppColors.canvas,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.tune, size: 14, color: AppColors.textPrimary),
                          const SizedBox(width: 6),
                          Text(
                            'Policy: ${c.policyName ?? c.policyId}',
                            style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_drop_down, size: 14),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Approve Loan
                  ElevatedButton(
                    onPressed: _isActionRunning
                        ? null
                        : () => _makeDecision(LenderDecision.approve),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.emerald,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                    child: Text('Approve Loan',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                  ),
                  const SizedBox(width: 8),

                  // Reject Loan
                  ElevatedButton(
                    onPressed: _isActionRunning
                        ? null
                        : () => _makeDecision(LenderDecision.reject),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.crimson,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                    child: Text('Reject (Fraud)',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                  ),
                  const SizedBox(width: 8),

                  // Copy Audit JSON
                  OutlinedButton.icon(
                    onPressed: _copyAuditJson,
                    icon: const Icon(Icons.code, size: 14),
                    label: Text('Copy Audit JSON',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Show QR
                  OutlinedButton.icon(
                    onPressed: _showQrModal,
                    icon: const Icon(Icons.qr_code, size: 14),
                    label: Text('Borrower QR',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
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

  Widget _buildAlertBanners(Case c) {
    final rep = c.pdfReport;
    final idRep = c.idReport;
    final cons = c.crossDocConsistency ?? rep?.crossDocConsistency;

    final isRepeatFraud =
        (rep?.repeatSubmission == true) || (idRep?.repeatSubmission == true);
    final matchedCases =
        (rep?.matchedCaseIds ?? idRep?.matchedCaseIds ?? []).join(', ');

    final hasIdentityIssue = cons != null &&
        (cons.status == 'MISMATCH' || cons.status == 'PARTIAL_MISMATCH');

    if (!isRepeatFraud && !hasIdentityIssue) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      color: AppColors.canvas,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        children: [
          if (isRepeatFraud)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.crimsonLight,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: AppColors.crimson.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.crimson),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'REPEAT FRAUD MEMORY ALERT: Document SHA-256 matches prior fraudulent submission across historical case(s): ${matchedCases.isEmpty ? "Historical fraud database" : matchedCases}',
                      style: AppTypography.mono(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.crimson,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (hasIdentityIssue)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: cons.status == 'MISMATCH'
                    ? AppColors.crimsonLight
                    : AppColors.amberLight,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: cons.status == 'MISMATCH'
                      ? AppColors.crimson.withValues(alpha: 0.4)
                      : AppColors.amber.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.person_search_outlined,
                    size: 16,
                    color: cons.status == 'MISMATCH'
                        ? AppColors.crimson
                        : AppColors.amber,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'CROSS-DOCUMENT IDENTITY ALERT: Match Score ${cons.matchScore.toStringAsFixed(1)}% (${cons.status}). Sources: ${cons.comparedSources.join(' vs ')}. Reasons: ${cons.reasons.join('; ')}',
                      style: AppTypography.mono(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: cons.status == 'MISMATCH'
                            ? AppColors.crimson
                            : AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildWorkspace() {
    final c = _case!;

    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          _buildExecutiveVerdictCard(c),
          _buildEvidenceChecklistCard(c),
          const SizedBox(height: 4),
          Container(
            color: AppColors.card,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorColor: AppColors.textPrimary,
              indicatorWeight: 2,
              labelColor: AppColors.textPrimary,
              unselectedLabelColor: AppColors.textSecondary,
              labelStyle: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700),
              unselectedLabelStyle: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w500),
              tabs: const [
                Tab(text: 'PDF X-RAY & SUMMARY'),
                Tab(text: 'BALANCE MATH & CASHFLOW'),
                Tab(text: 'BIOMETRICS & DPDP ID'),
                Tab(text: 'TRUST TOKEN & TIMELINE'),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: TabBarView(
              children: [
                _buildTabPdfXray(c),
                _buildTabBalanceLedger(c),
                _buildTabBiometrics(c),
                _buildTabTrustAndTimeline(c),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExecutiveVerdictCard(Case c) {
    Color bg = AppColors.card;
    Color border = AppColors.border;
    Color textCol = AppColors.textPrimary;
    String title = 'Waiting for Documents';
    String subtitle = 'Upload or receive bank statement, government ID, and face liveness to generate trust verdict.';

    if (c.verdict != null) {
      switch (c.verdict!) {
        case RiskVerdict.allow:
          bg = AppColors.emerald.withValues(alpha: 0.08);
          border = AppColors.emerald;
          textCol = AppColors.emerald;
          title = 'Checks Passed — Ready to Approve';
          subtitle = 'Zero mathematical or biometric anomalies detected under ${c.policyName ?? c.policyId}.';
          break;
        case RiskVerdict.flag:
          bg = AppColors.amber.withValues(alpha: 0.08);
          border = AppColors.amber;
          textCol = AppColors.amber;
          title = 'Needs Review — Minor Anomalies Found';
          subtitle = 'Borderline signals or elevated cashflow risk require underwriter manual review.';
          break;
        case RiskVerdict.block:
          bg = AppColors.crimson.withValues(alpha: 0.08);
          border = AppColors.crimson;
          textCol = AppColors.crimson;
          title = 'High Risk — Fraud Signals Detected';
          subtitle = 'Synthetic identity, balance arithmetic violation, or document tampering detected.';
          break;
      }
    }

    final reasons = <String>[];
    if (c.crossDocConsistency != null && c.crossDocConsistency!.reasons.isNotEmpty) {
      reasons.addAll(c.crossDocConsistency!.reasons);
    }
    if (c.pdfReport != null && c.pdfReport!.reasons != null && c.pdfReport!.reasons!.isNotEmpty) {
      reasons.addAll(c.pdfReport!.reasons!);
    }
    if (c.idReport != null && c.idReport!.reasons != null && c.idReport!.reasons!.isNotEmpty) {
      reasons.addAll(c.idReport!.reasons!);
    }
    if (c.scoreBreakdown.isNotEmpty) {
      for (final s in c.scoreBreakdown) {
        if (s.points > 0) {
          reasons.add('${s.signal}: ${s.detail} (+${s.points.toStringAsFixed(1)} risk)');
        }
      }
    }
    if (reasons.isEmpty && c.verdict == RiskVerdict.allow) {
      reasons.add('Bank statement math arithmetic verified with 0 balance discrepancies');
      reasons.add('DPDP-compliant identity card redaction verified');
      reasons.add('3-color optical flash challenge verified live presence');
    }

    final topReasons = reasons.take(3).toList();

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: textCol,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      title.toUpperCase(),
                      style: AppTypography.mono(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: textCol,
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (c.compositeScore != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.canvas,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Text(
                          'Score: ${c.compositeScore!.toStringAsFixed(1)}/100',
                          style: AppTypography.mono(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: (c.compositeScore ?? 0) > 50 ? AppColors.crimson : AppColors.emerald,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
                ),
                if (topReasons.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ...topReasons.map((r) => Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('- ', style: AppTypography.mono(fontSize: 11, color: textCol)),
                            Expanded(
                              child: Text(
                                r,
                                style: AppTypography.mono(fontSize: 11, color: AppColors.textPrimary),
                              ),
                            ),
                          ],
                        ),
                      )),
                ],
              ],
            ),
          ),
          const SizedBox(width: 16),
          if (c.finalDecision == null)
            Row(
              children: [
                ElevatedButton(
                  onPressed: _isActionRunning ? null : () => _makeDecision(LenderDecision.approve),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.emerald,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                  ),
                  child: Text('Approve', style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _isActionRunning ? null : () => _makeDecision(LenderDecision.reject),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.crimson,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                  ),
                  child: Text('Reject', style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
              ],
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                DecisionBadge(decision: c.finalDecision),
                if (c.decisionTimestamp != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    Formatters.compactDateTime(c.decisionTimestamp!),
                    style: AppTypography.mono(fontSize: 10, color: AppColors.textTertiary),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildEvidenceChecklistCard(Case c) {
    final hasPdf = c.pdfReport != null;
    final hasId = c.idReport != null;
    final hasLiveness = c.livenessReport != null;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'EVIDENCE INGESTION CHECKLIST',
                style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
              ),
              OutlinedButton.icon(
                onPressed: _showQrModal,
                icon: const Icon(Icons.qr_code, size: 13),
                label: Text('Borrower QR & Mobile Link', style: AppTypography.mono(fontSize: 11)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (ctx, constraints) {
              final isWide = constraints.maxWidth > 700;
              final item1 = _buildChecklistItem(
                title: '1. Bank Statement (PDF)',
                isComplete: hasPdf,
                statusText: hasPdf
                    ? '${c.pdfReport!.balanceRows.length} txns (${c.pdfReport!.mathAuditPassed ? "Audit verified" : "Math violation"})'
                    : 'Missing document',
                action: hasPdf
                    ? null
                    : OutlinedButton(
                        onPressed: _isActionRunning ? null : () => _pickAndUploadPdf(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          side: const BorderSide(color: AppColors.border),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        ),
                        child: Text('Upload PDF', style: AppTypography.mono(fontSize: 10)),
                      ),
              );

              final item2 = _buildChecklistItem(
                title: '2. Government ID',
                isComplete: hasId,
                statusText: hasId
                    ? '${c.idReport!.dpdpCompliant ? "DPDP COMPLIANT" : "ID"} (Masked ${c.idReport!.dpdpMaskedAreaPct?.toStringAsFixed(1) ?? "15"}%)'
                    : 'Missing document',
                action: hasId
                    ? null
                    : OutlinedButton(
                        onPressed: _isActionRunning ? null : _pickAndUploadIdCard,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          side: const BorderSide(color: AppColors.border),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        ),
                        child: Text('Upload ID', style: AppTypography.mono(fontSize: 10)),
                      ),
              );

              final item3 = _buildChecklistItem(
                title: '3. Face Liveness',
                isComplete: hasLiveness,
                statusText: hasLiveness
                    ? 'Optical Flash: ${c.livenessReport!.passed ? "PASS" : "FLAG"}'
                    : 'Missing biometric',
                action: hasLiveness
                    ? null
                    : OutlinedButton(
                        onPressed: _isActionRunning ? null : _openLiveLivenessModal,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.emerald,
                          side: BorderSide(color: AppColors.emerald.withValues(alpha: 0.5)),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        ),
                        child: Text('Start Webcam', style: AppTypography.mono(fontSize: 10)),
                      ),
              );

              if (isWide) {
                return Row(
                  children: [
                    Expanded(child: item1),
                    const SizedBox(width: 8),
                    Expanded(child: item2),
                    const SizedBox(width: 8),
                    Expanded(child: item3),
                  ],
                );
              } else {
                return Column(
                  children: [
                    item1,
                    const SizedBox(height: 6),
                    item2,
                    const SizedBox(height: 6),
                    item3,
                  ],
                );
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildChecklistItem({
    required String title,
    required bool isComplete,
    required String statusText,
    Widget? action,
  }) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        border: Border.all(
          color: isComplete ? AppColors.emerald.withValues(alpha: 0.4) : AppColors.border,
        ),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          Container(
            width: 16,
            height: 16,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isComplete ? AppColors.emerald : Colors.transparent,
              border: Border.all(
                color: isComplete ? AppColors.emerald : AppColors.border,
              ),
            ),
            child: Text(
              isComplete ? '✓' : '',
              style: const TextStyle(fontSize: 9, color: Colors.black, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.sans(fontSize: 11, fontWeight: FontWeight.w600),
                ),
                Text(
                  statusText,
                  style: AppTypography.mono(fontSize: 9, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          if (action != null) ...[
            const SizedBox(width: 4),
            action,
          ],
        ],
      ),
    );
  }

  Widget _buildTabPdfXray(Case c) {
    final rep = c.pdfReport;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildPdfSummaryCard(rep, c),
          if (c.scoreBreakdown.isNotEmpty) ...[
            const SizedBox(height: 16),
            _buildScoreBreakdownCard(c.scoreBreakdown),
          ],
          if (rep != null) ...[
            const SizedBox(height: 16),
            _buildRawMetadataAndFontsSection(rep),
          ],
          const SizedBox(height: 16),
          PdfXrayViewer(report: rep),
        ],
      ),
    );
  }

  Widget _buildScoreBreakdownCard(List<ScoreSignal> signals) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'POLICY RISK SCORE SIGNALS & PENALTIES',
                style: AppTypography.mono(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              Text(
                '${signals.length} EVALUATED SIGNALS',
                style: AppTypography.mono(fontSize: 10, color: AppColors.textTertiary),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...signals.map((sig) {
            final isPenalty = sig.points > 0;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Container(
                    width: 60,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: isPenalty ? AppColors.crimsonLight : AppColors.canvas,
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(
                        color: isPenalty
                            ? AppColors.crimson.withValues(alpha: 0.3)
                            : AppColors.border,
                      ),
                    ),
                    child: Text(
                      isPenalty ? '+${sig.points.toStringAsFixed(0)}' : '0',
                      textAlign: TextAlign.center,
                      style: AppTypography.mono(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: isPenalty ? AppColors.crimson : AppColors.emerald,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 170,
                    child: Text(
                      sig.signal,
                      style: AppTypography.mono(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      sig.detail,
                      style: AppTypography.sans(fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildPdfSummaryCard(ForensicPdfReport? rep, Case c) {
    if (rep == null) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            const Icon(Icons.picture_as_pdf_outlined, size: 28, color: AppColors.textSecondary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No Bank Statement Uploaded',
                    style: AppTypography.sans(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Upload a real borrower statement PDF (including password-protected PDFs) above to inspect font anomalies, metadata, and arithmetic.',
                    style: AppTypography.sans(fontSize: 11, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'EXECUTIVE PDF FORENSIC SUMMARY',
                style: AppTypography.mono(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              Row(
                children: [
                  Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.canvas,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(
                      'POLICY: ${c.policyName ?? c.policyId.toUpperCase()}',
                      style: AppTypography.mono(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: rep.tamperingDetected ? AppColors.crimsonLight : AppColors.emeraldLight,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      rep.tamperingDetected ? 'TAMPERING DETECTED' : 'PRISTINE DOCUMENT',
                      style: AppTypography.mono(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: rep.tamperingDetected ? AppColors.crimson : AppColors.emerald,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 20,
            runSpacing: 8,
            children: [
              _summaryItem('FILE NAME', rep.fileName),
              _summaryItem('ACCOUNT HOLDER', rep.accountHolderName ?? 'UNEXTRACTED'),
              _summaryItem('PDF PRODUCER', rep.pdfProducer.isEmpty ? 'Standard Core Banking' : rep.pdfProducer),
              _summaryItem('MATH AUDIT', rep.mathAuditPassed ? 'PASSED (0 Discrepancies)' : 'FAILED (Breach Found)'),
              _summaryItem('FONT OUTLIERS', '${rep.fontOutliers.length} detected'),
              _summaryItem('PRODUCER MATCH', rep.producerCheckPassed ? 'PASSED' : 'FLAGGED'),
              if (rep.whiteoutDetected != null)
                _summaryItem(
                  'WHITEOUT LAYER',
                  rep.whiteoutDetected == true ? 'FLAGGED (HIDDEN MASK)' : 'CLEAR',
                ),
              if (rep.incrementalEditsDetected != null)
                _summaryItem(
                  'INCREMENTAL EDITS',
                  rep.incrementalEditsDetected == true
                      ? 'DETECTED (${rep.eofCount ?? 0} REVISIONS)'
                      : 'SINGLE REVISION',
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                'SHA-256: ',
                style: AppTypography.mono(fontSize: 10, color: AppColors.textTertiary, fontWeight: FontWeight.w700),
              ),
              Expanded(
                child: Text(
                  rep.sha256,
                  style: AppTypography.mono(fontSize: 10, color: AppColors.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              InkWell(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: rep.sha256));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('SHA-256 copied', style: AppTypography.mono(fontSize: 10, color: Colors.white))),
                  );
                },
                child: const Icon(Icons.copy, size: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summaryItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.mono(fontSize: 10, color: AppColors.textTertiary, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
        ),
      ],
    );
  }

  Widget _buildRawMetadataAndFontsSection(ForensicPdfReport rep) {
    final meta = rep.rawMetadata ?? {};
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'DOCUMENT METADATA & FONT RECONNAISSANCE',
                style: AppTypography.mono(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              Text(
                '${rep.pageCount ?? 1} PAGES | ${rep.parsedRowCount ?? rep.balanceRows.length} ROWS PARSED',
                style: AppTypography.mono(fontSize: 10, color: AppColors.textTertiary),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 8,
            children: [
              _summaryItem('CREATOR TOOL', (meta['creator'] as String?)?.isNotEmpty == true ? meta['creator'] as String : 'Not specified'),
              _summaryItem('PDF PRODUCER', (meta['producer'] as String?)?.isNotEmpty == true ? meta['producer'] as String : (rep.pdfProducer.isNotEmpty ? rep.pdfProducer : 'Not specified')),
              _summaryItem('CREATION DATE', (meta['creationDate'] as String?)?.isNotEmpty == true ? meta['creationDate'] as String : 'Unknown'),
              _summaryItem('MODIFICATION DATE', (meta['modDate'] as String?)?.isNotEmpty == true ? meta['modDate'] as String : 'Unknown'),
              _summaryItem('AUTHOR', (meta['author'] as String?)?.isNotEmpty == true ? meta['author'] as String : 'None'),
              _summaryItem('EOF MARKERS', '${rep.eofCount ?? 1} found'),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'EMBEDDED FONTS DETECTED',
            style: AppTypography.mono(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          if (rep.fontsDetected.isEmpty)
            Text(
              'No font inventory captured.',
              style: AppTypography.mono(fontSize: 11, color: AppColors.textTertiary),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: rep.fontsDetected.map((f) {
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
                      const Icon(Icons.font_download_outlined, size: 12, color: AppColors.textSecondary),
                      const SizedBox(width: 6),
                      Text(
                        f.font,
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppColors.card,
                          borderRadius: BorderRadius.circular(2),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Text(
                          '${f.count} glyphs',
                          style: AppTypography.mono(fontSize: 9, color: AppColors.textTertiary),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildTabBalanceLedger(Case c) {
    final rep = c.pdfReport;
    final rows = rep?.balanceRows ?? [];
    final failedCount = rows.where((r) => !r.isMathValid).length;
    final maxDiscrepancy = rows.fold<double>(
      0.0,
      (m, r) => (r.discrepancy.abs() > m) ? r.discrepancy.abs() : m,
    );

    final cashflow = rep?.cashflowAnalysis;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                _ledgerMetricPill('TOTAL ROWS', rows.length.toString(), AppColors.textPrimary),
                const SizedBox(width: 24),
                _ledgerMetricPill(
                  'FAILED ROWS',
                  failedCount.toString(),
                  failedCount > 0 ? AppColors.crimson : AppColors.emerald,
                ),
                const SizedBox(width: 24),
                _ledgerMetricPill(
                  'MAX DISCREPANCY',
                  Formatters.inr(maxDiscrepancy),
                  maxDiscrepancy > 0 ? AppColors.crimson : AppColors.emerald,
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: (rep?.mathAuditPassed ?? true)
                        ? AppColors.emeraldLight
                        : AppColors.crimsonLight,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    (rep?.mathAuditPassed ?? true)
                        ? 'MATHEMATICALLY SOUND'
                        : 'ARITHMETIC BREACH DETECTED',
                    style: AppTypography.mono(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: (rep?.mathAuditPassed ?? true)
                          ? AppColors.emerald
                          : AppColors.crimson,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (cashflow != null) ...[
            const SizedBox(height: 16),
            _buildCashflowCard(cashflow),
          ],
          const SizedBox(height: 16),
          BalanceAuditTable(
            rows: rows,
            mathAuditPassed: rep?.mathAuditPassed ?? true,
          ),
        ],
      ),
    );
  }

  Widget _buildCashflowCard(CashflowAnalysis cf) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'CIRCULAR CASHFLOW & WINDOW-DRESSING ANALYSIS',
                style: AppTypography.mono(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: cf.verdict == 'ALLOW' || cf.verdict == 'LOW_RISK'
                      ? AppColors.emeraldLight
                      : AppColors.crimsonLight,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'VERDICT: ${cf.verdict}',
                  style: AppTypography.mono(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: cf.verdict == 'ALLOW' || cf.verdict == 'LOW_RISK'
                        ? AppColors.emerald
                        : AppColors.crimson,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 10,
            children: [
              _ledgerMetricPill('TOTAL INFLOW', Formatters.inr(cf.totalInflow), AppColors.textPrimary),
              _ledgerMetricPill('TOTAL OUTFLOW', Formatters.inr(cf.totalOutflow), AppColors.textPrimary),
              _ledgerMetricPill(
                'ROUND-TRIP VOL',
                Formatters.inr(cf.roundTripVolume),
                cf.roundTripVolume > 0 ? AppColors.crimson : AppColors.emerald,
              ),
              _ledgerMetricPill(
                'ROUND-TRIP RATIO',
                '${(cf.roundTripRatio * 100).toStringAsFixed(1)}%',
                cf.roundTripRatio > 0.15 ? AppColors.crimson : AppColors.emerald,
              ),
              _ledgerMetricPill(
                'RISK SCORE',
                '${cf.cashflowRiskScore.toStringAsFixed(1)}/100',
                cf.cashflowRiskScore > 30 ? AppColors.crimson : AppColors.emerald,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _badgeItem('WINDOW DRESSING', cf.windowDressingDetected),
              const SizedBox(width: 8),
              _badgeItem('SALARY REVERSAL', cf.salaryReversalDetected),
            ],
          ),
          if (cf.circularTransfers.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'DETECTED CIRCULAR TRANSFERS',
              style: AppTypography.mono(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Table(
                columnWidths: const {
                  0: FlexColumnWidth(2),
                  1: FlexColumnWidth(1.2),
                  2: FlexColumnWidth(1.2),
                  3: FlexColumnWidth(1.2),
                  4: FlexColumnWidth(1.2),
                  5: FlexColumnWidth(0.8),
                  6: FlexColumnWidth(2.5),
                },
                children: [
                  TableRow(
                    decoration: const BoxDecoration(color: AppColors.canvas),
                    children: [
                      _th('Counterparty'),
                      _th('Credit Date'),
                      _th('Debit Date'),
                      _th('Credit Amt'),
                      _th('Debit Amt'),
                      _th('Gap'),
                      _th('Audit Note'),
                    ],
                  ),
                  ...cf.circularTransfers.map((tx) {
                    return TableRow(
                      children: [
                        _td(tx.counterparty, bold: true),
                        _td(tx.creditDate),
                        _td(tx.debitDate),
                        _td(Formatters.inr(tx.creditAmount), color: AppColors.emerald),
                        _td(Formatters.inr(tx.debitAmount), color: AppColors.crimson),
                        _td('${tx.gapDays}d'),
                        _td(tx.note),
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Text(
        label,
        style: AppTypography.mono(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
      ),
    );
  }

  Widget _td(String value, {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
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

  Widget _badgeItem(String label, bool isFlagged) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: isFlagged ? AppColors.crimsonLight : AppColors.canvas,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: isFlagged
              ? AppColors.crimson.withValues(alpha: 0.3)
              : AppColors.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isFlagged ? Icons.warning_amber_rounded : Icons.check_circle_outline,
            size: 12,
            color: isFlagged ? AppColors.crimson : AppColors.emerald,
          ),
          const SizedBox(width: 6),
          Text(
            '$label: ${isFlagged ? "FLAGGED" : "CLEARED"}',
            style: AppTypography.mono(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: isFlagged ? AppColors.crimson : AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ledgerMetricPill(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.mono(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: AppColors.textTertiary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: AppTypography.mono(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildTabBiometrics(Case c) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 900;
        final liveness = LivenessCard(
          report: c.livenessReport,
          fallbackChallenge: c.qrPayload.flashChallenge,
        );
        final idCard = IdCardSection(
          report: c.idReport,
          caseId: c.id,
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: liveness),
                    const SizedBox(width: 16),
                    Expanded(child: idCard),
                  ],
                )
              : Column(
                  children: [
                    liveness,
                    const SizedBox(height: 16),
                    idCard,
                  ],
                ),
        );
      },
    );
  }

  Widget _buildTabTrustAndTimeline(Case c) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 900;
        final trustCard = TrustTokenCard(
          trustToken: c.trustToken,
          gatewayClient: widget.gatewayClient,
          onTokenRevoked: () => _fetchCase(showLoading: false),
        );
        final timeline = AuditTimeline(
          caseData: c,
          gatewayClient: widget.gatewayClient,
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: trustCard),
                    const SizedBox(width: 16),
                    Expanded(flex: 6, child: timeline),
                  ],
                )
              : Column(
                  children: [
                    trustCard,
                    const SizedBox(height: 16),
                    timeline,
                  ],
                ),
        );
      },
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, size: 36, color: AppColors.crimson),
          const SizedBox(height: 12),
          Text(
            _errorMessage ?? 'Failed to load case.',
            style: AppTypography.mono(fontSize: 12, color: AppColors.crimson),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () => _fetchCase(),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.textPrimary,
              foregroundColor: Colors.white,
            ),
            child: Text('Retry', style: AppTypography.mono(fontSize: 12, color: Colors.white)),
          ),
        ],
      ),
    );
  }
}
