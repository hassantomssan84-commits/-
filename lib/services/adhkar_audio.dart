import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// مشغّل تلاوة أذكار الجلسات. مشترك بين كل البطاقات حتى لا تتداخل تلاوتان:
/// تشغيل ذكر جديد يوقف السابق تلقائياً.
class AdhkarAudio extends ChangeNotifier {
  static final AdhkarAudio instance = AdhkarAudio._();
  AdhkarAudio._() {
    _player.onPlayerComplete.listen((_) {
      _url = null;
      _loading = false;
      notifyListeners();
    });
  }

  final AudioPlayer _player = AudioPlayer();
  String? _url;
  bool _loading = false;
  bool _failed = false;

  String? get playingUrl => _url;
  bool get loading => _loading;
  bool isPlaying(String url) => _url == url;

  /// true إن فشل آخر تشغيل — تقرأه الواجهة لعرض رسالة ثم تُصفّره
  bool consumeFailure() {
    if (!_failed) return false;
    _failed = false;
    return true;
  }

  Future<void> toggle(String url) async {
    if (_url == url) {
      await stop();
      return;
    }
    _url = url;
    _loading = true;
    _failed = false;
    notifyListeners();
    try {
      await _player.stop();
      await _player.play(UrlSource(url));
      _loading = false;
    } catch (_) {
      _url = null;
      _loading = false;
      _failed = true;
    }
    notifyListeners();
  }

  Future<void> stop() async {
    if (_url == null) return;
    _url = null;
    _loading = false;
    notifyListeners();
    try {
      await _player.stop();
    } catch (_) {
      // إيقاف مشغّل متوقف أصلاً ليس خطأً يستحق التبليغ
    }
  }
}
