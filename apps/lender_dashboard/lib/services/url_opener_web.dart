import 'package:web/web.dart' as web;

void openUrl(String url) {
  web.window.location.href = url;
}

void openNewTab(String url) {
  web.window.open(url, '_blank');
}

void downloadUrl(String url, {String? filename}) {
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
  anchor.href = url;
  if (filename != null && filename.isNotEmpty) {
    anchor.download = filename;
  }
  anchor.target = '_blank';
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
}
