import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/controllers/smart_entry_controller.dart';
import 'package:hisabmateapp/models/smart_transaction_draft.dart';
import 'package:hisabmateapp/services/smart_entry/direct_assistant.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class TestSession extends SmartEntryController {
  TestSession() : super('PKR');
  @override
  bool get directTesting => true;
  @override
  String get uid => 'test-session';
}

void main() {
  test(
    'unclear speech asks for clarification without saving a guess',
    () async {
      final c = TestSession();
      addTearDown(c.onClose);
      for (final text in [
        'میں نے علی سے سو روکا ہی لے۔',
        'میں نے احمد صحیح بنیئے۔',
      ]) {
        c.original = text;
        await c.reviewInput(text, online: false);
        expect(c.notice, contains('repeat or edit'));
        expect(c.reviews.single.saved, isFalse);
        expect(c.validate(c.reviews.single), isNotNull);
      }
      await c.reviewInput('Maine Ahmed se ek pen liya', online: false);
      expect(c.notice, isNull);
      expect(c.preview.single.intent, Intent.itemBorrowed);
    },
  );

  test(
    'Groq chat interprets entries with the configured Groq key alone',
    () async {
      final adapter = DirectAssistant(
        groq: 'groq-only',
        gemini: '',
        client: () => MockClient((request) async {
          expect(
            request.url.toString(),
            'https://api.groq.com/openai/v1/chat/completions',
          );
          expect(request.headers['Authorization'], 'Bearer groq-only');
          final body = jsonDecode(utf8.decode(request.bodyBytes));
          expect(body['response_format']['json_schema']['strict'], true);
          expect(
            body['messages'].last['content'],
            'Maine Ahmed se ek pen liya',
          );
          expect(body.containsKey('provider'), false);
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'finish_reason': 'stop',
                  'message': {'content': '{"requires_confirmation":true}'},
                },
              ],
            }),
            200,
          );
        }),
      );
      expect(adapter.canInterpret, true);
      final data = await adapter.understand('Maine Ahmed se ek pen liya');
      expect(data['requires_confirmation'], true);
      expect(adapter.status, contains('Groq chat responded'));
    },
  );

  test('Groq 429 switches to Gemini without forwarding its key', () async {
    final hosts = <String>[];
    final adapter = DirectAssistant(
      groq: 'groq-test',
      gemini: 'gemini-test',
      client: () => MockClient((request) async {
        hosts.add(request.url.host);
        if (hosts.length == 1) {
          expect(request.headers['Authorization'], 'Bearer groq-test');
          return http.Response('', 429);
        }
        expect(request.headers.containsKey('Authorization'), isFalse);
        expect(request.headers['x-goog-api-key'], 'gemini-test');
        return http.Response(
          '{"candidates":[{"finishReason":"STOP","content":{"parts":[{"text":"{}"}]}}]}',
          200,
        );
      }),
    );
    await adapter.understand('I spent 100');
    expect(adapter.status, contains('Groq chat HTTP 429'));
    expect(adapter.status, contains('Gemini responded'));
    await adapter.understand('I spent 200');
    expect(hosts, [
      'api.groq.com',
      'generativelanguage.googleapis.com',
      'generativelanguage.googleapis.com',
    ]);
  });

  test('a rate limited backup is not called again on the next entry', () async {
    var count = 0;
    final api = DirectAssistant(
      groq: '',
      gemini: 'first',
      openRouter: 'backup',
      client: () => MockClient((request) async {
        count++;
        return http.Response('', count == 1 ? 503 : 429);
      }),
    );
    await expectLater(api.understand('I spent 400'), throwsStateError);
    expect(api.status, contains('Gemini HTTP 503'));
    expect(api.status, contains('OpenRouter HTTP 429'));
    await expectLater(api.understand('I spent 600'), throwsStateError);
    expect(count, 2);
  });

  test(
    'temporary Gemini outage uses only the configured OpenRouter API for text',
    () async {
      final hosts = <String>[];
      final adapter = DirectAssistant(
        groq: '',
        gemini: 'primary-only',
        openRouter: 'backup-only',
        client: () => MockClient((request) async {
          hosts.add(request.url.host);
          if (hosts.length == 1) {
            expect(request.headers['x-goog-api-key'], 'primary-only');
            expect(request.headers.containsKey('Authorization'), isFalse);
            return http.Response('', 503);
          }
          expect(request.url.path, '/api/v1/chat/completions');
          expect(request.headers['Authorization'], 'Bearer backup-only');
          expect(request.headers.containsKey('x-goog-api-key'), isFalse);
          final body = jsonDecode(utf8.decode(request.bodyBytes));
          expect(body['model'], 'openrouter/free');
          expect(body['response_format']['type'], 'json_schema');
          expect(body['messages'].last['content'], 'I borrowed a pen');
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'finish_reason': 'stop',
                  'message': {'content': '{"requires_confirmation":true}'},
                },
              ],
            }),
            200,
          );
        }),
      );
      for (final attempt in [1, 2]) {
        final data = await adapter.understand('I borrowed a pen');
        expect(
          data['requires_confirmation'],
          isTrue,
          reason: 'attempt $attempt',
        );
      }
      expect(hosts, [
        'generativelanguage.googleapis.com',
        'openrouter.ai',
        'openrouter.ai',
      ]);
      expect(adapter.status, contains('OpenRouter responded'));
    },
  );

  test(
    'cancellation prevents sending the entry to a second provider',
    () async {
      var calls = 0;
      late final DirectAssistant adapter;
      adapter = DirectAssistant(
        groq: '',
        gemini: 'first',
        openRouter: 'second',
        client: () => MockClient((_) async {
          calls++;
          adapter.cancel();
          return http.Response('', 503);
        }),
      );
      await expectLater(adapter.understand('I spent 50'), throwsStateError);
      expect(calls, 1);
    },
  );

  test('Groq uses only its own token, signed PCM in a WAV and returns a transcript', () async {
    var calls = 0;
    final adapter = DirectAssistant(
      groq: 'audio-key',
      gemini: 'text-key',
      client: () => MockClient((request) async {
        calls++;
        expect(request.url.host, 'api.groq.com');
        expect(request.headers['Authorization'], 'Bearer audio-key');
        expect(request.headers.containsKey('x-goog-api-key'), isFalse);
        if (request.method == 'GET') {
          return http.Response('{"id":"whisper-large-v3","active":true}', 200);
        }
        expect(request.url.path, '/openai/v1/audio/transcriptions');
        final multipart = latin1.decode(request.bodyBytes);
        expect(multipart, contains('whisper-large-v3'));
        final offset = multipart.indexOf('RIFF');
        expect(offset, greaterThan(0));
        final header = ByteData.sublistView(
          request.bodyBytes,
          offset,
          offset + 44,
        );
        expect(header.getUint32(24, Endian.little), 16000);
        expect(header.getUint32(40, Endian.little), 8000);
        expect(multipart, isNot(contains('text-key')));
        return http.Response('{"text":"Maine Ali se sau rupay liye"}', 200);
      }),
    );
    expect(await adapter.voiceAvailable(), isTrue);
    await expectLater(
      adapter.transcribe(Uint8List(7999), 'auto'),
      throwsFormatException,
    );
    expect(await adapter.transcribe(Uint8List(8000), 'auto'), contains('Ali'));
    expect(calls, 2);
  });

  test(
    'only entries can reach Gemini and proposed transfers need confirmation',
    () async {
      var calls = 0;
      const prompt = 'I borrowed 100 from Ali';
      final c = TestSession()..testAllEntries = true;
      addTearDown(c.onClose);
      c.api = DirectAssistant(
        groq: '',
        gemini: 'text-key',
        client: () => MockClient((req) async {
          calls++;
          expect(req.url.host, 'generativelanguage.googleapis.com');
          expect(req.url.query, isEmpty);
          expect(req.headers['x-goog-api-key'], 'text-key');
          expect(req.headers.containsKey('Authorization'), isFalse);
          final body = jsonDecode(utf8.decode(req.bodyBytes));
          expect(body['contents'].single['parts'].single['text'], prompt);
          final response = {
            'requires_confirmation': true,
            'transactions': [
              {
                'source': prompt,
                'person': 'Ali',
                'amount': '100',
                'date': '',
                'intent': 'borrowed',
                'status': 'completed',
                'category': 'Other',
                'relatedTo': -1,
                'ambiguity': '',
                'explanation': 'Ali lent you money.',
              },
            ],
          };
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'finishReason': 'STOP',
                  'content': {
                    'parts': [
                      {'text': jsonEncode(response)},
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      for (final query in [
        'Database schema',
        'My spending this month',
        'Who owes me?',
        'I never borrowed from Ali',
      ]) {
        await c.reviewInput(query, online: true);
        expect(calls, 0);
      }
      await c.reviewInput(prompt, online: true);
      expect(calls, 1);
      expect(c.testStatus, contains('Gemini responded'));
      expect(c.reviews.single.d.intent, Intent.borrowed);
      expect(
        c.reviews.single.d.reasons.join(' '),
        contains('Ali lent you money'),
      );
      expect(c.reviews.single.saved, isFalse);
      c.accountChanged(null);
      expect(c.api, isNull);
    },
  );

  test('invalid or missing build credentials preserve the local parser and hide secrets', () async {
    final c = TestSession()..testAllEntries = true;
    addTearDown(c.onClose);
    c.api = DirectAssistant(
      groq: '',
      gemini: 'test-key',
      client: () =>
          MockClient((req) async => http.Response('test-key rejected', 403)),
    );
    await c.reviewInput('Maine Ahmed se ek pen liya', online: true);
    expect(c.testStatus, contains('HTTP 403'));
    expect(c.testStatus, isNot(contains('test-key')));
    expect(c.retryable, isTrue);
    expect(c.reviews.single.d.item, 'Pen');
    c.api = DirectAssistant(groq: '', gemini: '');
    await c.reviewInput('Maine Ali se sau rupay liye', online: true);
    expect(c.retryable, isFalse);
    expect(c.reviews.single.d.minor, 10000);
    expect(c.testStatus, contains('Local mode'));
  });
}
