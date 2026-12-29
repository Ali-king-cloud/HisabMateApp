import 'ledger_screen.dart';

import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

import '../services/smart_entry/voice_capture.dart';
import '../services/smart_entry/direct_assistant.dart';
import '../database/local_database.dart';

import 'package:get/get.dart';

import 'package:material_ui/material_ui.dart' hide Intent;

import '../controllers/smart_entry_controller.dart';

import '../models/smart_transaction_draft.dart';
import '../services/smart_entry/lexicon.dart';
import '../services/smart_entry/speech_orchestrator.dart';
import '../services/smart_entry/speech_service.dart';

const forest = Color(0xff113E31),
    emerald = Color(0xff087F5B),
    warm = Color(0xffF6F7F2),
    ink = Color(0xff172922),
    muted = Color(0xff64736C),
    amber = Color(0xff865311),
    red = Color(0xffC2413A);
const gap = SizedBox(height: 12);
String money(int n) => '${n ~/ 100}.${(n % 100).toString().padLeft(2, '0')}';
String dateLabel(DateTime d) =>
    '${d.day}/${d.month}/${d.year}  ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
TextDirection direction(String s) => RegExp(r'^[^a-zA-Zء-ی]*[ء-ی]').hasMatch(s)
    ? TextDirection.rtl
    : TextDirection.ltr;

Future<void> openSmartEntry(
  BuildContext context,
  String currency, {
  String userName = 'You',
}) {
  final controller = SmartEntryController(currency);
  return Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) =>
          AssistantScreen(controller: controller, userName: userName),
    ),
  );
}

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({
    super.key,
    required this.controller,
    this.orchestrator,
    this.userName = 'You',
  });
  final SmartEntryController controller;
  final SpeechOrchestrator? orchestrator;
  final String userName;
  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen>
    with WidgetsBindingObserver {
  final input = TextEditingController();
  final speech = SpeechService.instance;
  late final SpeechOrchestrator orchestrator;
  String before = '';
  String current = '';
  final latest = GlobalKey();
  final history = <({String prompt, String reply})>[];
  bool deviceOnly = false;
  bool loadingSettings = false;
  DirectAssistant? get provider => c.directClient;
  bool get useCloud => online && !deviceOnly;
  bool get busy =>
      loadingSettings ||
      c.processing ||
      c.transcribing ||
      stopping ||
      c.reviews.any((r) => r.saving);
  int _connectionEpoch = 0;
  int _voiceEpoch = 0;
  bool networkConnected = false;
  bool allowAndroidOnline = false;
  bool online = false,
      connectionKnown = false,
      connectionFailed = false,
      stopping = false;
  StreamSubscription<bool>? networkSubscription;
  VoiceCapture? capture;
  double peak = 0;
  String? recordingError;
  bool get listening => capture != null || speech.active;

  Future<void> restoreSettings() async {
    final client = provider;
    if (client != null) {
      loadingSettings = true;
      try {
        final saved = await DatabaseHelper.instance.assistantSettings(c.uid);
        if (!mounted || c.expired) return;
        if (saved != null) {
          c.setProviders(
            ChatProvider.values.byName(saved['chat'] as String),
            VoiceProvider.values.byName(saved['voice'] as String),
            saved['reports'] == 1,
          );
          deviceOnly = saved['device'] == 1;
          if (const ['en', 'ur', 'hi'].contains(saved['language'])) {
            orchestrator.language = saved['language'] as String;
          }
        }
      } catch (_) {
        if (!mounted || c.expired) return;
        c.shareReports = false;
        recordingError = 'Could not load preferences. Report sharing is off.';
      }
      if (!mounted || c.expired) return;
      setState(() => loadingSettings = false);
    }
    await checkConnection();
  }

  Future<void> rememberSettings() async {
    if (c.expired || !mounted) return;
    final client = provider;
    if (client == null) return;
    try {
      await DatabaseHelper.instance.saveAssistantSettings(
        c.uid,
        chat: client.chat.name,
        voice: client.voice.name,
        reports: c.shareReports,
        device: deviceOnly,
        language: orchestrator.language,
      );
    } catch (_) {
      if (mounted && !c.expired) {
        setState(() => recordingError = 'Settings apply to this chat only.');
      }
    }
  }

  Future<void> checkConnection() async {
    final epoch = ++_connectionEpoch;
    try {
      final connected = await orchestrator.networkConnected();
      if (!mounted || epoch != _connectionEpoch || c.expired) return;
      // Text interpretation does not depend on the voice availability check.
      setState(() => networkConnected = connected);
      final voiceReady =
          connected && !deviceOnly && await c.cloudVoiceAvailable();
      if (!mounted || epoch != _connectionEpoch || c.expired) return;
      setState(() {
        online = voiceReady;
        connectionKnown = true;
        connectionFailed = false;
      });
    } catch (error, stackTrace) {
      if (!mounted || epoch != _connectionEpoch) return;
      setState(() {
        networkConnected = false;
        online = false;
        connectionKnown = true;
        connectionFailed = true;
        recordingError = 'Could not check the connection. Device speech or typing may still work.';
      });
      developer.log(
        'Connection check failed.',
        name: 'HisabMate.assistant',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  void startDeviceSpeech() {
    final epoch = ++_voiceEpoch;
    unawaited(
      orchestrator.startDeviceSpeech((text) {
        if (!mounted || c.expired || epoch != _voiceEpoch) return;
        c.original = text;
        fill(text);
      }, allowOnline: networkConnected && allowAndroidOnline),
    );
  }

  Future<void> microphone() async {
    if (stopping || c.expired) {
      return;
    }
    if (speech.active) {
      await speech.end();
      return;
    }
    if (capture != null) {
      await stopRecording();
      return;
    }
    before = input.text;
    FocusScope.of(context).unfocus();
    if (!connectionKnown) {
      setState(() {
        recordingError = 'Checking your connection. Please try again shortly.';
      });
      return;
    }
    if (!useCloud) {
      recordingError = null;
      startDeviceSpeech();
      return;
    }
    final device = VoiceCapture();
    setState(() {
      capture = device;
      recordingError = null;
    });
    try {
      await device.start(
        (v) {
          if (mounted && device == capture) {
            setState(() => peak = v);
          }
        },
        () {
          if (device == capture) {
            stopRecording();
          }
        },
        () {
          if (device == capture) {
            unawaited(recordingFailed());
          }
        },
      );
    } catch (error, stackTrace) {
      if (mounted && capture == device) {
        developer.log(
          'Cloud audio capture failed.',
          name: 'HisabMate.assistant',
          error: error,
          stackTrace: stackTrace,
        );
        await recordingFailed();
      }
    }
  }

  Future<void> recordingFailed() async {
    final device = capture;
    if (device == null) return;
    await device.dispose();
    if (!mounted || c.expired || capture != device) return;
    setState(() {
      capture = null;
      recordingError = 'Cloud audio capture failed. Switching to device speech; please repeat the phrase.';
    });
    startDeviceSpeech();
  }

  Future<void> stopRecording() async {
    final device = capture;
    if (device == null || stopping) {
      return;
    }
    stopping = true;
    final epoch = ++_voiceEpoch;
    try {
      final pcm = await device.finish();
      if (!mounted || c.expired || device != capture || epoch != _voiceEpoch) {
        pcm.fillRange(0, pcm.length, 0);
        return;
      }
      setState(() => capture = null);
      await device.dispose();
      if (!mounted || c.expired || epoch != _voiceEpoch) {
        pcm.fillRange(0, pcm.length, 0);
        return;
      }
      final text = await c.transcribe(
        pcm,
        c.directTesting ? orchestrator.language : 'auto',
      );
      if (text != null && mounted && epoch == _voiceEpoch) {
        fill(text);
      } else if (mounted && epoch == _voiceEpoch && c.transcriptionFailed) {
        recordingError = 'Cloud speech is unavailable. Switched to device speech; please say it again.';
        startDeviceSpeech();
      }
    } catch (_) {
      if (mounted && epoch == _voiceEpoch) {
        setState(
          () => recordingError = 'No recording received. Try again or type.',
        );
      }
    } finally {
      if (capture == device) {
        capture = null;
      }
      stopping = false;
      await device.dispose();
      changed();
    }
  }

  void cancelVoice() {
    _voiceEpoch++;
    c.cancelRequest();
    if (capture != null) {
      unawaited(capture!.dispose());
      setState(() => capture = null);
      fill(before);
    } else {
      unawaited(speech.end(cancel: true));
      fill(before);
    }
  }

  SmartEntryController get c => widget.controller;
  @override
  void initState() {
    super.initState();
    orchestrator = widget.orchestrator ?? SpeechOrchestrator();
    WidgetsBinding.instance.addObserver(this);
    speech.addListener(changed);
    unawaited(restoreSettings());
    networkSubscription = orchestrator.networkChanges.listen(
      (connected) {
        if (!mounted || loadingSettings) return;
        if (connected) {
          setState(() => connectionKnown = false);
          unawaited(checkConnection());
        } else {
          _connectionEpoch++;
          setState(() {
            networkConnected = false;
            online = false;
            connectionKnown = true;
            connectionFailed = false;
          });
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!mounted) return;
        _connectionEpoch++;
        setState(() {
          networkConnected = false;
          online = false;
          connectionKnown = true;
          connectionFailed = true;
          recordingError = 'Connection monitoring failed. Device speech or typing may still work.';
        });
        developer.log(
          'Connection monitoring failed.',
          name: 'HisabMate.assistant',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused &&
        (capture != null || speech.active || c.transcribing || stopping)) {
      cancelVoice();
    }
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _connectionEpoch++;
    _voiceEpoch++;
    WidgetsBinding.instance.removeObserver(this);
    speech.removeListener(changed);
    networkSubscription?.cancel();
    capture?.dispose();
    capture = null;
    if (speech.active) speech.end(cancel: true);
    c.onDelete();
    input.dispose();
    super.dispose();
  }

  void fill(String s) {
    if (!mounted || c.expired) return;
    input.value = TextEditingValue(
      text: s,
      selection: TextSelection.collapsed(offset: s.length),
    );
  }

  void submit([String? prompt]) {
    final text = (prompt ?? input.text).trim();
    if (text.isEmpty || busy || listening || c.expired) return;
    FocusScope.of(context).unfocus();
    if (current.isNotEmpty) {
      // Freeze old turns as text. Only the current review can submit a write.
      final answer = c.answer;
      final reply = [
        if (answer != null) ...[
          answer.title,
          ...answer.lines.take(5),
          if (answer.lines.length > 5) 'Ask again for the full list.',
        ],
        for (final review in c.reviews)
          '${review.saved ? 'Saved locally' : 'Not saved'} · ${review.d.intent.label}\n${_description(review.d, widget.userName)}',
      ].join('\n');
      if (history.length >= 30) history.removeAt(0);
      history.add((
        prompt: current,
        reply: reply.isEmpty ? 'Cancelled' : reply,
      ));
    }
    setState(() {
      current = text;
      recordingError = null;
      input.clear();
    });
    unawaited(c.reviewInput(text, online: networkConnected));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = latest.currentContext;
      if (mounted && target != null) Scrollable.ensureVisible(target);
    });
  }

  Future<void> voiceOptions() async {
    final options =
        await showDialog<
          ({
            String language,
            bool local,
            bool network,
            bool all,
            ChatProvider chat,
            VoiceProvider voice,
            bool reports,
          })
        >(
          context: context,
          builder: (dialogContext) {
            var language = orchestrator.language;
            var local = deviceOnly;
            var network = allowAndroidOnline;
            var all = c.testAllEntries;
            var chat = provider?.chat ?? ChatProvider.auto;
            var voice = provider?.voice ?? VoiceProvider.groq;
            var reports = c.shareReports;
            return StatefulBuilder(
              builder: (_, update) => AlertDialog(
                scrollable: true,
                title: Text(
                  c.directTesting ? 'AI & voice settings' : 'Voice settings',
                ),
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (c.directTesting) ...[
                      const Text(
                        'Chat provider',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final choice in ChatProvider.values)
                            ChoiceChip(
                              label: Text(choice.label),
                              selected: chat == choice,
                              onSelected: (_) => update(() => chat = choice),
                            ),
                        ],
                      ),
                      Text(
                        chat == ChatProvider.auto
                            ? 'Auto tries Groq, then Gemini and OpenRouter on temporary errors.'
                            : 'Only ${chat.label} receives online text. If unavailable, local results stay visible.',
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Use my records for answers'),
                        subtitle: const Text(
                          'Sends your question and matching report details, including names and amounts, to the chat provider. Turn off for local reports.',
                        ),
                        value: reports,
                        onChanged: (v) => update(() => reports = v == true),
                      ),
                      const Text(
                        'Voice provider',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final choice in VoiceProvider.values)
                            ChoiceChip(
                              label: Text(choice.label),
                              selected: !local && voice == choice,
                              onSelected: (_) => update(() {
                                voice = choice;
                                local = false;
                              }),
                            ),
                          ChoiceChip(
                            label: const Text('Device'),
                            selected: local,
                            onSelected: (_) => update(() => local = true),
                          ),
                        ],
                      ),
                      gap,
                    ],
                    Text(
                      c.directTesting ? 'Speech language' : 'Device language',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final code in const {
                          'ur': 'Urdu',
                          'hi': 'Hindi',
                          'en': 'English',
                        }.entries)
                          ChoiceChip(
                            label: Text(code.value),
                            selected: language == code.key,
                            onSelected: (_) =>
                                update(() => language = code.key),
                          ),
                      ],
                    ),
                    gap,
                    const Text(
                      'Offline recognition needs a language pack on your device.',
                    ),
                    if (!c.directTesting)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: local,
                        onChanged: (v) => update(() => local = v == true),
                        title: const Text('Prefer device speech'),
                        subtitle: const Text(
                          'Otherwise, Groq transcribes your audio when available.',
                        ),
                      ),
                    if (c.directTesting)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: all,
                        onChanged: (v) => update(() => all = v == true),
                        title: const Text(
                          'Also send clear entries for AI review',
                        ),
                        subtitle: const Text(
                          'Turn off to review clear transactions locally.',
                        ),
                      ),
                    if (!kIsWeb &&
                        defaultTargetPlatform == TargetPlatform.android)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: network,
                        onChanged: (v) => update(() => network = v == true),
                        title: const Text('Use Android online speech'),
                        subtitle: const Text(
                          'When connected, Android may send audio to your speech provider.',
                        ),
                      ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, (
                      language: language,
                      local: local,
                      network: network,
                      all: all,
                      chat: chat,
                      voice: voice,
                      reports: reports,
                    )),
                    child: const Text('Apply'),
                  ),
                ],
              ),
            );
          },
        );
    if (!mounted || c.expired || options == null) return;
    if (c.directTesting) {
      c.setProviders(options.chat, options.voice, options.reports);
    }
    setState(() {
      orchestrator.language = options.language;
      deviceOnly = options.local;
      allowAndroidOnline = options.network;
      if (c.directTesting) c.testAllEntries = options.all;
    });
    unawaited(rememberSettings());
    setState(() => connectionKnown = false);
    unawaited(checkConnection());
  }

  Widget header() => Row(
    children: [
      BackButton(onPressed: () => Navigator.maybePop(context)),
      const CircleAvatar(
        backgroundColor: forest,
        foregroundColor: Colors.white,
        child: Icon(Icons.auto_awesome_rounded, size: 21),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'AI Assistant',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: forest,
              ),
            ),
            ConnectionIndicator(
              voiceName: provider?.voice.label ?? 'Groq',
              networkConnected: networkConnected,
              cloudAvailable: useCloud,
              activeLocalSpeech: speech.active,
              known: connectionKnown,
              failed: connectionFailed,
              deviceOnly: deviceOnly,
              language: orchestrator.language,
              allowAndroidOnline: allowAndroidOnline,
            ),
          ],
        ),
      ),
      IconButton(
        tooltip: c.directTesting ? 'AI & voice settings' : 'Voice settings',
        onPressed: busy || listening ? null : voiceOptions,
        icon: const Icon(Icons.tune_rounded),
      ),
    ],
  );

  Widget welcome() => Padding(
    padding: const EdgeInsets.fromLTRB(2, 22, 2, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.userName == 'You' ? 'Hello!' : 'Hi, ${widget.userName}.',
          style: const TextStyle(
            fontSize: 29,
            letterSpacing: -.7,
            fontWeight: FontWeight.w700,
            color: forest,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Ask about your records or tell me what happened. You’ll review every entry before it’s saved.',
          style: TextStyle(fontSize: 16, height: 1.45, color: ink),
        ),
        const SizedBox(height: 28),
        const Text(
          'TRY ASKING',
          style: TextStyle(
            color: muted,
            fontWeight: FontWeight.w700,
            fontSize: 12,
            letterSpacing: 1.3,
          ),
        ),
        const SizedBox(height: 8),
        for (final example in const [
          (Icons.receipt_long_outlined, 'How much do I owe?'),
          (Icons.account_balance_wallet_outlined, 'Who owes me?'),
          (Icons.bar_chart_rounded, 'My spending this month'),
          (Icons.groups_outlined, 'My groups'),
          (Icons.storage_rounded, 'Database schema'),
          (Icons.edit_note_rounded, 'Maine Ali se sau rupay liye'),
        ])
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: busy || listening ? null : () => submit(example.$2),
              child: Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0xffDCE4DC))),
                ),
                child: Row(
                  children: [
                    Icon(example.$1, color: emerald, size: 23),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        example.$2,
                        style: const TextStyle(
                          color: forest,
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.north_east_rounded,
                      size: 18,
                      color: muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        gap,
        const Text(
          'This chat clears when you leave. Saved records stay in your account.',
          style: TextStyle(color: muted, fontSize: 13),
        ),
      ],
    ),
  );

  Widget thread() {
    final answer = c.answer;
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (c.warning != null)
            Text(c.warning!, style: const TextStyle(color: amber)),
          if (c.payments.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('${c.payments.length} pending locally'),
              children: [
                for (final w in c.payments)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${w.entity.replaceAll('_', ' ')} · ${w.payload['personName'] ?? w.payload['title'] ?? w.payload['itemName'] ?? w.documentId}',
                    ),
                    subtitle: Text(
                      w.failure ??
                          (w.nextAttemptAt == null
                              ? 'Waiting for sync'
                              : 'Retry scheduled'),
                    ),
                    trailing: TextButton(
                      onPressed: () async {
                        final action = await showDialog<String>(
                          context: context,
                          builder: (dialogContext) => AlertDialog(
                            title: const Text('Review queued operation'),
                            content: const Text(
                              'Retry uses the original operation ID. Before discarding, verify whether the transaction was already recorded. Discard removes only the local queue entry.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dialogContext),
                                child: const Text('Cancel'),
                              ),
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(dialogContext, 'retry'),
                                child: const Text('Retry'),
                              ),
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(dialogContext, 'discard'),
                                child: const Text('Discard'),
                              ),
                            ],
                          ),
                        );
                        if (action != null) await c.managePending(w, action);
                      },
                      child: const Text('Manage'),
                    ),
                  ),
              ],
            ),
          if (current.isEmpty) welcome(),
          for (final turn in history) ...[
            _Bubble(text: turn.prompt, outgoing: true),
            _Bubble(text: turn.reply),
          ],
          if (current.isNotEmpty) ...[
            _Bubble(key: latest, text: current, outgoing: true),
            if (c.original != null && c.original != current)
              ExpansionTile(
                title: const Text('Original transcript'),
                children: [
                  SelectableText(
                    c.original!,
                    textDirection: direction(c.original!),
                  ),
                ],
              ),
            if (answer != null)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      answer.title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: forest,
                      ),
                    ),
                    gap,
                    if (c.explaining) const LinearProgressIndicator(),
                    if (c.reportReply != null) ...[
                      Text(
                        '${c.reportProvider ?? "AI"} · Summary',
                        style: const TextStyle(
                          color: emerald,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SelectableText(
                        c.reportReply!,
                        style: const TextStyle(
                          fontSize: 16,
                          height: 1.4,
                          color: ink,
                        ),
                      ),
                      const Divider(height: 24),
                    ],
                    for (final line in answer.lines)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SelectableText(
                          line,
                          style: const TextStyle(
                            fontSize: 15,
                            color: ink,
                            height: 1.4,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    for (final id in answer.choices)
                      TextButton(
                        onPressed: () => c.chooseContact(id),
                        child: Text(id.isEmpty ? 'Unlinked records' : id),
                      ),
                    if (c.directTesting &&
                        c.shareReports &&
                        networkConnected &&
                        !c.explaining &&
                        answer.choices.isEmpty &&
                        c.canExplain)
                      TextButton.icon(
                        icon: const Icon(Icons.refresh, size: 18),
                        onPressed: busy || listening
                            ? null
                            : () => c.refreshReport(current),
                        label: Text(
                          'Ask ${provider?.chat.label ?? "AI"} again',
                        ),
                      ),
                    const Text(
                      'Read only · Records may be cached.',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            for (final r in c.reviews) ...[
              gap,
              ReviewCard(
                key: ObjectKey(r),
                review: r,
                controller: c,
                userName: widget.userName,
              ),
            ],
            if (c.retryable && !busy)
              TextButton(
                onPressed: () =>
                    c.reviewInput(current, online: networkConnected),
                child: const Text('Retry interpretation'),
              ),
          ],
        ],
      ),
    );
  }

  Widget composer() {
    final voiceBusy = listening || c.transcribing || stopping;
    final message = recordingError ?? speech.error ?? c.notice;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (message != null)
            Text(message, style: const TextStyle(color: amber)),
          if (voiceBusy || c.processing) ...[
            LinearProgressIndicator(
              value: listening ? (capture != null ? peak : speech.level) : null,
              color: emerald,
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    listening
                        ? 'Listening…'
                        : c.processing
                        ? 'Reading your entry…'
                        : 'Transcribing…',
                  ),
                ),
                TextButton(
                  onPressed: voiceBusy
                      ? cancelVoice
                      : () {
                          c.cancelRequest();
                          fill(current);
                        },
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ] else if (c.directTesting) ...[
            Text(
              c.testStatus,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: ink,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (current.isEmpty)
              Text(
                c.shareReports
                    ? 'Online chat uses matching record details, including names and amounts. Manage sharing in AI settings.'
                    : 'Finance reports stay local. Voice and transaction text use your chosen providers.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            const SizedBox(height: 6),
          ] else if (current.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Online, Groq may transcribe audio and Gemini may review unclear entries.',
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ),
          Row(
            children: [
              IconButton(
                tooltip: listening ? 'Stop recording' : 'Tap to speak',
                onPressed: busy || !connectionKnown ? null : microphone,
                icon: Icon(
                  listening ? Icons.stop_circle_rounded : Icons.mic_rounded,
                  color: listening ? red : emerald,
                  size: 28,
                ),
              ),
              Expanded(
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: input,
                  builder: (_, value, _) => TextField(
                    key: const ValueKey('assistant-composer'),
                    controller: input,
                    minLines: 1,
                    maxLines: 3,
                    maxLength: 500,
                    textInputAction: TextInputAction.send,
                    textDirection: direction(value.text),
                    readOnly: voiceBusy || busy,
                    onSubmitted: (_) => submit(),
                    decoration: InputDecoration(
                      hintText: current.isEmpty ? 'Ask or record…' : 'Reply…',
                      counterText: '',
                      filled: true,
                      fillColor: warm,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: input,
                builder: (_, value, _) => IconButton.filled(
                  tooltip: 'Send',
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    backgroundColor: forest,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(0xffDFEAE3),
                    disabledForegroundColor: muted,
                  ),
                  onPressed: busy || voiceBusy || value.text.trim().isEmpty
                      ? null
                      : () => submit(),
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => GetBuilder<SmartEntryController>(
    init: c,
    global: false,
    builder: (_) {
      if (c.expired) {
        history.clear();
        current = '';
        before = '';
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          input.clear();
          if (listening || stopping) cancelVoice();
        });
        return Scaffold(
          appBar: AppBar(),
          body: const SafeArea(
            child: ListTile(
              title: Text('Account changed. Reopen AI Assistant.'),
            ),
          ),
        );
      }
      return Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (_, constraints) {
              final compact = constraints.maxHeight < 350;
              return Column(
                children: [
                  if (!compact)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            header(),
                            if (c.directTesting && !c.expired)
                              TextButton.icon(
                                onPressed: busy || listening
                                    ? null
                                    : voiceOptions,
                                icon: const Icon(Icons.expand_more, size: 18),
                                label: Text(
                                  'Chat · ${provider?.chat.label ?? "Local"}     Voice · ${deviceOnly ? "Device" : provider?.voice.label ?? "Device"}',
                                  style: const TextStyle(
                                    color: forest,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: ColoredBox(
                      color: warm,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 720),
                          child: SizedBox.expand(child: thread()),
                        ),
                      ),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 720,
                      maxHeight: constraints.maxHeight * 0.55,
                    ),
                    child: SingleChildScrollView(child: composer()),
                  ),
                ],
              );
            },
          ),
        ),
      );
    },
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({super.key, required this.text, this.outgoing = false});
  final String text;
  final bool outgoing;
  @override
  Widget build(BuildContext context) => Align(
    alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: .88,
      child: Align(
        alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: EdgeInsets.only(top: outgoing ? 18 : 8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: outgoing ? const Color(0xffD9F2E5) : Colors.white,
            borderRadius: BorderRadius.circular(18).copyWith(
              bottomRight: Radius.circular(outgoing ? 3 : 18),
              bottomLeft: Radius.circular(outgoing ? 18 : 3),
            ),
          ),
          child: Text(
            text,
            textDirection: direction(text),
            style: const TextStyle(color: ink, fontSize: 16, height: 1.35),
          ),
        ),
      ),
    ),
  );
}

String _description(SmartDraft d, String user) {
  final value = d.intent.item
      ? '${d.quantity} × ${d.item}'
      : d.minor == null
      ? ''
      : '${d.currency} ${money(d.minor!)}';
  if (d.blocked ||
      value.isEmpty ||
      d.person.isEmpty ||
      d.intent == Intent.unknown) {
    return [
      if (d.person.isNotEmpty) d.person,
      if (value.isNotEmpty) value,
      if (d.personal || d.intent == Intent.shared) d.category,
    ].join(' · ');
  }
  return switch (d.intent) {
    Intent.lent || Intent.itemLent => '$user lent $value to ${d.person}',
    Intent.borrowed ||
    Intent.itemBorrowed => '$user borrowed $value from ${d.person}',
    Intent.received => '${d.person} repaid $value to $user',
    Intent.repaid => '$user repaid $value to ${d.person}',
    _ => value,
  };
}

Widget primary(String label, VoidCallback? action) => FilledButton(
  style: FilledButton.styleFrom(
    backgroundColor: forest,
    minimumSize: const Size(48, 52),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
  ),
  onPressed: action,
  child: Text(label),
);

class ConnectionIndicator extends StatelessWidget {
  const ConnectionIndicator({
    super.key,
    this.voiceName = 'Groq',
    required this.networkConnected,
    required this.cloudAvailable,
    required this.activeLocalSpeech,
    required this.known,
    required this.failed,
    required this.deviceOnly,
    required this.language,
    required this.allowAndroidOnline,
  });

  final bool networkConnected;
  final bool cloudAvailable;
  final bool activeLocalSpeech;
  final bool known;
  final bool failed, deviceOnly, allowAndroidOnline;
  final String language;
  final String voiceName;

  @override
  Widget build(BuildContext context) {
    final locale =
        const {'ur': 'Urdu', 'hi': 'Hindi', 'en': 'English'}[language] ??
        language;
    final label = failed
        ? 'Device speech · $locale'
        : !known
        ? 'Checking connection'
        : activeLocalSpeech
        ? 'Device speech active'
        : !networkConnected
        ? 'Offline · $locale'
        : cloudAvailable
        ? 'Online · $voiceName voice ready · $locale'
        : allowAndroidOnline
        ? 'Android online · $locale'
        : deviceOnly
        ? 'Device · $locale'
        : '$voiceName unavailable · $locale';
    final color = !known
        ? muted
        : cloudAvailable && !failed
        ? emerald
        : amber;

    return Row(
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            textAlign: TextAlign.start,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: color, fontSize: 12),
          ),
        ),
      ],
    );
  }
}

class ReviewCard extends StatefulWidget {
  const ReviewCard({
    super.key,
    required this.review,
    required this.controller,
    required this.userName,
  });
  final Review review;
  final String userName;
  final SmartEntryController controller;
  @override
  State<ReviewCard> createState() => _ReviewState();
}

class _ReviewState extends State<ReviewCard> {
  Review get r => widget.review;
  SmartDraft get d => r.d;
  SmartEntryController get c => widget.controller;
  bool edit = false;
  late final String originalName = d.alias ?? d.person;
  void change(VoidCallback fn) => setState(() {
    r.error = null;
    fn();
  });
  Future<void> pick(bool due) async {
    final initial = due ? d.due ?? d.date : d.date;
    final day = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (!mounted || day == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (!mounted || time == null) return;
    final value = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    change(() {
      if (due) {
        d.due = value;
        d.reminder = true;
      } else {
        d.date = value;
      }
      d.unresolved = false;
    });
  }

  Widget field(
    String label,
    String value,
    ValueChanged<String> onChange, {
    Key? key,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      key: key ?? ValueKey(label),
      initialValue: value,
      textDirection: direction(value),
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      ),
      onChanged: (s) => change(() {
        edit = true;
        onChange(s);
      }),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final shared = d.intent == Intent.shared;
    final show =
        edit ||
        d.question != null ||
        ((d.intent.loan || d.intent.item) && c.matches(d.person).length > 1);
    final problem = c.validate(r);
    final options = matchingDebts(d, c.debts);
    final summary = _description(d, widget.userName);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: AbsorbPointer(
        absorbing: r.saving,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              r.saved
                  ? 'Saved locally · ${d.intent.label}'
                  : d.blocked
                  ? 'Check wording'
                  : d.intent.label,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: emerald,
                fontSize: 16,
              ),
            ),
            if (summary.isNotEmpty)
              Text(
                summary,
                style: const TextStyle(
                  fontSize: 21,
                  fontFeatures: [FontFeature.tabularFigures()],
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
            if ((r.saved && d.personal) ||
                d.reasons.any((v) => v.contains('Saved records cannot')))
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const LedgerScreen()),
                ),
                child: const Text('Review personal expenses'),
              ),
            if (!r.saved && d.relatedTo != null)
              Text(
                'Linked to entry ${d.relatedTo! + 1}',
                style: const TextStyle(color: emerald),
              ),
            if (!r.saved)
              for (final reason in d.reasons)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(reason, style: const TextStyle(color: muted)),
                ),
            if (!r.saved && d.suggestion != null)
              Text(
                'Suggested type · ${d.suggestion!.label}. Select a type below.',
                style: const TextStyle(color: amber),
              ),
            if (r.saved &&
                !d.personal &&
                d.intent != Intent.shared &&
                originalName.isNotEmpty &&
                d.person.trim().isNotEmpty &&
                originalName.toLowerCase() != d.person.trim().toLowerCase())
              TextButton(
                onPressed: () {
                  final known =
                      c.memory.aliases[originalName.toLowerCase()] ==
                      d.person.trim();
                  c.saveAlias(originalName, known ? null : d.person.trim());
                },
                child: Text(
                  c.memory.aliases[originalName.toLowerCase()] ==
                          d.person.trim()
                      ? 'Forget $originalName'
                      : 'Remember $originalName as ${d.person.trim()} on this device',
                ),
              ),
            if (r.saved)
              const Text(
                'Saved on this device. Reopen AI Assistant to check synchronization.',
              )
            else if (d.blocked)
              Text(d.question!, style: const TextStyle(color: red))
            else ...[
              if (d.duplicate)
                const Text(
                  'Repeated entry. Check the other cards before saving.',
                  style: TextStyle(color: amber),
                ),
              if (d.confidence < 100)
                Text(
                  '${d.confidence}% of details identified',
                  style: const TextStyle(color: amber),
                ),
              if (problem != null)
                Text(problem, style: const TextStyle(color: amber)),
              if (show) ...[
                if (d.intent == Intent.unknown)
                  const Text(
                    'For another type of payment, rephrase the entry or close without saving.',
                    style: TextStyle(color: muted),
                  ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final i in Intent.values.where(
                      (i) => i != Intent.unknown,
                    ))
                      ChoiceChip(
                        label: Text(i.label),
                        selected: d.intent == i,
                        onSelected: (_) => change(() {
                          d.intent = i;
                          c.syncRecords();
                          edit = true;
                          r.debtId = null;
                          if (i != Intent.shared) {
                            r.group = null;
                            r.selected.clear();
                            r.payer = null;
                          }
                          if (i == Intent.expense || i == Intent.shared) {
                            d.person = '';
                          }
                          if (i.payment ||
                              i == Intent.shared ||
                              i == Intent.expense) {
                            d.due = null;
                            d.reminder = false;
                          }
                        }),
                      ),
                  ],
                ),
                if (!shared && !d.personal) ...[
                  field('Person', d.person, (s) {
                    d.person = s;
                    r.debtId = null;
                  }, key: ValueKey('person$personVersion')),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final name
                          in {...c.friends, ...c.debts.map((x) => x.personName)}
                              .where(
                                (n) => n.toLowerCase().startsWith(
                                  d.person.trim().toLowerCase(),
                                ),
                              )
                              .take(5))
                        ActionChip(
                          label: Text(name),
                          onPressed: () => change(() {
                            d.person = name;
                            personVersion++;
                            r.debtId = null;
                          }),
                        ),
                    ],
                  ),
                ],
                if ((d.intent.loan || d.intent.item) &&
                    c.matches(d.person).length > 1)
                  Wrap(
                    children: [
                      for (final id in c.matches(d.person))
                        ChoiceChip(
                          label: Text(id),
                          selected: r.contact == id,
                          onSelected: (_) => change(() => r.contact = id),
                        ),
                    ],
                  ),
                if (d.intent.item) ...[
                  field('Item', d.item, (s) => d.item = s),
                  field(
                    'Quantity',
                    d.quantity.toString(),
                    (s) => d.quantity = int.tryParse(s.trim()) ?? 0,
                  ),
                ] else ...[
                  field(
                    'Amount',
                    d.minor == null ? '' : money(d.minor!),
                    (s) => d.minor = amountOf(normalize(s), field: true),
                  ),
                  field('Currency', d.currency, (s) {
                    d.currency = s.trim().toUpperCase();
                    r.debtId = null;
                  }),
                  if (shared || d.personal)
                    field('Category', d.category, (s) => d.category = s),
                ],
              ],
              TextButton(
                onPressed: () => pick(false),
                child: Text('Transaction · ${dateLabel(d.date)}'),
              ),
              if (d.intent.loan || d.intent.item) ...[
                TextButton(
                  onPressed: () => pick(true),
                  child: Text(
                    d.due == null
                        ? 'Add due date'
                        : 'Due · ${dateLabel(d.due!)}',
                  ),
                ),
                if (d.due != null)
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilterChip(
                        label: const Text('Reminder'),
                        selected: d.reminder,
                        onSelected: (v) => change(() => d.reminder = v),
                      ),
                      TextButton(
                        onPressed: () => change(() {
                          d.due = null;
                          d.reminder = false;
                        }),
                        child: const Text('Remove due date'),
                      ),
                    ],
                  ),
                Text(
                  d.intent.loan ? 'Status · Pending' : 'Status · Active',
                  style: const TextStyle(color: muted),
                ),
              ],
              if (d.intent.payment)
                for (final x in options)
                  ChoiceChip(
                    label: Text(
                      '${x.title} · ${money(balance(x))} left\n${x.issuedDate == null ? '' : dateLabel(x.issuedDate!)}  #${x.debtId}',
                    ),
                    selected: x.debtId == r.debtId,
                    onSelected: (_) => change(() => r.debtId = x.debtId),
                  ),
              if (shared) ...[
                Text(
                  'Suggested equal split · You${d.people.isEmpty ? '' : ', ${d.people.join(', ')}'}',
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final g in c.groups)
                      ChoiceChip(
                        label: Text('${g.name} · ${g.currency}'),
                        selected: r.group == g.groupId,
                        onSelected: (_) => c.selectGroup(r, g.groupId!),
                      ),
                  ],
                ),
                if (r.group != null) ...[
                  if (!r.manualParticipants &&
                      d.people.any(
                        (n) => !r.participants.any(
                          (m) => m.name.toLowerCase() == n.toLowerCase(),
                        ),
                      ))
                    TextButton(
                      onPressed: () =>
                          change(() => r.manualParticipants = true),
                      child: const Text('Use only the people selected below'),
                    ),
                  const Text('Paid by'),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final m in r.members)
                        ChoiceChip(
                          label: Text(m.name),
                          selected: r.payer == m.memberId,
                          onSelected: (_) => change(() => r.payer = m.memberId),
                        ),
                    ],
                  ),
                  const Text('Split between'),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final m in r.members)
                        FilterChip(
                          label: Text(m.name),
                          selected: r.selected.contains(m.memberId),
                          onSelected: (v) => change(() {
                            r.manualParticipants = true;
                            if (v) {
                              r.selected.add(m.memberId!);
                            } else {
                              r.selected.remove(m.memberId);
                            }
                          }),
                        ),
                    ],
                  ),
                  for (final (name, minor) in r.sharePreview)
                    Text('$name · ${money(minor)}'),
                ],
              ],
              if (r.error != null)
                Text(r.error!, style: const TextStyle(color: red)),
              if (r.duplicateWarning && !r.saving)
                TextButton(
                  onPressed: problem == null
                      ? () {
                          r.identity?.allowDuplicate = true;
                          c.confirm(r);
                        }
                      : null,
                  child: const Text(
                    'Confirm a separate, identical transaction',
                  ),
                ),
              TextButton(
                onPressed: () => change(() => edit = !edit),
                child: Text(edit ? 'Finish editing' : 'Edit details'),
              ),
              if (r.saving)
                const LinearProgressIndicator()
              else
                primary(
                  'Confirm & Save',
                  problem == null ? () => c.confirm(r) : null,
                ),
            ],
          ],
        ),
      ),
    );
  }

  int personVersion = 0;
}
