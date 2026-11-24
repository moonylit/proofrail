import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';

class WebcamController {
  bool get isSupported => false;
  bool get isInitialized => false;
  String? get errorMessage => 'Webcam is only supported in web browsers.';

  Future<bool> initialize() async => false;

  Future<Uint8List?> captureFrame() async => null;

  Widget buildPreviewWidget(BuildContext context) {
    return const Center(
      child: Text(
        'Webcam preview unavailable on this platform.',
        style: TextStyle(color: Color(0xFF9E9E9E), fontSize: 12),
      ),
    );
  }

  void dispose() {}
}
