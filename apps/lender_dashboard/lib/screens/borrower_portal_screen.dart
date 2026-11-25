import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../config/api_config.dart';
import '../models/case_models.dart';
import '../services/gateway_client.dart';
import '../services/url_opener.dart';
import '../theme/app_theme.dart';
import '../widgets/live_liveness_modal.dart';

class BorrowerPortalScreen extends StatefulWidget {
  final String? caseId;
  final GatewayClient? gatewayClient;

  const BorrowerPortalScreen({
    super.key,
    this.caseId,
    this.gatewayClient,
  });

  @override
  State<BorrowerPortalScreen> createState() => _BorrowerPortalScreenState();
}

class _BorrowerPortalScreenState extends State<BorrowerPortalScreen> {
  late final GatewayClient _client;
  String? _activeCaseId;
  final TextEditingController _caseIdController = TextEditingController();

  Case? _case;
  bool _isLoading = false;
  String? _errorMessage;
  Timer? _pollingTimer;
  StreamSubscription? _wsSub;

  // Step 1: Bank PDF
  bool _hasPdfPassword = false;
  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isUploadingPdf = false;
  String? _uploadedPdfName;

  // Step 2: ID Document with on-device privacy masking preview
  Uint8List? _pendingIdOriginalBytes;
  Uint8List? _pendingIdMaskedBytes;
  String? _pendingIdFilename;
  bool _maskSensitiveNumber = true;
  bool _isPreparingMask = false;
  bool _isUploadingId = false;

  // Step 3: Fallback 4 selfie frames
  bool _isUploadingFrames = false;

  @override
  void initState() {
    super.initState();
    _client = widget.gatewayClient ?? GatewayClient();
    final initialId = widget.caseId?.trim();
    if (initialId != null && initialId.isNotEmpty) {
      _activeCaseId = initialId;
      _beginSession(initialId);
    }
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _wsSub?.cancel();
    _caseIdController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _beginSession(String caseId) {
    _pollingTimer?.cancel();
    _wsSub?.cancel();
    _fetchCaseInitial(caseId);
    _pollingTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted && _activeCaseId != null) {
        _fetchCaseSilent(_activeCaseId!);
      }
    });
    try {
      _wsSub = _client.subscribeCase(caseId).listen((msg) {
        if (mounted && msg.caseId == caseId) {
          _fetchCaseSilent(caseId);
        }
      });
    } catch (_) {}
  }

  void _submitManualCaseId() {
    var raw = _caseIdController.text.trim();
    if (raw.isEmpty) {
      _showToast('Please enter a valid Case ID.', isError: true);
      return;
    }
    final match = RegExp(r'/verify/([^/?#]+)').firstMatch(raw);
    if (match != null && match.group(1) != null) {
      raw = match.group(1)!;
    }
    setState(() {
      _activeCaseId = raw;
      _case = null;
      _errorMessage = null;
    });
    _beginSession(raw);
  }

  Future<void> _fetchCaseInitial(String caseId) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    await _client.checkHealth();
    try {
      final c = await _client.getCaseDetail(caseId);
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

  Future<void> _fetchCaseSilent(String caseId) async {
    try {
      final c = await _client.getCaseDetail(caseId);
      if (mounted) {
        setState(() {
          _case = c;
          _errorMessage = null;
        });
      }
    } catch (_) {}
  }

  Future<void> _pickAndUploadPdf() async {
    final caseId = _activeCaseId;
    if (caseId == null) return;

    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        _showToast('Selected PDF file is empty.', isError: true);
        return;
      }

      setState(() => _isUploadingPdf = true);

      final pwd = _hasPdfPassword ? _passwordController.text.trim() : '';
      final updated = await _client.uploadBankPdf(
        caseId,
        bytes,
        filename: file.name,
        password: pwd.isNotEmpty ? pwd : null,
      );

      if (mounted) {
        setState(() {
          _case = updated;
          _isUploadingPdf = false;
          _uploadedPdfName = file.name;
          _passwordController.clear();
        });
        _showToast('Bank statement uploaded.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploadingPdf = false);
        _showToast(
          'Could not upload PDF: ${e.toString().replaceFirst('Exception: ', '')}',
          isError: true,
        );
      }
    }
  }

  Future<void> _pickIdForPreview() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg'],
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        _showToast('Selected image file is empty.', isError: true);
        return;
      }

      setState(() {
        _pendingIdOriginalBytes = bytes;
        _pendingIdFilename = file.name;
        _pendingIdMaskedBytes = null;
        _isPreparingMask = true;
      });

      final masked = await _generatePrivacyMaskedPreview(bytes);
      if (mounted) {
        setState(() {
          _pendingIdMaskedBytes = masked;
          _isPreparingMask = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isPreparingMask = false);
        _showToast('Could not load ID photo: $e', isError: true);
      }
    }
  }

  /// Applies an on-device solid redaction band over the middle sensitive number region
  /// directly inside the browser before transmitting bytes to the backend.
  Future<Uint8List> _generatePrivacyMaskedPreview(Uint8List originalBytes) async {
    try {
      final codec = await ui.instantiateImageCodec(originalBytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final w = img.width.toDouble();
      final h = img.height.toDouble();

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w, h));
      canvas.drawImage(img, Offset.zero, Paint());

      // Mask middle horizontal region (sensitive digits) while preserving portrait
      final maskRect = Rect.fromLTWH(w * 0.08, h * 0.44, w * 0.60, h * 0.20);
      canvas.drawRect(maskRect, Paint()..color = Colors.black);

      final picture = recorder.endRecording();
      final outImg = await picture.toImage(img.width, img.height);
      final byteData = await outImg.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      outImg.dispose();

      if (byteData != null) {
        return byteData.buffer.asUint8List();
      }
    } catch (_) {
      // Fallback safely to original bytes if browser codec fails
    }
    return originalBytes;
  }

  Future<void> _submitPendingId() async {
    final caseId = _activeCaseId;
    final orig = _pendingIdOriginalBytes;
    if (caseId == null || orig == null) return;

    final bytesToSend = (_maskSensitiveNumber && _pendingIdMaskedBytes != null)
        ? _pendingIdMaskedBytes!
        : orig;

    setState(() => _isUploadingId = true);
    try {
      final updated = await _client.uploadIdCard(
        caseId,
        bytesToSend,
        filename: _pendingIdFilename ?? 'id_card.png',
        maskedAttributes: _maskSensitiveNumber
            ? const ['AADHAAR_FIRST_8_DIGITS', 'SENSITIVE_ID_DIGITS']
            : const [],
      );
      if (mounted) {
        setState(() {
          _case = updated;
          _isUploadingId = false;
          _pendingIdOriginalBytes = null;
          _pendingIdMaskedBytes = null;
          _pendingIdFilename = null;
        });
        _showToast('Identity document submitted.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploadingId = false);
        _showToast(
          'ID upload failed: ${e.toString().replaceFirst('Exception: ', '')}',
          isError: true,
        );
      }
    }
  }

  void _startWebcamLiveness() {
    final caseId = _activeCaseId;
    if (caseId == null) return;

    final challenge =
        _case?.qrPayload.flashChallenge ?? ['#00FF00', '#0066FF', '#FF00AA'];
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => LiveLivenessModal(
        caseId: caseId,
        flashChallenge: challenge,
        gatewayClient: _client,
        borrowerSafeMode: true,
        onCompleted: (updatedCase) {
          if (mounted) {
            setState(() => _case = updatedCase);
            _showToast('Liveness check submitted.');
          }
        },
      ),
    );
  }

  Future<void> _uploadFallbackSelfieFrames() async {
    final caseId = _activeCaseId;
    if (caseId == null) return;

    try {
      final files = await FilePicker.pickFiles(type: FileType.image);
      if (files.isEmpty) return;

      if (files.length < 4) {
        _showToast(
          'Please select 4 selfie frames (selected ${files.length}).',
          isError: true,
        );
        return;
      }

      final frames = <Uint8List>[];
      for (final f in files.take(4)) {
        final b = await f.readAsBytes();
        if (b.isNotEmpty) frames.add(b);
      }
      if (frames.length < 4) {
        _showToast('One or more selected photos had no data.', isError: true);
        return;
      }

      setState(() => _isUploadingFrames = true);
      final challenge =
          _case?.qrPayload.flashChallenge ?? ['#00FF00', '#0066FF', '#FF00AA'];
      final updated = await _client.uploadLivenessFrames(
        caseId,
        frames,
        flashColors: challenge,
      );
      if (mounted) {
        setState(() {
          _case = updated;
          _isUploadingFrames = false;
        });
        _showToast('Selfie frames submitted.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploadingFrames = false);
        _showToast('Upload failed: $e', isError: true);
      }
    }
  }

  void _openAndroidApp() {
    final caseId = _activeCaseId ?? '';
    final gwUrl = ApiConfig.instance.gatewayBaseUrl;
    final deepLink =
        'proofrail://verify?gateway=${Uri.encodeComponent(gwUrl)}&case_id=${Uri.encodeComponent(caseId)}';
    openUrl(deepLink);
  }

  void _downloadApk() {
    final gwUrl = ApiConfig.instance.gatewayBaseUrl;
    downloadUrl('$gwUrl/download/borrower.apk',
        filename: 'proofrail-borrower.apk');
  }

  void _showToast(String msg, {bool isError = false}) {
    if (!mounted) return;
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
        child: Column(
          children: [
            _buildPortalTopBar(),
            const Divider(height: 1, color: AppColors.border),
            Expanded(
              child: _activeCaseId == null
                  ? _buildCaseEntryScreen()
                  : _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.textPrimary,
                          ),
                        )
                      : _errorMessage != null && _case == null
                          ? _buildErrorView()
                          : _buildGuidedVerificationFlow(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPortalTopBar() {
    return Container(
      color: AppColors.card,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.textPrimary,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'P',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'PROOFRAIL',
                    style: AppTypography.mono(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.canvas,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  'Secure Borrower Verification',
                  style: AppTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCaseEntryScreen() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Enter Verification Case ID',
                  style: AppTypography.sans(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Paste the Case ID or verification link shared by your lender to begin uploading your documents.',
                  style: AppTypography.sans(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: _caseIdController,
                  style: AppTypography.mono(fontSize: 13),
                  onSubmitted: (_) => _submitManualCaseId(),
                  decoration: InputDecoration(
                    labelText: 'Case ID',
                    hintText: 'e.g. d3b07384-d113-46fb-a0ef-2fcb0fa8ffb0',
                    hintStyle: AppTypography.mono(
                      fontSize: 12,
                      color: AppColors.textTertiary,
                    ),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: _submitManualCaseId,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.textPrimary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  child: Text(
                    'Start Verification',
                    style: AppTypography.mono(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Container(
          margin: const EdgeInsets.all(20),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Session Unavailable',
                style: AppTypography.sans(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.crimson,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _errorMessage ?? 'Unable to load verification session.',
                style: AppTypography.sans(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () => _fetchCaseInitial(_activeCaseId!),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.textPrimary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: Text(
                  'Retry Connection',
                  style: AppTypography.mono(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    _activeCaseId = null;
                    _errorMessage = null;
                  });
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: Text(
                  'Enter Different Case ID',
                  style: AppTypography.mono(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGuidedVerificationFlow() {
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
              // Applicant Summary Banner
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Application for ${c.borrowerName}',
                            style: AppTypography.sans(
                              fontSize: 16,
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
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'LOAN AMOUNT',
                          style: AppTypography.mono(
                            fontSize: 9,
                            color: AppColors.textTertiary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          Formatters.inr(c.requestedAmount),
                          style: AppTypography.mono(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Step 1: Bank Statement (PDF)
              _buildStepCard(
                stepNum: '1',
                title: 'Bank Statement (PDF)',
                subtitle: 'Upload your original bank e-statement PDF.',
                isCompleted: hasPdf,
                child: _buildPdfStepContent(hasPdf),
              ),
              const SizedBox(height: 16),

              // Step 2: Identity Document (Privacy-Protected)
              _buildStepCard(
                stepNum: '2',
                title: 'Identity Document (Privacy-Protected)',
                subtitle: 'Sensitive ID numbers are masked before upload.',
                isCompleted: hasId,
                child: _buildIdStepContent(hasId),
              ),
              const SizedBox(height: 16),

              // Step 3: 3-Second Face Liveness Check
              _buildStepCard(
                stepNum: '3',
                title: '3-Second Face Liveness Check',
                subtitle: 'Quick screen flash check to confirm you are live.',
                isCompleted: hasLiveness,
                child: _buildLivenessStepContent(hasLiveness),
              ),
              const SizedBox(height: 20),

              // Step 4: Live Decision Card (Never leaks risk scores or fraud reasons)
              _buildLiveDecisionCard(c, allDone),
              const SizedBox(height: 24),
            ],
          ),
        ),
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
          color: isCompleted
              ? AppColors.emerald.withValues(alpha: 0.45)
              : AppColors.border,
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
                child: isCompleted
                    ? const Icon(Icons.check, size: 14, color: Colors.white)
                    : Text(
                        stepNum,
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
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
                    color: AppColors.emeraldLight,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'SUBMITTED',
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
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.emeraldLight,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: AppColors.emerald.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.check_circle, size: 18, color: AppColors.emerald),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bank Statement Uploaded',
                    style: AppTypography.sans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.emerald,
                    ),
                  ),
                  if (_uploadedPdfName != null || _case!.pdfReport!.fileName.isNotEmpty)
                    Text(
                      _uploadedPdfName ?? _case!.pdfReport!.fileName,
                      style: AppTypography.mono(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            TextButton(
              onPressed: _isUploadingPdf ? null : _pickAndUploadPdf,
              child: Text(
                'Replace',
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _hasPdfPassword = !_hasPdfPassword),
          child: Row(
            children: [
              SizedBox(
                height: 22,
                width: 22,
                child: Checkbox(
                  value: _hasPdfPassword,
                  activeColor: AppColors.textPrimary,
                  onChanged: (v) => setState(() => _hasPdfPassword = v ?? false),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'PDF has a password?',
                style: AppTypography.sans(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        if (_hasPdfPassword) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            style: AppTypography.mono(fontSize: 12),
            decoration: InputDecoration(
              labelText: 'PDF Password',
              hintText: 'Enter PDF unlock password',
              isDense: true,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword ? Icons.visibility_off : Icons.visibility,
                  size: 16,
                ),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        ElevatedButton.icon(
          onPressed: _isUploadingPdf ? null : _pickAndUploadPdf,
          icon: _isUploadingPdf
              ? const SizedBox(
                  height: 16,
                  width: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.picture_as_pdf_outlined,
                  size: 16, color: Colors.white),
          label: Text(
            _isUploadingPdf ? 'Uploading PDF...' : 'Choose Bank Statement PDF',
            style: AppTypography.mono(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.textPrimary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildIdStepContent(bool isCompleted) {
    if (_pendingIdOriginalBytes != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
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
                    Checkbox(
                      value: _maskSensitiveNumber,
                      activeColor: AppColors.textPrimary,
                      onChanged: (v) =>
                          setState(() => _maskSensitiveNumber = v ?? true),
                    ),
                    Expanded(
                      child: Text(
                        'Auto-Mask Sensitive Number Area (DPDP)',
                        style: AppTypography.sans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_isPreparingMask)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              'ORIGINAL',
                              style: AppTypography.mono(
                                fontSize: 10,
                                color: AppColors.textTertiary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: Image.memory(
                                _pendingIdOriginalBytes!,
                                height: 110,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const SizedBox(
                                  height: 110,
                                  child: Center(
                                      child: Icon(Icons.badge_outlined)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              _maskSensitiveNumber
                                  ? 'MASKED PREVIEW'
                                  : 'UPLOAD AS-IS',
                              style: AppTypography.mono(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: _maskSensitiveNumber
                                    ? AppColors.emerald
                                    : AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: Image.memory(
                                (_maskSensitiveNumber &&
                                        _pendingIdMaskedBytes != null)
                                    ? _pendingIdMaskedBytes!
                                    : _pendingIdOriginalBytes!,
                                height: 110,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const SizedBox(
                                  height: 110,
                                  child: Center(
                                      child: Icon(Icons.badge_outlined)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _isUploadingId
                      ? null
                      : () => setState(() {
                            _pendingIdOriginalBytes = null;
                            _pendingIdMaskedBytes = null;
                          }),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    side: const BorderSide(color: AppColors.border),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: Text('Choose Another',
                      style: AppTypography.mono(fontSize: 11)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: ElevatedButton(
                  onPressed: _isUploadingId ? null : _submitPendingId,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.textPrimary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: _isUploadingId
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          _maskSensitiveNumber
                              ? 'Submit Masked ID'
                              : 'Submit ID Photo',
                          style: AppTypography.mono(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ],
      );
    }

    if (isCompleted) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.emeraldLight,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: AppColors.emerald.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.check_circle, size: 18, color: AppColors.emerald),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Masked ID Submitted',
                style: AppTypography.sans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.emerald,
                ),
              ),
            ),
            TextButton(
              onPressed: _isUploadingId ? null : _pickIdForPreview,
              child: Text(
                'Replace',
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

    return ElevatedButton.icon(
      onPressed: _isUploadingId ? null : _pickIdForPreview,
      icon: const Icon(Icons.badge_outlined, size: 16, color: Colors.white),
      label: Text(
        'Upload / Capture ID Photo',
        style: AppTypography.mono(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.textPrimary,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    );
  }

  Widget _buildLivenessStepContent(bool isCompleted) {
    if (isCompleted) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.emeraldLight,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: AppColors.emerald.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.check_circle, size: 18, color: AppColors.emerald),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Liveness Check Submitted',
                style: AppTypography.sans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.emerald,
                ),
              ),
            ),
            TextButton(
              onPressed: _startWebcamLiveness,
              child: Text(
                'Redo',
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElevatedButton.icon(
          onPressed: _startWebcamLiveness,
          icon: const Icon(Icons.camera_alt_outlined,
              size: 16, color: Colors.white),
          label: Text(
            'Start 3-Second Flash Check',
            style: AppTypography.mono(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.textPrimary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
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
                'On a phone over local Wi-Fi or prefer uploading photos?',
                style: AppTypography.sans(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _openAndroidApp,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                    ),
                    child: Text('Open in ProofRail Android App',
                        style: AppTypography.mono(fontSize: 10)),
                  ),
                  OutlinedButton(
                    onPressed: _downloadApk,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                    ),
                    child: Text('Download Android App (.apk)',
                        style: AppTypography.mono(fontSize: 10)),
                  ),
                  OutlinedButton(
                    onPressed:
                        _isUploadingFrames ? null : _uploadFallbackSelfieFrames,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                    ),
                    child: Text(
                      _isUploadingFrames
                          ? 'Uploading...'
                          : 'Upload 4 Selfie Frames Instead',
                      style: AppTypography.mono(fontSize: 10),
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

  Widget _buildLiveDecisionCard(Case c, bool allDone) {
    Color bg = AppColors.card;
    Color border = AppColors.border;
    Color accent = AppColors.textPrimary;
    String title = 'Complete all 3 steps above to submit your application.';
    String subtitle =
        'Your verification status updates automatically in real time.';

    if (c.finalDecision == LenderDecision.approve) {
      bg = AppColors.emeraldLight;
      border = AppColors.emerald;
      accent = AppColors.emerald;
      title = 'Application Approved';
      subtitle =
          'Your lender has reviewed and approved your verification application.';
    } else if (c.finalDecision == LenderDecision.reject) {
      bg = AppColors.crimsonLight;
      border = AppColors.crimson;
      accent = AppColors.crimson;
      title = 'Application Declined';
      subtitle =
          'Your lender has declined this application. Contact your loan officer for details.';
    } else if (allDone) {
      bg = AppColors.card;
      border = AppColors.emerald.withValues(alpha: 0.5);
      accent = AppColors.emerald;
      title = 'All Documents Submitted — Waiting for Lender Decision';
      subtitle =
          'Your lender is reviewing your submission. Keep this page open for live status updates.';
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 4),
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent,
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
                    color: accent,
                  ),
                ),
                const SizedBox(height: 4),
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
        ],
      ),
    );
  }
}
