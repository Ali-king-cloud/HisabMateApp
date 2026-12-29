import 'dart:async';

import 'package:speech_to_text/speech_to_text.dart';
import 'package:flutter/foundation.dart';

String recognitionLocale(String language, Iterable<String> available) {
  final preferred = switch (language) {
    'ur' => 'ur-PK',
    'hi' => 'hi-IN',
    _ => 'en-US',
  };
  final matching = available.where(
    (id) => id.toLowerCase().split(RegExp('[-_]')).first == language,
  );
  return matching
          .where(
            (id) =>
                id.replaceAll('_', '-').toLowerCase() ==
                preferred.toLowerCase(),
          )
          .firstOrNull ??
      matching.firstOrNull ??
      preferred;
}

class SpeechService extends ChangeNotifier {
  // The plugin retains initialization callbacks for the process lifetime.
  static final instance = SpeechService._();
  SpeechService._();
  final _speech = SpeechToText();
  bool active = false;
  double level = 0;
  String? error;
  int _session = 0;
  Timer? _finalWait;
  void _finish([String? reason]) {
    if (!active) return;
    _finalWait?.cancel();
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
      // Several Android services recognize a language but never list locales.
      var locales = <LocaleName>[];
      try {
        locales = await _speech.locales().timeout(const Duration(seconds: 2));
      } catch (_) {
        // Use the selected language tag even if discovery fails.
      }
      if (id != _session || !active) return;
      final locale = recognitionLocale(
        language,
        locales.map((l) => l.localeId),
      );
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
    final id = _session;
    if (cancel) {
      _session++;
      _finish();
    }
    try {
      if (cancel) {
        await _speech.cancel();
      } else {
        await _speech.stop();
        // Android can deliver the corrected final words after stop returns.
        if (id == _session && active) {
          _finalWait?.cancel();
          _finalWait = Timer(const Duration(seconds: 2), () {
            if (id == _session) _finish();
          });
        }
      }
    } catch (_) {
      if (id == _session) _finish('Speech stopped. Check the text.');
    }
  }
}
