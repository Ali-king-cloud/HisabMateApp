import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:typed_data';

import '../models/entry_review.dart';
import '../database/assistant_repository.dart';
import '../services/smart_entry/assistant_api.dart';
import '../services/smart_entry/direct_assistant.dart';
import '../services/smart_entry/financial_context.dart';
import '../services/smart_entry/assistant_session.dart';
import '../services/smart_entry/finance_query.dart';
import '../services/smart_entry/record_chat.dart';

import 'package:get/get.dart';

import '../database/local_database.dart';
import '../models/debt_model.dart';
import '../models/borrowed_item_model.dart';
import '../models/group_model.dart';
import '../models/group_member_model.dart';
import '../models/smart_transaction_draft.dart';
import '../services/smart_entry/smart_entry_engine.dart';
export '../models/entry_review.dart';

enum _Source { debts, items, groups, contacts, report }

class SmartEntryController extends GetxController {
  SmartEntryController(
    this.currency, {
    SmartEntryEngine? engine,
    this.api,
    this.repository,
  }) : session = AssistantSession(currency, engine: engine);
  AssistantApi? api;
  bool get directTesting => const bool.fromEnvironment('ASSISTANT_DIRECT_TEST');
  bool testAllEntries = true;
  bool shareReports = true;
  DirectAssistant? get directClient =>
      directTesting && _connect() is DirectAssistant
      ? api as DirectAssistant
      : null;
  String? reportReply, reportProvider, _questionText;
  bool explaining = false;
  Timer? _reportTimer;
  int _reportGeneration = 0;
  String? _sentReport;

  void setProviders(ChatProvider chat, VoiceProvider voice, bool reports) {
    _resetReport();
    directClient?.select(chat, voice);
    shareReports = reports;
    session.clearResponses();
    refreshView();
  }

  void _resetReport() {
    _reportTimer?.cancel();
    _reportGeneration++;
    _questionText = _sentReport = reportReply = reportProvider = null;
    explaining = false;
  }

  bool get canExplain => switch (activeQuestion?.kind) {
    FinanceQuestionKind.owedToMe ||
    FinanceQuestionKind.iOwe ||
    FinanceQuestionKind.dueSoon ||
    FinanceQuestionKind.overdue => debtsLoaded,
    FinanceQuestionKind.groups => groupsLoaded,
    FinanceQuestionKind.items => itemsLoaded,
    FinanceQuestionKind.spending ||
    FinanceQuestionKind.budgets ||
    FinanceQuestionKind.bills => _report != null,
    _ => false,
  };

  // Keep showing the local figures while waiting for the model. Invalidate its
  // explanation immediately when the underlying account snapshot changes.
  void _scheduleReport() {
    final input = _questionText;
    final query = activeQuestion;
    if (input == null ||
        query == null ||
        !shareReports ||
        expired ||
        disposed) {
      return;
    }
    final result = canExplain ? answer : null;
    final key = result == null || result.choices.isNotEmpty
        ? null
        : jsonEncode([result.title, result.lines, query.contact]);
    if (_sentReport == key) return;
    if (explaining) api?.cancel();
    _reportTimer?.cancel();
    final generation = ++_reportGeneration;
    _sentReport = key;
    reportReply = reportProvider = null;
    explaining = false;
    if (key == null || result == null || result.lines.isEmpty) return;
    final client = directClient;
    if (client == null || !client.canInterpret) return;
    notice = null;
    explaining = true;
    _reportTimer = Timer(const Duration(milliseconds: 350), () async {
      if (generation != _reportGeneration || expired || disposed) return;
      try {
        final text = await RecordChat.explain(client, input, query, result);
        if (generation != _reportGeneration || expired || disposed) return;
        reportReply = text;
        reportProvider = client.lastResponder;
      } catch (_) {
        if (generation != _reportGeneration || expired || disposed) return;
        client.rejected();
        notice = 'AI summary unavailable. Showing your records below.';
      }
      explaining = false;
      refreshView();
    });
  }

  String get testStatus => switch (api) {
    DirectAssistant client => client.status,
    _ => 'Local mode',
  };

  AssistantApi _connect() => api ??= directTesting
      ? DirectAssistant.fromBuild()
      : FirebaseAssistant(uid);
  final AssistantSession session;
  FinancialContext get memory => session.memory;
  String? original, notice;
  bool processing = false, transcribing = false, retryable = false;
  bool transcriptionFailed = false;
  int _generation = 0;

  bool expired = false;
  final AssistantRepository? repository;
  late final AssistantRepository _records =
      repository ?? Get.find<AssistantRepository>();
  late final String uid = _records.uid;
  final contacts = <String, Set<String>>{};
  Set<String> matches(String person) =>
      contacts[person.trim().toLowerCase()] ?? {};
  String? validate(Review r) {
    if (expired) return 'Reopen Smart Entry.';
    final ids = matches(r.d.person);
    if ((r.d.intent.loan || r.d.intent.item) &&
        ids.length > 1 &&
        !ids.contains(r.contact)) {
      return 'Choose the correct contact.';
    }
    return r.validate(debts, groups);
  }

  AssistantIntent get intent {
    if (activeQuestion?.kind == FinanceQuestionKind.unsupported) {
      return AssistantIntent.unsupported;
    }
    if (activeQuestion?.kind == FinanceQuestionKind.clarify ||
        (answer?.choices.isNotEmpty ?? false)) {
      return AssistantIntent.clarify;
    }
    if (activeQuestion != null) return AssistantIntent.query;
    return reviews.isEmpty || reviews.any((r) => validate(r) != null)
        ? AssistantIntent.clarify
        : AssistantIntent.createDraft;
  }

  void chooseContact(String id) {
    final q = activeQuestion;
    if (q != null && (answer?.choices.contains(id) ?? false)) {
      _showQuestion(q.forContact(id));
    }
  }

  void refreshReport(String input) {
    if (disposed ||
        expired ||
        !shareReports ||
        !canExplain ||
        explaining ||
        processing ||
        input.length > 500) {
      return;
    }
    _resetReport();
    _questionText = input;
    refreshView();
  }

  void accountChanged(String? current) {
    if (current == uid || expired) return;
    expired = true;
    _stopWatching();
    session.clear();
    _clearAnswer();
    _recent.removeWhere((key, _) => key.startsWith('[${jsonEncode(uid)},'));
    activeQuestion = null;
    reviews.clear();
    preview = [];
    debts = [];
    items = [];
    groups = [];
    payments = [];
    debtsLoaded = groupsLoaded = itemsLoaded = pendingLoaded = false;
    friends.clear();
    contacts.clear();
    original = null;
    cancelRequest();
    if (api is DirectAssistant) api = null;
  }

  void cancelRequest({bool notify = true}) {
    _generation++;
    _resetReport();
    api?.cancel();
    processing = false;
    transcribing = false;
    transcriptionFailed = false;
    retryable = false;
    notice = null;
    if (notify) refreshView();
  }

  Future<bool> cloudVoiceAvailable() async {
    try {
      if (disposed || expired) return false;
      return await _connect().voiceAvailable().timeout(
        const Duration(seconds: 6),
      );
    } catch (error, stackTrace) {
      developer.log(
        'Cloud voice availability check failed.',
        name: 'HisabMate.assistant',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  Future<String?> transcribe(Uint8List pcm, String language) async {
    cancelRequest(notify: false);
    final id = _generation;
    transcribing = true;
    refreshView();
    try {
      if (disposed || expired) return null;
      final text = await _connect().transcribe(pcm, language);
      if (id != _generation || disposed) {
        return null;
      }
      original = text;
      return text;
    } catch (error, stackTrace) {
      if (id == _generation && !disposed) {
        transcriptionFailed = true;
        notice = 'Transcription unavailable. Record again, choose device speech or type.';
        developer.log(
          'Voice transcription failed.',
          name: 'HisabMate.assistant',
          error: error,
          stackTrace: stackTrace,
        );
      }
      return null;
    } finally {
      pcm.fillRange(0, pcm.length, 0);
      if (id == _generation) {
        transcribing = false;
        refreshView();
      }
    }
  }

  Future<void> reviewInput(String input, {required bool online}) async {
    if (expired || processing || transcribing || reviews.any((r) => r.saving)) {
      return;
    }
    if (disposed) return;
    inputChanged(notify: false);
    final result = session.route(input);
    if (result is Question) {
      var query = result.query;
      if (online && directTesting && shareReports && input.length <= 500) {
        _questionText = input;
        if (query.kind == FinanceQuestionKind.unsupported) {
          final client = directClient;
          if (client != null && client.canInterpret) {
            final generation = _generation;
            processing = true;
            refreshView();
            try {
              query = await RecordChat.classify(client, input) ?? query;
            } catch (_) {
              // Keep an unsupported question read-only on a provider failure.
            } finally {
              if (generation == _generation) processing = false;
            }
            if (generation != _generation || expired || disposed) return;
          }
        }
      }
      _showQuestion(query);
      return;
    }
    final entry = result as Entry;
    preview = entry.drafts;
    final id = _generation;
    final followUp =
        preview.length == 1 && identical(preview.single, memory.previous);
    final canInterpret =
        !directTesting ||
        switch (_connect()) {
          DirectAssistant client => client.canInterpret,
          _ => true,
        };
    final forceTest =
        directTesting &&
        testAllEntries &&
        preview.isNotEmpty &&
        !preview.any((d) => d.blocked);
    if (online &&
        canInterpret &&
        !followUp &&
        (forceTest || memory.needsHelp(preview))) {
      if (forceTest) session.clearResponses();
      processing = true;
      refreshView();
      try {
        final refined = await session.refine(
          entry,
          _connect,
          current: () => !disposed && id == _generation,
        );
        if (refined == null) return;
        preview = refined;
      } catch (error, stackTrace) {
        if (disposed || id != _generation) {
          return;
        }
        notice = 'AI unavailable. Review the offline result or retry.';
        if (api case DirectAssistant client) {
          client.rejected();
        }
        retryable = true;
        developer.log(
          'Entry interpretation failed.',
          name: 'HisabMate.assistant',
          error: error,
          stackTrace: stackTrace,
        );
      } finally {
        if (id == _generation) {
          processing = false;
        }
      }
    }
    if (id != _generation || disposed) {
      return;
    }
    if (original?.trim() == input.trim() &&
        preview.length == 1 &&
        !preview.single.blocked &&
        preview.single.intent == Intent.unknown) {
      notice =
          'I could not tell what happened. Please repeat or edit the '
          'transcript with who gave or received the money or item.';
    }
    reviews.addAll(preview.map(Review.new));
    session.rememberEntry(preview);
    syncRecords();
    refreshView();
  }

  Future<void> saveAlias(String alias, String? name) async {
    try {
      if (disposed || expired) return;
      await _records.rememberAlias(alias.toLowerCase(), name);
      if (disposed || expired) return;
      if (name == null) {
        memory.aliases.remove(alias.toLowerCase());
      } else {
        memory.aliases[alias.toLowerCase()] = name;
      }
      refreshView();
    } catch (e) {
      failed(e);
    }
  }

  Future<void> loadAliases() async {
    try {
      final loaded = await _records.aliases();
      if (expired || disposed) return;
      memory.aliases.addAll(loaded);
      refreshView();
    } catch (e) {
      failed(e);
    }
  }

  final String currency;
  final reviews = <Review>[];
  List<SmartDraft> preview = [];
  String? warning;
  final subscriptions = <StreamSubscription<dynamic>>[];
  final friends = <String>{};
  List<DebtModel> debts = [];
  List<GroupModel> groups = [];
  List<BorrowedItemModel> items = [];
  bool debtsLoaded = false,
      groupsLoaded = false,
      itemsLoaded = false,
      pendingLoaded = false;
  FinanceQuestion? activeQuestion;
  FinanceAnswer? _report;

  // Record streams publish a new list on each snapshot. Keep only the last
  // projection, including the resolved alias and local calendar day.
  Record? _answerKey;
  FinanceAnswer? _answer;
  void _clearAnswer() {
    _answerKey = null;
    _answer = null;
  }

  FinanceAnswer? get answer {
    final question = activeQuestion;
    if (question == null) return null;
    if (_report != null) return _report;
    final now = DateTime.now();
    final key = (
      question,
      now.year,
      now.month,
      now.day,
      debtsLoaded ? debts : null,
      groupsLoaded ? groups : null,
      itemsLoaded ? items : null,
      pendingLoaded ? payments.length : null,
      memory.aliases[question.person],
    );
    if (key == _answerKey) return _answer;
    _answerKey = key;
    return _answer = FinanceQuery.answer(
      question,
      now: now,
      debts: debtsLoaded ? debts : null,
      groups: groupsLoaded ? groups : null,
      items: itemsLoaded ? items : null,
      pendingCount: pendingLoaded ? payments.length : null,
      aliases: memory.aliases,
    );
  }

  void _showQuestion(FinanceQuestion query) {
    activeQuestion = query;
    session.rememberQuestion(query);
    syncRecords();
    refreshView();
  }

  List<PendingWrite> payments = [];
  static final _recent = <String, DateTime>{};
  bool disposed = false;
  void refreshView() {
    if (!disposed) {
      _scheduleReport();
      update();
    }
  }

  void failed(Object e) {
    warning = 'Some saved records are unavailable. Check your connection and reopen Smart Entry.';
    refreshView();
  }

  @override
  void onInit() {
    super.onInit();
    watchRecords();
  }

  final _sources = <_Source, StreamSubscription<dynamic>>{};
  final _members = <Review, StreamSubscription<List<GroupMemberModel>>>{};
  bool _watching = false;

  void watchRecords() {
    if (_watching || expired || disposed) return;
    // Bind the owner before the first asynchronous auth notification.
    final owner = uid;
    _watching = true;
    subscriptions.add(
      _records.accounts().listen(accountChanged, onError: failed),
    );
    subscriptions.add(
      _records.pending().listen(
        (rows) {
          if (expired || disposed) return;
          payments = rows.where((w) => w.uid == owner).toList();
          pendingLoaded = true;
          refreshView();
        },
        onError: (Object error) {
          payments = [];
          pendingLoaded = false;
          failed(error);
        },
      ),
    );
    loadAliases();
    syncRecords();
  }

  void _drop(_Source source) {
    _sources.remove(source)?.cancel();
    switch (source) {
      case _Source.report:
        _report = null;
      case _Source.debts:
        debts = [];
        debtsLoaded = false;
      case _Source.groups:
        groups = [];
        groupsLoaded = false;
      case _Source.items:
        items = [];
        itemsLoaded = false;
      case _Source.contacts:
        friends.clear();
        contacts.clear();
    }
  }

  void _listen<T>(
    _Source source,
    Stream<T> Function() open,
    void Function(T) accept,
  ) {
    try {
      _sources[source] = open().listen(
        (value) {
          if (expired || disposed) return;
          accept(value);
          refreshView();
        },
        onError: (Object error) {
          _drop(source);
          failed(error);
        },
      );
    } catch (error) {
      failed(error);
    }
  }

  void syncRecords() {
    if (!_watching || expired || disposed) return;
    final needed = <_Source>{};
    switch (activeQuestion?.kind) {
      case FinanceQuestionKind.schema ||
          FinanceQuestionKind.spending ||
          FinanceQuestionKind.budgets ||
          FinanceQuestionKind.bills:
        needed.add(_Source.report);
      case FinanceQuestionKind.items:
        needed.add(_Source.items);
      case FinanceQuestionKind.groups:
        needed.add(_Source.groups);
      case FinanceQuestionKind.owedToMe ||
          FinanceQuestionKind.iOwe ||
          FinanceQuestionKind.overdue ||
          FinanceQuestionKind.dueSoon:
        needed.add(_Source.debts);
      default:
        break;
    }
    for (final r in reviews) {
      if (r.d.intent == Intent.shared) {
        needed.add(_Source.groups);
      } else {
        _detachGroup(r);
        if (!r.d.personal && !r.d.blocked) {
          needed.addAll([_Source.contacts, _Source.debts]);
        }
      }
    }
    for (final source in _sources.keys.toList()) {
      if (!needed.contains(source)) _drop(source);
    }
    for (final source in needed) {
      if (_sources.containsKey(source)) continue;
      switch (source) {
        case _Source.report:
          final q = activeQuestion!;
          _listen(source, () => _records.report(q), (answer) {
            if (activeQuestion == q) _report = answer;
          });
        case _Source.debts:
          _listen(source, _records.debts, (values) {
            debts = values;
            debtsLoaded = true;
          });
        case _Source.groups:
          _listen(source, _records.groups, (values) {
            groups = values;
            groupsLoaded = true;
          });
        case _Source.items:
          _listen(source, _records.items, (values) {
            items = values;
            itemsLoaded = true;
          });
        case _Source.contacts:
          _listen(source, _records.friendships, (values) {
            contacts.clear();
            friends.clear();
            for (final f in values) {
              if (f.status != 'accepted' || !f.includes(uid)) continue;
              final id = f.otherUid(uid);
              final name = f.displayNameFor(id);
              friends.add(name);
              (contacts[name.trim().toLowerCase()] ??= <String>{}).add(id);
            }
          });
      }
    }
  }

  void _detachGroup(Review r) => _members.remove(r)?.cancel();

  void _stopWatching() {
    _watching = false;
    for (final s in subscriptions) {
      s.cancel();
    }
    subscriptions.clear();
    for (final source in _sources.keys.toList()) {
      _drop(source);
    }
    for (final r in _members.keys.toList()) {
      _detachGroup(r);
    }
  }

  Future<void> managePending(PendingWrite write, String action) async {
    if (disposed || expired || write.uid != uid) return;
    try {
      await _records.managePending(write, discard: action == 'discard');
      warning = null;
    } catch (e) {
      warning = e is StateError ? e.message : 'Could not update queue. Retry.';
    }
    refreshView();
  }

  void inputChanged({bool notify = true}) {
    if (expired || disposed) return;
    if (processing ||
        _questionText != null ||
        transcribing ||
        transcriptionFailed ||
        retryable ||
        notice != null) {
      cancelRequest(notify: false);
    }
    for (final r in reviews) {
      _detachGroup(r);
    }
    reviews.clear();
    activeQuestion = null;
    _clearAnswer();
    preview = const [];
    if (_sources.isNotEmpty) syncRecords();
    if (notify) refreshView();
  }

  FinanceQuestion? parse(String input, {bool review = false}) {
    if (expired || disposed) return null;
    inputChanged(notify: false);
    final result = session.route(input);
    if (result is Question) {
      if (review) {
        _showQuestion(result.query);
      } else {
        refreshView();
      }
      return result.query;
    }
    preview = (result as Entry).drafts;
    if (review) {
      reviews.addAll(preview.map(Review.new));
      session.rememberEntry(preview);
      syncRecords();
    }
    refreshView();
    return null;
  }

  void selectGroup(Review r, String id) {
    _detachGroup(r);
    r.manualParticipants = false;
    r.group = id;
    r.payer = null;
    r.members = [];
    r.selected.clear();
    void memberError(Object error) {
      _detachGroup(r);
      r.members = [];
      r.payer = null;
      r.selected.clear();
      failed(error);
    }

    try {
      _members[r] = _records.members(id).listen((members) {
        if (r.group != id || expired || disposed || !reviews.contains(r)) {
          return;
        }
        final initial = r.members.isEmpty;
        r.members = members;
        if (initial) {
          r.payer = members
              .where((m) => m.linkedUid == uid)
              .firstOrNull
              ?.memberId;
          if (r.payer != null) r.selected.add(r.payer!);
          for (final name in r.d.people) {
            final matches = members.where(
              (m) => m.name.toLowerCase() == name.toLowerCase(),
            );
            if (matches.length == 1) r.selected.add(matches.single.memberId!);
          }
        }
        refreshView();
      }, onError: memberError);
    } catch (error) {
      memberError(error);
      return;
    }
    refreshView();
  }

  Future<void> confirm(Review r) async {
    if (r.saving || r.saved || !reviews.contains(r)) return;
    r.error = validate(r);
    final ids = matches(r.d.person);
    if (r.d.intent.loan || r.d.intent.item) {
      r.contact = ids.length == 1
          ? ids.single
          : ids.contains(r.contact)
          ? r.contact
          : null;
    }
    if (r.error != null) {
      refreshView();
      return;
    }
    final key = r.fingerprint(uid);
    _recent.removeWhere(
      (_, at) => DateTime.now().difference(at).inMinutes >= 2,
    );
    if (r.identity?.fingerprint != key) {
      r.identity = WriteIdentity(key);
      r.duplicateWarning = false;
    }
    if (_recent.containsKey(key) && !(r.identity?.allowDuplicate ?? false)) {
      r.duplicateWarning = true;
      r.error = 'Possible duplicate. Check your recent entries first.';
      refreshView();
      return;
    }
    r.saving = true;
    _recent[key] = DateTime.now();
    refreshView();
    try {
      await persist(r);
      if (disposed || expired) return;
      r.saved = true;
      memory.remember([r.d], saved: true);
    } catch (e) {
      _recent.remove(key);
      r.duplicateWarning = e is PossibleDuplicate;
      r.error = e is StateError
          ? e.message
          : 'Could not queue this entry. Check storage and retry.';
    } finally {
      r.saving = false;
      refreshView();
    }
  }

  Future<void> persist(Review r) => _records.persist(r, debts);

  @override
  void onClose() {
    disposed = true;
    cancelRequest();
    if (api is DirectAssistant) api = null;
    session.clear();
    _clearAnswer();
    original = null;
    activeQuestion = null;
    _stopWatching();
    reviews.clear();
    preview = const [];
    payments = const [];
    super.onClose();
  }
}
