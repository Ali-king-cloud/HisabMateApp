import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';

import 'speech_service.dart';

class SpeechOrchestrator {
  SpeechOrchestrator({Connectivity? connectivity, SpeechService? deviceSpeech})
    : _connectivity = connectivity ?? Connectivity(),
      _deviceSpeech = deviceSpeech ?? SpeechService.instance;

  final Connectivity _connectivity;
  final SpeechService _deviceSpeech;
  String language =
      switch (WidgetsBinding.instance.platformDispatcher.locale.languageCode) {
        'hi' => 'hi',
        'ur' => 'ur',
        _ when const bool.fromEnvironment('ASSISTANT_DIRECT_TEST') => 'ur',
        _ => 'en',
      };

  Future<bool> networkConnected() async {
    final states = await _connectivity.checkConnectivity().timeout(
      const Duration(seconds: 4),
    );
    return states.any((state) => state != ConnectivityResult.none);
  }

  Stream<bool> get networkChanges => _connectivity.onConnectivityChanged.map(
    (states) => states.any((state) => state != ConnectivityResult.none),
  );

  Future<void> startDeviceSpeech(
    ValueChanged<String> onTranscript, {
    bool allowOnline = false,
  }) {
    return _deviceSpeech.start(language, allowOnline, onTranscript);
  }
}
