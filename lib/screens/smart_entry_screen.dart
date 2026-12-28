import 'ledger_screen.dart';

import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

import '../services/smart_entry/voice_capture.dart';

import 'package:get/get.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart' hide Intent;

import '../controllers/smart_entry_controller.dart';
import '../database/local_database.dart';
import '../models/smart_transaction_draft.dart';
import '../services/smart_entry/lexicon.dart';
import '../services/smart_entry/speech_orchestrator.dart';
import '../services/smart_entry/speech_service.dart';

const forest = Color(0xff113E31),
    emerald = Color(0xff087F5B),
    warm = Color(0xffF6F7F2),
    ink = Color(0xff172922),
    muted = Color(0xff64736C),
    amber = Color(0xffB7791F),
    red = Color(0xffC2413A);
const gap = SizedBox(height: 12);
String money(int n) => '${n ~/ 100}.${(n % 100).toString().padLeft(2, '0')}';
String dateLabel(DateTime d) =>
    '${d.day}/${d.month}/${d.year}  ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
TextDirection direction(String s) => RegExp(r'^[^a-zA-Zء-ی]*[ء-ی]').hasMatch(s)
    ? TextDirection.rtl
    : TextDirection.ltr;

Future<void> openSmartEntry(BuildContext context, String currency) {
  final controller = SmartEntryController(currency);
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: warm,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => SmartEntrySheet(controller: controller),
  );
}

class SmartEntrySheet extends StatefulWidget {
  const SmartEntrySheet({
    super.key,
    required this.controller,
    this.orchestrator,
  });
  final SmartEntryController controller;
  final SpeechOrchestrator? orchestrator;
  @override
  State<SmartEntrySheet> createState() => _SheetState();
}

class _SheetState extends State<SmartEntrySheet> with WidgetsBindingObserver {
  final input = TextEditingController();
  final speech = SpeechService.instance;
  late final SpeechOrchestrator orchestrator;
  String before = '';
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

  Future<void> checkConnection() async {
    final epoch = ++_connectionEpoch;
    try {
      final connected = await orchestrator.networkConnected();
      final voiceReady = connected && await c.cloudVoiceAvailable();
      if (!mounted || epoch != _connectionEpoch) return;
      setState(() {
        networkConnected = connected;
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
    unawaited(
      orchestrator.startDeviceSpeech((text) {
        c.original = text;
        fill(text);
      }, allowOnline: networkConnected && allowAndroidOnline),
    );
  }

  Future<void> microphone() async {
    if (stopping) {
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
    if (!online) {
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
    if (!mounted) return;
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
      if (!mounted || device != capture || epoch != _voiceEpoch) {
        pcm.fillRange(0, pcm.length, 0);
        return;
      }
      setState(() => capture = null);
      await device.dispose();
      if (!mounted || epoch != _voiceEpoch) {
        pcm.fillRange(0, pcm.length, 0);
        return;
      }
      final text = await c.transcribe(pcm, 'auto');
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
    unawaited(checkConnection());
    networkSubscription = orchestrator.networkChanges.listen(
      (connected) {
        if (!mounted) return;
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
    if (!mounted) return;
    input.value = TextEditingValue(
      text: s,
      selection: TextSelection.collapsed(offset: s.length),
    );
    c.parse(s);
  }

  void submit() {
    FocusScope.of(context).unfocus();
    if (!listening) {
      c.reviewInput(input.text, online: networkConnected);
    }
  }

  @override
  Widget build(BuildContext context) => GetBuilder<SmartEntryController>(
    init: c,
    global: false,
    builder: (_) {
      if (c.expired) {
        return const SafeArea(
          child: ListTile(title: Text('Account changed. Reopen Smart Entry.')),
        );
      }
      final busy =
          c.processing || c.transcribing || c.reviews.any((r) => r.saving);
      final ready = c.reviews.isNotEmpty;
      return AnimatedPadding(
        duration: const Duration(milliseconds: 160),
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'AI Assistant',
                        style: TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                          color: forest,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: busy ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                if (c.warning != null)
                  Text(c.warning!, style: const TextStyle(color: amber)),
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
                    trailing: w.failure == null
                        ? null
                        : TextButton(
                            onPressed: () async {
                              if (w.uid != c.uid ||
                                  FirebaseAuth.instance.currentUser?.uid !=
                                      c.uid) {
                                return;
                              }
                              final action = await showDialog<String>(
                                context: context,
                                builder: (dialogContext) => AlertDialog(
                                  title: const Text('Review queued operation'),
                                  content: const Text(
                                    'Retry uses the original operation ID. Before discarding, verify whether the transaction was already recorded. Discard removes only the local queue entry.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dialogContext),
                                      child: const Text('Cancel'),
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dialogContext, 'retry'),
                                      child: const Text('Retry'),
                                    ),
                                    TextButton(
                                      onPressed: () => Navigator.pop(
                                        dialogContext,
                                        'discard',
                                      ),
                                      child: const Text('Discard'),
                                    ),
                                  ],
                                ),
                              );
                              if (FirebaseAuth.instance.currentUser?.uid !=
                                  c.uid) {
                                return;
                              }
                              if (action == 'retry') {
                                await DatabaseHelper.instance.retryPendingWrite(
                                  w.id,
                                  uid: c.uid,
                                );
                                await c.db.syncPendingWrites();
                              } else if (action == 'discard') {
                                await DatabaseHelper.instance
                                    .removePendingWrite(w.id);
                              }
                            },
                            child: const Text('Review'),
                          ),
                  ),
                if (!ready) ...[
                  gap,
                  VoiceAssistantHero(
                    busy: busy,
                    listening: listening,
                    processing: c.processing,
                    transcribing: c.transcribing,
                    hasTranscript: input.text.trim().isNotEmpty,
                    level: capture != null ? peak : speech.level,
                    onPressed: busy || !connectionKnown ? null : microphone,
                    onCancel: listening ? cancelVoice : null,
                  ),
                  if (!kIsWeb &&
                      defaultTargetPlatform == TargetPlatform.android &&
                      networkConnected &&
                      !online)
                    CheckboxListTile(
                      value: allowAndroidOnline,
                      onChanged: busy || listening
                          ? null
                          : (value) => setState(
                              () => allowAndroidOnline = value == true,
                            ),
                      title: const Text('Use Android online speech'),
                      subtitle: const Text(
                        'If the mic stops, enable this and tap again. Android may send audio to your speech provider.',
                      ),
                    ),
                  if (c.processing && input.text.trim().isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: SelectableText(
                        input.text,
                        textDirection: direction(input.text),
                      ),
                    ),
                  if (recordingError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        recordingError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: red),
                      ),
                    ),
                  if (speech.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        speech.error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: red),
                      ),
                    ),
                  if (c.notice != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        c.notice!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: amber),
                      ),
                    ),
                  if (c.retryable && !busy)
                    TextButton(
                      onPressed: submit,
                      child: const Text('Retry interpretation'),
                    ),
                  if (c.processing || c.transcribing) ...[
                    gap,
                    const LinearProgressIndicator(color: emerald),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () {
                          if (c.transcribing || stopping) {
                            cancelVoice();
                          } else {
                            c.cancelRequest();
                          }
                        },
                        child: const Text('Cancel'),
                      ),
                    ),
                  ],
                  if (!listening && !busy) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Or type instead',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Balance questions use loaded records. Voice may use Groq; unclear entries may use Gemini after Review.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                    gap,
                    TextField(
                      controller: input,
                      minLines: 1,
                      maxLines: 3,
                      maxLength: 500,
                      textDirection: direction(input.text),
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => submit(),
                      onChanged: (s) => c.parse(s),
                      decoration: InputDecoration(
                        hintText: 'Ask who owes you, or describe a payment…',
                        counterText: '',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                    if (input.text.isEmpty)
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final example in [
                            'Who owes me?',
                            'My groups',
                            'I lent Ahmed 500',
                          ])
                            ActionChip(
                              label: Text(example),
                              onPressed: () => fill(example),
                            ),
                        ],
                      ),
                    if (c.original != null && c.original != input.text)
                      ExpansionTile(
                        title: const Text('Original transcript'),
                        children: [
                          SelectableText(
                            c.original!,
                            textDirection: direction(c.original!),
                          ),
                        ],
                      ),
                    gap,
                    primary(
                      'Review',
                      input.text.trim().isEmpty ? null : submit,
                    ),
                  ],
                ],
                if (c.answer case final answer?) ...[
                  gap,
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            answer.title,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          for (final line in answer.lines)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: SelectableText(line),
                            ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            children: [
                              for (final id in answer.choices)
                                ActionChip(
                                  label: Text(
                                    id.isEmpty ? 'Unlinked records' : id,
                                  ),
                                  onPressed: () => c.chooseContact(id),
                                ),
                              if (answer.choices.isEmpty)
                                for (final prompt in [
                                  'Who owes me?',
                                  'How much do I owe?',
                                  'Due next 7 days',
                                  'Pending sync',
                                ])
                                  ActionChip(
                                    label: Text(prompt),
                                    onPressed: () {
                                      fill(prompt);
                                      submit();
                                    },
                                  ),
                            ],
                          ),
                          Text(
                            c.pendingLoaded
                                ? '${c.payments.length} pending locally'
                                : 'Queue status unavailable',
                            style: const TextStyle(color: muted),
                          ),
                          const Text(
                            'Based on loaded records, which may be cached. No changes made.',
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (ready && !busy && !listening)
                  TextButton.icon(
                    onPressed: () => fill(''),
                    icon: const Icon(Icons.add_comment_outlined),
                    label: const Text('New entry or follow-up'),
                  ),
                if (ready && !listening)
                  for (final r in c.reviews) ...[
                    gap,
                    ReviewCard(key: ObjectKey(r), review: r, controller: c),
                  ],
                const SizedBox(height: 16),
                ConnectionIndicator(
                  networkConnected: networkConnected,
                  cloudAvailable: online,
                  activeLocalSpeech: !online && speech.active,
                  known: connectionKnown,
                  failed: connectionFailed,
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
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

class VoiceAssistantHero extends StatefulWidget {
  const VoiceAssistantHero({
    super.key,
    required this.busy,
    required this.listening,
    required this.processing,
    required this.transcribing,
    required this.hasTranscript,
    required this.level,
    required this.onPressed,
    required this.onCancel,
  });

  final bool busy;
  final bool listening;
  final bool processing;
  final bool transcribing;
  final bool hasTranscript;
  final double level;
  final VoidCallback? onPressed;
  final VoidCallback? onCancel;

  @override
  State<VoiceAssistantHero> createState() => _VoiceAssistantHeroState();
}

class _VoiceAssistantHeroState extends State<VoiceAssistantHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void initState() {
    super.initState();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant VoiceAssistantHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listening != widget.listening ||
        oldWidget.processing != widget.processing ||
        oldWidget.transcribing != widget.transcribing) {
      _syncPulse();
    }
  }

  void _syncPulse() {
    if (widget.listening || widget.processing || widget.transcribing) {
      _pulse.repeat();
    } else {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.processing
        ? 'Understanding your entry'
        : widget.transcribing
        ? 'Transcribing your voice'
        : widget.listening
        ? 'Listening'
        : widget.hasTranscript
        ? 'Review your words'
        : 'Tap to speak';
    final subtitle = widget.processing
        ? 'Checking the details before review…'
        : widget.transcribing
        ? 'Your audio is being recognized securely.'
        : widget.listening
        ? 'Tap the microphone to finish'
        : widget.hasTranscript
        ? 'Edit the transcript or continue to review.'
        : 'Try: “Ali se 2 hazar udhaar liye.”';

    return Column(
      children: [
        const SizedBox(height: 8),
        SizedBox(
          width: 164,
          height: 164,
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, child) {
              final active =
                  widget.listening || widget.processing || widget.transcribing;
              return Stack(
                alignment: Alignment.center,
                children: [
                  for (var ring = 0; ring < 3; ring++)
                    Transform.scale(
                      scale: active
                          ? 0.88 + ((_pulse.value + ring / 3) % 1) * 0.38
                          : 0.94 + ring * 0.09,
                      child: Container(
                        width: 104,
                        height: 104,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: emerald.withValues(
                              alpha: active
                                  ? (0.18 - ring * 0.045)
                                        .clamp(0.0, 1.0)
                                        .toDouble()
                                  : 0.08,
                            ),
                          ),
                        ),
                      ),
                    ),
                  child!,
                ],
              );
            },
            child: Material(
              color: widget.onPressed == null ? muted : forest,
              shape: const CircleBorder(),
              elevation: 5,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: widget.onPressed,
                child: SizedBox(
                  width: 82,
                  height: 82,
                  child: Icon(
                    widget.listening ? Icons.stop_rounded : Icons.mic_rounded,
                    color: Colors.white,
                    size: 36,
                  ),
                ),
              ),
            ),
          ),
        ),
        Text(
          title,
          style: const TextStyle(
            color: forest,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(color: muted, fontSize: 13),
        ),
        if (widget.listening) ...[
          const SizedBox(height: 10),
          AudioWaveform(level: widget.level),
          if (widget.onCancel != null)
            TextButton(onPressed: widget.onCancel, child: const Text('Cancel')),
        ] else if (widget.busy) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: 30,
            height: 30,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: emerald.withValues(alpha: 0.8),
            ),
          ),
        ],
      ],
    );
  }
}

class AudioWaveform extends StatelessWidget {
  const AudioWaveform({super.key, required this.level});
  final double level;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 24,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < 9; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            width: 4,
            height:
                4.0 +
                (level.clamp(0.0, 1.0) * (8 - (i - 4).abs()).clamp(1, 8))
                    .toDouble(),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              color: emerald.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ],
    ),
  );
}

class ConnectionIndicator extends StatelessWidget {
  const ConnectionIndicator({
    super.key,
    required this.networkConnected,
    required this.cloudAvailable,
    required this.activeLocalSpeech,
    required this.known,
    required this.failed,
  });

  final bool networkConnected;
  final bool cloudAvailable;
  final bool activeLocalSpeech;
  final bool known;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final label = failed
        ? 'Connection unknown · device speech if supported'
        : !known
        ? 'Checking connection'
        : activeLocalSpeech
        ? 'Device speech active'
        : !networkConnected
        ? 'Offline · device speech if supported'
        : cloudAvailable
        ? 'Online · Groq voice ready'
        : 'Using phone speech · Groq unavailable';
    final color = !known
        ? muted
        : cloudAvailable && !failed
        ? emerald
        : amber;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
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
            textAlign: TextAlign.center,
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
  const ReviewCard({super.key, required this.review, required this.controller});
  final Review review;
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
    final show = edit || d.question != null;
    final problem = c.validate(r);
    final options = matchingDebts(d, c.debts);
    final summary = [
      if (d.person.isNotEmpty) d.person,
      if (d.intent.item)
        d.item
      else if (d.minor != null)
        '${d.currency} ${money(d.minor!)}',
      if (shared || d.personal) d.category,
    ].join('  ·  ');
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
                          edit = true;
                          r.debtId = null;
                          if (i != Intent.shared) {
                            r.group = null;
                            r.selected.clear();
                            r.payer = null;
                            r.listener?.cancel();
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
                if (d.intent.item)
                  field('Item', d.item, (s) => d.item = s)
                else ...[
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
                  if (d.minor != null)
                    for (final e in r.participants.asMap().entries)
                      Text(
                        '${e.value.name} · ${money(d.minor! ~/ r.participants.length + (e.key < d.minor! % r.participants.length ? 1 : 0))}',
                      ),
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
