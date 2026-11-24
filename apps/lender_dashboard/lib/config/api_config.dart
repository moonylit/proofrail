import 'package:flutter/foundation.dart';

class ApiConfig extends ChangeNotifier {
  ApiConfig._internal() : _gatewayBaseUrl = 'http://localhost:4000';

  static final ApiConfig instance = ApiConfig._internal();

  String _gatewayBaseUrl;

  String get gatewayBaseUrl => _gatewayBaseUrl;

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
}
