import 'dart:async';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../config/api_config.dart';
import '../models/case_models.dart';
import '../services/gateway_client.dart';
import '../services/url_opener.dart';
import '../services/webcam_liveness.dart';
import '../theme/app_theme.dart';

class LiveLivenessModal extends StatefulWidget {
  final String caseId;
  final List<String> flashChallenge;
  final GatewayClient gatewayClient;
  final void Function(Case updatedCase)? onCompleted;
  final bool borrowerSafeMode;

  const LiveLivenessModal({
    super.key,
    required this.caseId,
    required this.flashChallenge,
    required this.gatewayClient,
    this.onCompleted,
    this.borrowerSafeMode = true,
  });

  @override
  State<LiveLivenessModal> createState() => _LiveLivenessModalState();
}

enum _ModalPhase {
  initializing,
  ready,
  countdown,
  flashing,
  uploading,
  result,
  error,
}

class _LiveLivenessModalState extends State<LiveLivenessModal> {
  final WebcamController _webcam = WebcamController();
  _ModalPhase _phase = _ModalPhase.initializing;
  int _countdown = 3;
  Color? _flashColor;
  String _statusText = 'Initializing optical biometric camera...';
  String? _errorMessage;
  Case? _updatedCase;
  final List<Uint8List> _capturedFrames = [];

  List<String> get _challengeColors {
    if (widget.flashChallenge.isNotEmpty) {
      return widget.flashChallenge;
    }
    return ['#00FF00', '#0066FF', '#FF00AA'];
  }

  Color _parseHex(String hex) {
    var c = hex.replaceAll('#', '').trim();
    if (c.length == 6) {
      c = 'FF$c';
    }
    final val = int.tryParse(c, radix: 16) ?? 0xFF00FF00;
    return Color(val);
  }

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    setState(() {
      _phase = _ModalPhase.initializing;
      _statusText = 'Requesting camera access for 3-color flash challenge...';
    });

    if (!_webcam.isSupported) {
      setState(() {
        _phase = _ModalPhase.error;
        _errorMessage = 'Webcam not supported in this runtime environment. Use manual frame upload below.';
      });
      return;
    }

    final success = await _webcam.initialize();
    if (!mounted) return;

    if (success) {
      setState(() {
        _phase = _ModalPhase.ready;
        _statusText = 'Camera active. Center face inside the guide oval.';
      });
    } else {
      setState(() {
        _phase = _ModalPhase.error;
        _errorMessage = _webcam.errorMessage ?? 'Unable to access laptop webcam. Please allow camera permissions.';
      });
    }
  }

  Future<void> _startChallenge() async {
    setState(() {
      _phase = _ModalPhase.countdown;
      _countdown = 3;
      _statusText = 'Hold still. Optical scan beginning in $_countdown...';
    });

    for (int i = 3; i > 0; i--) {
      if (!mounted) return;
      setState(() {
        _countdown = i;
        _statusText = 'Hold still. Optical scan beginning in $_countdown...';
      });
      await Future.delayed(const Duration(seconds: 1));
    }

    if (!mounted) return;

    setState(() {
      _phase = _ModalPhase.flashing;
      _statusText = 'Capturing baseline exposure...';
    });

    _capturedFrames.clear();

    // 1. Capture baseline frame
    final baseline = await _webcam.captureFrame();
    if (baseline != null) {
      _capturedFrames.add(baseline);
    }

    // 2. Flash colors sequentially
    for (int i = 0; i < _challengeColors.length; i++) {
      if (!mounted) return;
      final hex = _challengeColors[i];
      final color = _parseHex(hex);

      setState(() {
        _flashColor = color;
        _statusText = 'Color Flash ${i + 1}/${_challengeColors.length} ($hex)...';
      });

      // Reflection absorption window
      await Future.delayed(const Duration(milliseconds: 320));

      final frame = await _webcam.captureFrame();
      if (frame != null) {
        _capturedFrames.add(frame);
      }

      await Future.delayed(const Duration(milliseconds: 100));
    }

    if (!mounted) return;
    setState(() {
      _flashColor = null;
      _phase = _ModalPhase.uploading;
      _statusText = 'Transmitting 4 optical frames to Gateway for FFT and reflection analysis...';
    });

    // Release camera immediately after capture
    _webcam.dispose();

    try {
      final updated = await widget.gatewayClient.uploadLivenessFrames(
        widget.caseId,
        _capturedFrames,
        flashColors: _challengeColors,
      );

      if (!mounted) return;
      setState(() {
        _updatedCase = updated;
        _phase = _ModalPhase.result;
        _statusText = 'Biometric verification complete.';
      });

      widget.onCompleted?.call(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _ModalPhase.error;
        _errorMessage = 'Biometric transmission failed: $e';
      });
    }
  }

  Future<void> _pickLocalFrames() async {
    try {
      final selectedFiles = await FilePicker.pickFiles(
        type: FileType.image,
      );

      if (selectedFiles.isEmpty) return;

      if (selectedFiles.length < 4) {
        setState(() {
          _errorMessage = 'Please select at least 4 frames (1 baseline + 3 flash reflections). Selected: ${selectedFiles.length}';
        });
        return;
      }

      final frames = <Uint8List>[];
      for (final f in selectedFiles.take(4)) {
        final b = await f.readAsBytes();
        if (b.isNotEmpty) {
          frames.add(b);
        }
      }

      if (frames.length < 4) {
        setState(() {
          _errorMessage = 'One or more selected files contained no data.';
        });
        return;
      }

      setState(() {
        _phase = _ModalPhase.uploading;
        _statusText = 'Transmitting 4 local frames to Gateway...';
      });

      _webcam.dispose();

      final updated = await widget.gatewayClient.uploadLivenessFrames(
        widget.caseId,
        frames,
        flashColors: _challengeColors,
      );

      if (!mounted) return;
      setState(() {
        _updatedCase = updated;
        _phase = _ModalPhase.result;
        _statusText = 'Biometric verification complete.';
      });

      widget.onCompleted?.call(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _ModalPhase.error;
        _errorMessage = 'Upload failed: $e';
      });
    }
  }

  @override
  void dispose() {
    _webcam.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      child: Stack(
        children: [
          // Main Container
          Container(
            width: 760,
            constraints: const BoxConstraints(maxHeight: 720),
            decoration: BoxDecoration(
              color: AppColors.canvas,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.5),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Modal Header
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  decoration: const BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(7)),
                    border: Border(bottom: BorderSide(color: AppColors.border)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.camera_alt_outlined, size: 18, color: AppColors.textPrimary),
                          const SizedBox(width: 10),
                          Text(
                            'OPTICAL 3-COLOR FLASH BIOMETRIC LIVENESS',
                            style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => Navigator.of(context).pop(),
                        splashRadius: 18,
                        tooltip: 'Close Modal',
                      ),
                    ],
                  ),
                ),

                // Challenge Color Bar
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  color: AppColors.canvas,
                  child: Row(
                    children: [
                      Text(
                        'CHALLENGE SEQUENCE: ',
                        style: AppTypography.mono(fontSize: 10, color: AppColors.textSecondary),
                      ),
                      const SizedBox(width: 8),
                      ..._challengeColors.map((hex) {
                        final c = _parseHex(hex);
                        return Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: c.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(color: c),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(width: 8, height: 8, color: c),
                              const SizedBox(width: 4),
                              Text(
                                hex,
                                style: AppTypography.mono(fontSize: 10, fontWeight: FontWeight.w700, color: c),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppColors.border),

                // Viewport Content
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: _buildBody(),
                  ),
                ),

                // Status & Controls Bar
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  decoration: const BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(7)),
                    border: Border(top: BorderSide(color: AppColors.border)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          _statusText,
                          style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 16),
                      _buildBottomActions(),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Color Flash Overlay (When flashing during scan)
          if (_flashColor != null)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 50),
                  decoration: BoxDecoration(
                    color: _flashColor!.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_phase == _ModalPhase.result && _updatedCase != null) {
      return _buildResultView(_updatedCase!.livenessReport);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          alignment: Alignment.center,
          children: [
            // Video Preview or Error
            Container(
              width: constraints.maxWidth,
              height: constraints.maxHeight,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.border),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: _webcam.isSupported && _webcam.isInitialized
                    ? _webcam.buildPreviewWidget(context)
                    : Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.videocam_off_outlined, size: 40, color: Colors.white70),
                                const SizedBox(height: 12),
                                Text(
                                  _errorMessage ?? 'Camera access required for live 3-second flash check.',
                                  textAlign: TextAlign.center,
                                  style: AppTypography.sans(fontSize: 13, color: Colors.white),
                                ),
                                const SizedBox(height: 18),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 10,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    ElevatedButton.icon(
                                      onPressed: () {
                                        final gwUrl = ApiConfig.instance.gatewayBaseUrl;
                                        final deepLink =
                                            'proofrail://verify?gateway=${Uri.encodeComponent(gwUrl)}&case_id=${Uri.encodeComponent(widget.caseId)}';
                                        openUrl(deepLink);
                                      },
                                      icon: const Icon(Icons.android, size: 15, color: Colors.white),
                                      label: Text(
                                        'Open in ProofRail Android App',
                                        style: AppTypography.mono(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.emerald,
                                        foregroundColor: Colors.white,
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () {
                                        final gwUrl = ApiConfig.instance.gatewayBaseUrl;
                                        downloadUrl('$gwUrl/download/borrower.apk',
                                            filename: 'proofrail-borrower.apk');
                                      },
                                      icon: const Icon(Icons.download, size: 15, color: Colors.white),
                                      label: Text(
                                        'Download Android App (.apk)',
                                        style: AppTypography.mono(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        side: const BorderSide(color: Colors.white54),
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: _pickLocalFrames,
                                      icon: const Icon(Icons.upload_file, size: 15, color: Colors.white),
                                      label: Text(
                                        'Upload 4 Selfie Frames Instead',
                                        style: AppTypography.mono(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        side: const BorderSide(color: Colors.white54),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
              ),
            ),

            // Face Oval Alignment Guide (Only during ready/countdown)
            if (_phase == _ModalPhase.ready || _phase == _ModalPhase.countdown)
              IgnorePointer(
                child: Container(
                  width: 220,
                  height: 300,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(150),
                    border: Border.all(
                      color: _phase == _ModalPhase.countdown
                          ? AppColors.emerald
                          : Colors.white.withValues(alpha: 0.6),
                      width: 2,
                    ),
                  ),
                ),
              ),

            // Countdown Indicator
            if (_phase == _ModalPhase.countdown)
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black.withValues(alpha: 0.75),
                  border: Border.all(color: AppColors.emerald, width: 2),
                ),
                child: Center(
                  child: Text(
                    '$_countdown',
                    style: AppTypography.mono(
                      fontSize: 42,
                      fontWeight: FontWeight.w800,
                      color: AppColors.emerald,
                    ),
                  ),
                ),
              ),

            // Uploading Spinner
            if (_phase == _ModalPhase.uploading)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 32,
                      height: 32,
                      child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'SUBMITTING LIVENESS CHECK...',
                      style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildResultView(LivenessReport? rep) {
    if (rep == null) {
      return Center(
        child: Text(
          'No liveness result returned.',
          style: AppTypography.mono(fontSize: 12, color: AppColors.textSecondary),
        ),
      );
    }

    if (widget.borrowerSafeMode) {
      return Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 460),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.emeraldLight,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: AppColors.emerald.withValues(alpha: 0.4)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check_circle_outline, size: 42, color: AppColors.emerald),
              const SizedBox(height: 12),
              Text(
                'Liveness Check Submitted',
                style: AppTypography.mono(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.emerald,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Your 3-second flash check has been captured and submitted for review. Click Done below to return.',
                textAlign: TextAlign.center,
                style: AppTypography.sans(fontSize: 13, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    final isHuman = rep.passed;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Banner
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isHuman ? AppColors.emeraldLight : AppColors.crimsonLight,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isHuman
                    ? AppColors.emerald.withValues(alpha: 0.4)
                    : AppColors.crimson.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  isHuman ? Icons.check_circle_outline : Icons.warning_amber_outlined,
                  size: 28,
                  color: isHuman ? AppColors.emerald : AppColors.crimson,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isHuman ? 'VERDICT: LIVE_HUMAN (BIOMETRIC VERIFIED)' : 'VERDICT: SPOOF_SUSPECTED (PRESENTATION ATTACK)',
                        style: AppTypography.mono(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isHuman ? AppColors.emerald : AppColors.crimson,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isHuman
                            ? 'Synced RGB color shifts confirmed live skin absorption without display moire artifacts.'
                            : 'Reflection delta divergence or screen replay artifact detected across flash frames.',
                        style: AppTypography.sans(fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Metrics Grid
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'OPTICAL FORENSIC METRICS',
                  style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _metricBox(
                        'Reflection Confidence',
                        '${(rep.reflectionConfidence * 100).toStringAsFixed(1)}%',
                        rep.reflectionConfidence >= 0.70 ? AppColors.emerald : AppColors.crimson,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _metricBox(
                        'Moire Pattern Score',
                        rep.moireScore != null ? '${(rep.moireScore! * 100).toStringAsFixed(1)}%' : 'N/A',
                        (rep.moireScore ?? 0) <= 0.35 ? AppColors.emerald : AppColors.crimson,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _metricBox(
                        'Micro-Motion Check',
                        rep.motionDetected == true ? 'DETECTED' : 'INSUFFICIENT',
                        rep.motionDetected == true ? AppColors.emerald : AppColors.amber,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _metricBox(
                        'Biometric Risk Score',
                        '${rep.riskScore.toStringAsFixed(0)} / 100',
                        rep.riskScore <= 30 ? AppColors.emerald : AppColors.crimson,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Sequences
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CHALLENGE COLOR VERIFICATION',
                  style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text('Expected: ', style: AppTypography.mono(fontSize: 11, color: AppColors.textTertiary)),
                    ...rep.expectedSequence.map((c) => Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Text(c, style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600)),
                        )),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text('Detected: ', style: AppTypography.mono(fontSize: 11, color: AppColors.textTertiary)),
                    ...rep.detectedSequence.map((c) => Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Text(
                            c,
                            style: AppTypography.mono(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: rep.expectedSequence.contains(c) ? AppColors.emerald : AppColors.crimson,
                            ),
                          ),
                        )),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricBox(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTypography.mono(fontSize: 10, color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text(value, style: AppTypography.mono(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
        ],
      ),
    );
  }

  Widget _buildBottomActions() {
    if (_phase == _ModalPhase.result) {
      return ElevatedButton(
        onPressed: () => Navigator.of(context).pop(),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.textPrimary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        ),
        child: Text('Done', style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white)),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton.icon(
          onPressed: _phase == _ModalPhase.flashing || _phase == _ModalPhase.uploading
              ? null
              : _pickLocalFrames,
          icon: const Icon(Icons.upload_file, size: 14),
          label: Text('Upload 4 Local Frames', style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600)),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.textPrimary,
            side: const BorderSide(color: AppColors.border),
          ),
        ),
        const SizedBox(width: 10),
        ElevatedButton.icon(
          onPressed: _phase == _ModalPhase.ready ? _startChallenge : null,
          icon: const Icon(Icons.camera_alt, size: 14),
          label: Text('Start Live Liveness Scan', style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white)),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.emerald,
            foregroundColor: Colors.white,
            disabledBackgroundColor: AppColors.border,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
        ),
      ],
    );
  }
}
