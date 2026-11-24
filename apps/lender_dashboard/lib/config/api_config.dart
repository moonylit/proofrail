import 'package:flutter/foundation.dart';

class ApiConfig extends ChangeNotifier {
  ApiConfig._internal() : _gatewayBaseUrl = _detectInitialBaseUrl();

  static final ApiConfig instance = ApiConfig._internal();

  static String _detectInitialBaseUrl() {
    if (kIsWeb) {
      final gwParam = Uri.base.queryParameters['gw'];
      if (gwParam != null && gwParam.trim().isNotEmpty) {
        var clean = gwParam.trim().replaceAll(RegExp(r'/+$'), '');
        if (!clean.startsWith('http://') && !clean.startsWith('https://')) {
          clean = 'http://$clean';
        }
        return clean;
      }
      if (Uri.base.port == 4000) {
        return Uri.base.origin;
      }
      if (Uri.base.host.isNotEmpty && Uri.base.host != 'localhost' && Uri.base.host != '127.0.0.1') {
        return 'http://${Uri.base.host}:4000';
      }
    }
    return 'http://localhost:4000';
  }

  String _gatewayBaseUrl;
  String? _lanUrl;

  String get gatewayBaseUrl => _gatewayBaseUrl;
  String? get lanUrl => _lanUrl;

  String get wsBaseUrl {
    final clean = _gatewayBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.startsWith('https://')) {
      return 'wss://${clean.substring(8)}';
    } else if (clean.startsWith('http://')) {
      return 'ws://${clean.substring(7)}';
    } else {
      return 'ws://$clean';
    }
  }

  String get wsLenderUrl => '$wsBaseUrl/ws/lender';

  String wsCaseUrl(String caseId) => '$wsBaseUrl/ws/cases/$caseId';

  String resolveUrl(String path) {
    if (path.startsWith('http://') || path.startsWith('https://') || path.startsWith('data:')) {
      return path;
    }
    final base = _gatewayBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final cleanPath = path.startsWith('/') ? path : '/$path';
    return '$base$cleanPath';
  }

  void updateGatewayBaseUrl(String newUrl) {
    var trimmed = newUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    if (_gatewayBaseUrl != trimmed) {
      _gatewayBaseUrl = trimmed;
      notifyListeners();
    }
  }

  void setLanUrl(String? url) {
    if (url != null && url.trim().isNotEmpty) {
      final clean = url.trim().replaceAll(RegExp(r'/+$'), '');
      if (_lanUrl != clean) {
        _lanUrl = clean;
        notifyListeners();
      }
    }
  }
}
