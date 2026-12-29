import 'dart:typed_data' show BytesBuilder;
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

abstract interface class AssistantApi {
  Future<bool> voiceAvailable();
  Future<String> transcribe(Uint8List pcm, String language);
  Future<Map<String, dynamic>> understand(String text);
  void cancel();
}

/// Limit decoded bytes even if the server omits Content-Length.
@visibleForTesting
Future<Map<String, dynamic>> readAssistantResponse(
  http.StreamedResponse response,
) async {
  if (response.statusCode != 200) {
    throw StateError('Assistant unavailable (HTTP ${response.statusCode})');
  }
  const limit = 32000;
  if ((response.contentLength ?? 0) > limit) throw const FormatException();
  final bytes = BytesBuilder(copy: false);
  await for (final part in response.stream) {
    if (bytes.length + part.length > limit) throw const FormatException();
    bytes.add(part);
  }
  return jsonDecode(utf8.decode(bytes.takeBytes())) as Map<String, dynamic>;
}

class FirebaseAssistant implements AssistantApi {
  FirebaseAssistant(this.owner);
  final String owner;
  http.Client? _active;
  MapEntry<DateTime, bool>? _availability;
  Future<bool>? _probe;
  @override
  void cancel() {
    _active?.close();
    _active = null;
  }

  Future<Map<String, dynamic>> _request(
    String method,
    Object body, {
    String? language,
    bool preflight = false,
  }) async {
    if (!preflight) cancel();
    final client = http.Client();
    if (!preflight) _active = client;
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || user.uid != owner) {
        throw StateError('Account changed');
      }
      final token = await user.getIdToken().timeout(const Duration(seconds: 6));
      if (token == null || (!preflight && client != _active)) {
        throw StateError('Cancelled');
      }
      final project = Firebase.app().options.projectId;
      // Only allow a loopback emulator in debug builds. Never forward ID
      // tokens to a runtime-supplied endpoint.
      final root =
          kDebugMode && const bool.fromEnvironment('ASSISTANT_EMULATOR')
          ? 'http://127.0.0.1:5001/$project/us-central1'
          : 'https://us-central1-$project.cloudfunctions.net';
      final url = Uri.parse('$root/$method').replace(
        queryParameters: language == null ? null : {'language': language},
      );
      final req = http.Request('POST', url)
        ..followRedirects = false
        ..headers['Authorization'] = 'Bearer $token'
        ..headers['Content-Type'] = body is Uint8List
            ? 'application/octet-stream'
            : 'application/json'
        ..bodyBytes = body is Uint8List ? body : utf8.encode(jsonEncode(body));
      final response = await client
          .send(req)
          .then(readAssistantResponse)
          .timeout(Duration(seconds: preflight ? 5 : 24));
      if ((!preflight && client != _active) ||
          FirebaseAuth.instance.currentUser?.uid != owner) {
        throw StateError('Assistant unavailable');
      }
      return response;
    } finally {
      client.close();
      if (_active == client) {
        _active = null;
      }
    }
  }

  @override
  Future<String> transcribe(Uint8List pcm, String language) async {
    final text = (await _request(
      'voiceTranscript',
      pcm,
      language: language,
    ))['text'];
    if (text is! String || text.trim().isEmpty || text.length > 500) {
      throw const FormatException();
    }
    return text;
  }

  @override
  Future<Map<String, dynamic>> understand(String text) =>
      _request('interpretEntry', {'text': text});

  @override
  Future<bool> voiceAvailable() =>
      _probe ??= _checkVoice().whenComplete(() => _probe = null);

  Future<bool> _checkVoice() async {
    final now = DateTime.now();
    final cached = _availability;
    if (cached != null &&
        now.difference(cached.key) < const Duration(seconds: 30)) {
      return cached.value;
    }
    final available =
        (await _request('assistantStatus', {
          'check': true,
        }, preflight: true))['voice'] ==
        true;
    _availability = MapEntry(now, available);
    return available;
  }
}
