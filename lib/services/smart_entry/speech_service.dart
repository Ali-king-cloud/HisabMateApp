import 'package:speech_to_text/speech_to_text.dart';
import 'package:flutter/foundation.dart';

class SpeechService extends ChangeNotifier {
  // The plugin retains initialization callbacks for the process lifetime.
  static final instance = SpeechService._();
  SpeechService._();
  final _speech = SpeechToText();
  bool active = false;
  double level = 0;
  String? error;
  int _session = 0;
  void _finish([String? reason]) {
    if (!active) return;
    active = false;
    error = reason;
    level = 0;
    notifyListeners();
  }

  Future<void> start(
    String language,
    bool online,
    ValueChanged<String> transcript,
  ) async {
    if (active) return;
    final id = ++_session;
    active = true;
    error = null;
    notifyListeners();
    try {
      if (!online &&
          (kIsWeb ||
              ![
                TargetPlatform.android,
                TargetPlatform.iOS,
                TargetPlatform.macOS,
              ].contains(defaultTargetPlatform))) {
        _finish(
          'Local speech is unavailable here. Type instead or allow online recognition.',
        );
        return;
      }
      final ok = await _speech.initialize(
        onStatus: (s) {
          if (s == 'done') _finish();
        },
        onError: (e) => _finish(
          e.errorMsg.contains('permission')
              ? 'Allow microphone and speech access in Settings, or type instead.'
              : 'Speech failed. Check the language pack, retry or type instead.',
        ),
      );
      if (id != _session || !active) return;
      if (!ok) {
        _finish(
          'Speech unavailable. Check microphone and speech permissions or type instead.',
        );
        return;
      }
      // Android can recognize speech even when it reports no installed locales.
      // Let the system pick its configured language for network recognition.
      final locales = online ? <LocaleName>[] : await _speech.locales();
      if (id != _session || !active) return;
      final choices = locales
          .map((l) => l.localeId)
          .where((s) => s.toLowerCase().startsWith(language))
          .toList();
      final locale =
          choices
              .where((s) => s.replaceAll('-', '_') == '${language}_PK')
              .firstOrNull ??
          choices.firstOrNull;
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: locale,
          onDevice: !online,
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
          listenFor: const Duration(seconds: 45),
        ),
        onResult: (r) {
          if (id == _session && active) transcript(r.recognizedWords);
        },
        onSoundLevelChange: (n) {
          if (id == _session && active) {
            level = ((n + 5) / 18).clamp(0, 1);
            notifyListeners();
          }
        },
      );
    } catch (_) {
      if (id == _session) {
        _finish('Cannot start recognition on this device. You can still type.');
      }
    }
  }

  Future<void> end({bool cancel = false}) async {
    if (cancel) {
      _session++;
      _finish();
    }
    try {
      if (cancel) {
        await _speech.cancel();
      } else {
        await _speech.stop();
      }
    } catch (_) {
      _finish('Speech stopped. Check the text.');
    }
    if (!cancel) _finish();
  }
}
