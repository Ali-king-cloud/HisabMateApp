import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:typed_data';

import '../services/money.dart';
import '../services/smart_entry/assistant_api.dart';
import '../services/smart_entry/financial_context.dart';
import '../services/smart_entry/assistant_session.dart';
import '../services/smart_entry/finance_query.dart';

import 'package:get/get.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../database/firestore_database.dart';
import '../database/local_database.dart';
import '../models/debt_model.dart';
import '../models/borrowed_item_model.dart';
import '../models/group_model.dart';
import '../models/group_member_model.dart';
import '../models/smart_transaction_draft.dart';
import '../services/smart_entry/smart_entry_engine.dart';
import 'debt_controller.dart';
import 'friends_controller.dart';
import 'shared_expenses_controller.dart';
import 'borrowed_items_controller.dart';

int balance(DebtModel debt) {
  try {
    return moneyMinor(
      debt.remainingAmount ?? debt.totalAmount - debt.paidAmount,
    );
  } on ArgumentError {
    return 0;
  }
}

List<DebtModel> matchingDebts(SmartDraft d, Iterable<DebtModel> debts) => debts
    .where(
      (x) =>
          d.intent.payment &&
          x.debtId != null &&
          x.status != 'paid' &&
          !x.paymentPending &&
          balance(x) > 0 &&
          x.direction == d.intent.direction &&
          x.currency == d.currency &&
          x.personName.trim().toLowerCase() == d.person.trim().toLowerCase(),
    )
    .toList();

class Review {
  Review(this.d);
  final SmartDraft d;
  WriteIdentity? identity;
  bool duplicateWarning = false;
  String? contact;
  String? group, payer, debtId, error;
  bool saving = false, saved = false, manualParticipants = false;
  final selected = <String>{};
  List<GroupMemberModel> members = [];
  StreamSubscription<List<GroupMemberModel>>? listener;
  List<GroupMemberModel> get participants =>
      members.where((m) => selected.contains(m.memberId)).toList();
  List<(String, int)> get sharePreview {
    final people = participants;
    if (people.isEmpty ||
        d.minor == null ||
        d.minor! <= 0 ||
        d.minor! > maxMoneyMinor) {
      return [];
    }
    final shares = allocateMinor(d.minor!, List.filled(people.length, 1));
    return [
      for (final (index, member) in people.indexed)
        (member.name, shares[index]),
    ];
  }

  GroupMemberModel? get paidBy =>
      members.where((m) => payer != null && m.memberId == payer).firstOrNull;
  DebtModel? target(List<DebtModel> debts) {
    final options = matchingDebts(d, debts);
    return options.where((x) => x.debtId == debtId).firstOrNull;
  }

  String? validate(List<DebtModel> debts, List<GroupModel> groups) {
    if (d.question != null) return d.question;
    if (d.date.isAfter(DateTime.now())) {
      return 'Only completed transactions can be saved.';
    }
    if (d.intent.payment) {
      final debt = target(debts);
      if (debt == null) {
        return 'Select an outstanding debt for this person and currency.';
      }
      if (balance(debt) < d.minor!) {
        return 'Amount exceeds the remaining balance.';
      }
      if (debt.issuedDate?.isAfter(d.date) == true) {
        return 'Payment precedes the loan.';
      }
    }
    if (d.intent == Intent.shared) {
      if (!groups.any((g) => g.groupId == group && g.currency == d.currency)) {
        return 'Choose an existing group with the same currency.';
      }
      if (selected.length != participants.length) {
        return 'Group members changed. Select the group again.';
      }
      if (paidBy == null || participants.length < 2) {
        return 'Choose a payer and at least two participants.';
      }
      if (!manualParticipants &&
          d.people.any(
            (name) => !participants.any(
              (m) => m.name.toLowerCase() == name.toLowerCase(),
            ),
          )) {
        return 'Some names could not be matched. Check the participants below.';
      }
      if (d.category.trim().isEmpty) return 'Enter a category.';
      if (d.minor! < participants.length) {
        return 'Each share must be at least one minor unit.';
      }
    }
    return null;
  }

  String fingerprint(String uid) => jsonEncode([
    uid,
    d.intent.name,
    d.person.trim().toLowerCase(),
    if (d.personal || d.intent == Intent.shared)
      d.category.trim().toLowerCase(),
    if (contact != null) contact,
    d.item.trim().toLowerCase(),
    d.minor,
    d.currency,
    d.date.year,
    d.date.month,
    d.date.day,
    group,
    payer,
    debtId,
    ...(selected.toList()..sort()),
  ]);
}

class SmartEntryController extends GetxController {
  SmartEntryController(this.currency, {SmartEntryEngine? engine, this.api})
    : session = AssistantSession(currency, engine: engine);
  AssistantApi? api;
  AssistantApi _connect() => api ??= FirebaseAssistant(uid);
  final AssistantSession session;
  FinancialContext get memory => session.memory;
  String? original, notice;
  bool processing = false, transcribing = false, retryable = false;
  bool transcriptionFailed = false;
  int _generation = 0;

  bool expired = false;
  int _pendingVersion = 0;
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

  void accountChanged(String? current) {
    if (current == uid || expired) return;
    expired = true;
    for (final s in subscriptions) {
      s.cancel();
    }
    for (final r in reviews) {
      r.listener?.cancel();
    }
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
  }

  void cancelRequest({bool notify = true}) {
    _generation++;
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
      return await (api ??= FirebaseAssistant(
        uid,
      )).voiceAvailable().timeout(const Duration(seconds: 6));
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
      final text = await (api ??= FirebaseAssistant(
        uid,
      )).transcribe(pcm, language);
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
      _showQuestion(result.query);
      return;
    }
    final entry = result as Entry;
    preview = entry.drafts;
    final id = _generation;
    if (online && memory.needsHelp(preview)) {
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
    reviews.addAll(preview.map(Review.new));
    session.rememberEntry(preview);
    refreshView();
  }

  Future<void> saveAlias(String alias, String? name) async {
    try {
      if (uid != db.requiredUid) {
        return;
      }
      await DatabaseHelper.instance.rememberAlias(
        uid,
        alias.toLowerCase(),
        name,
      );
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
      final loaded = await DatabaseHelper.instance.aliases(uid);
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
    refreshView();
  }

  List<PendingWrite> payments = [];
  late final db = Get.find<FirestoreDatabase>();
  late final uid = db.requiredUid;
  late final shared = SharedExpensesController(firestoreDatabase: db);
  static final _recent = <String, DateTime>{};
  bool disposed = false;
  void refreshView() {
    if (!disposed) update();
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

  void watchRecords() {
    final owner = uid;
    subscriptions.add(
      FirebaseAuth.instance.authStateChanges().listen(
        (u) => accountChanged(u?.uid),
      ),
    );
    subscriptions.add(
      Get.find<DebtController>().watchDebts().listen(
        (v) {
          debts = v;
          debtsLoaded = true;
          refreshView();
        },
        onError: (Object e) {
          debtsLoaded = false;
          failed(e);
        },
      ),
    );
    subscriptions.add(
      db.watchBorrowedItems().listen(
        (v) {
          items = v;
          itemsLoaded = true;
          refreshView();
        },
        onError: (Object e) {
          itemsLoaded = false;
          failed(e);
        },
      ),
    );
    subscriptions.add(
      Get.find<FriendsController>().watchFriendships().listen((v) {
        contacts.clear();
        for (final f in v.where(
          (f) => f.status == 'accepted' && f.includes(owner),
        )) {
          final id = f.otherUid(owner);
          (contacts[f.displayNameFor(id).trim().toLowerCase()] ??= <String>{})
              .add(id);
        }
        friends
          ..clear()
          ..addAll(
            v
                .where((f) => f.status == 'accepted' && f.includes(owner))
                .map((f) => f.displayNameFor(f.otherUid(owner))),
          );
        refreshView();
      }, onError: failed),
    );
    subscriptions.add(
      shared.watchGroups().listen(
        (v) {
          groups = v;
          groupsLoaded = true;
          refreshView();
        },
        onError: (Object e) {
          groupsLoaded = false;
          failed(e);
        },
      ),
    );
    subscriptions.add(
      DatabaseHelper.instance.pendingWriteChanges.listen((_) => loadPending()),
    );
    loadPending();
    loadAliases();
  }

  Future<void> managePending(PendingWrite write, String action) async {
    if (disposed || expired || write.uid != uid) return;
    try {
      await db.managePending(write, discard: action == 'discard');
      warning = null;
    } catch (e) {
      warning = e is StateError ? e.message : 'Could not update queue. Retry.';
    }
    refreshView();
  }

  Future<void> loadPending() async {
    try {
      final version = ++_pendingVersion;
      final loaded = await DatabaseHelper.instance.getPendingWrites(uid: uid);
      if (version != _pendingVersion || disposed || expired) return;
      payments = loaded;
      pendingLoaded = true;
      refreshView();
    } catch (e) {
      pendingLoaded = false;
      failed(e);
    }
  }

  void inputChanged({bool notify = true}) {
    if (expired || disposed) return;
    cancelRequest(notify: false);
    for (final r in reviews) {
      r.listener?.cancel();
    }
    reviews.clear();
    activeQuestion = null;
    _clearAnswer();
    preview = [];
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
    }
    refreshView();
    return null;
  }

  void selectGroup(Review r, String id) {
    r.listener?.cancel();
    r.manualParticipants = false;
    r.group = id;
    r.payer = null;
    r.members = [];
    r.selected.clear();
    r.listener = shared.watchMembers(id).listen((members) {
      if (r.group != id) return;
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
    }, onError: failed);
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

  Future<void> persist(Review r) async {
    if (db.requiredUid != uid) {
      throw StateError('Account changed. Reopen Smart Entry.');
    }
    final d = r.d;
    if (d.personal) {
      await db.queuePersonalExpense(
        minor: d.minor!,
        currency: d.currency,
        category: d.category,
        spentAt: d.date,
        identity: r.identity,
      );
    } else if (d.intent.item) {
      await Get.find<BorrowedItemsController>().addBorrowedItem(
        BorrowedItemModel(
          itemName: d.item.trim(),
          personName: d.person.trim(),
          personContact: r.contact,
          direction: d.intent.direction,
          borrowedDate: d.date,
          expectedReturnDate: d.due,
          reminderEnabled: d.reminder,
          reminderAt: d.reminder ? d.due : null,
        ),
        background: true,
        identity: r.identity,
      );
    } else if (d.intent.loan) {
      await Get.find<DebtController>().addDebt(
        DebtModel(
          direction: d.intent.direction,
          personName: d.person.trim(),
          personContact: r.contact,
          title: d.intent.label,
          totalAmount: d.minor! / 100,
          currency: d.currency,
          issuedDate: d.date,
          dueDate: d.due,
          reminderEnabled: d.reminder,
        ),
        background: true,
        identity: r.identity,
      );
    } else if (d.intent.payment) {
      await Get.find<DebtController>().queueRepayment(
        r.target(debts)!,
        d.minor!,
        d.date,
        identity: r.identity,
      );
    } else if (d.intent == Intent.shared) {
      final expense = shared.createExpense(
        title: d.category.trim(),
        category: d.category.trim(),
        amount: d.minor! / 100,
        currency: d.currency,
        date: d.date,
        payer: r.paidBy!,
        participants: r.participants,
      );
      await shared.addExpense(
        r.group!,
        expense,
        background: true,
        identity: r.identity,
      );
    } else {
      throw StateError('Select a transaction type.');
    }
  }

  @override
  void onClose() {
    disposed = true;
    cancelRequest();
    session.clear();
    _clearAnswer();
    original = null;
    activeQuestion = null;
    for (final s in subscriptions) {
      s.cancel();
    }
    for (final r in reviews) {
      r.listener?.cancel();
    }
    super.onClose();
  }
}
