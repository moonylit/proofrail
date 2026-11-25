import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

class WebcamController {
  web.MediaStream? _stream;
  web.HTMLVideoElement? _videoElement;
  String? _viewType;
  bool _isInitialized = false;
  String? _errorMessage;

  bool get isSupported => true;
  bool get isInitialized => _isInitialized;
  String? get errorMessage => _errorMessage;

  Future<bool> initialize() async {
    try {
      if (!web.window.isSecureContext) {
        _isInitialized = false;
        _errorMessage =
            'Camera access is blocked on non-HTTPS Wi-Fi URLs. Use the Android app or upload 4 selfie frames below.';
        return false;
      }

      final constraints = web.MediaStreamConstraints(
        video: true.toJS,
        audio: false.toJS,
      );

      final mediaDevices = web.window.navigator.mediaDevices;
      final promise = mediaDevices.getUserMedia(constraints);
      final stream = await promise.toDart;
      _stream = stream;

      final video = web.document.createElement('video') as web.HTMLVideoElement;
      video.srcObject = stream;
      video.autoplay = true;
      video.playsInline = true;
      video.muted = true;
      video.style.width = '100%';
      video.style.height = '100%';
      video.style.objectFit = 'cover';
      _videoElement = video;

      _viewType = 'webcam-view-${DateTime.now().microsecondsSinceEpoch}';
      ui_web.platformViewRegistry.registerViewFactory(_viewType!, (int viewId) => video);

      _isInitialized = true;
      _errorMessage = null;
      return true;
    } catch (e) {
      _isInitialized = false;
      _errorMessage = 'Failed to access camera: $e';
      return false;
    }
  }

  Future<Uint8List?> captureFrame() async {
    final video = _videoElement;
    if (video == null || !_isInitialized) return null;

    try {
      final canvas = web.document.createElement('canvas') as web.HTMLCanvasElement;
      final w = video.videoWidth > 0 ? video.videoWidth : 640;
      final h = video.videoHeight > 0 ? video.videoHeight : 480;
      canvas.width = w;
      canvas.height = h;

      final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
      ctx.drawImage(video, 0, 0);

      final dataUrl = canvas.toDataURL('image/jpeg', 0.9.toJS);
      final commaIdx = dataUrl.indexOf(',');
      final base64Str = commaIdx != -1 ? dataUrl.substring(commaIdx + 1) : dataUrl;
      return Uint8List.fromList(base64Decode(base64Str));
    } catch (_) {
      return null;
    }
  }

  Widget buildPreviewWidget(BuildContext context) {
    if (!_isInitialized || _viewType == null) {
      return Center(
        child: Text(
          _errorMessage ?? 'Camera not initialized',
          style: const TextStyle(color: Color(0xFF9E9E9E), fontSize: 12),
        ),
      );
    }
    return HtmlElementView(viewType: _viewType!);
  }

  void dispose() {
    if (_stream != null) {
      final tracks = _stream!.getTracks().toDart;
      for (final track in tracks) {
        track.stop();
      }
      _stream = null;
    }
    if (_videoElement != null) {
      _videoElement!.srcObject = null;
      _videoElement = null;
    }
    _isInitialized = false;
  }
}
