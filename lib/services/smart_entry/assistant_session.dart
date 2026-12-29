import '../../models/smart_transaction_draft.dart';
import 'assistant_api.dart';
import 'finance_query.dart';
import 'financial_context.dart';
import 'smart_entry_engine.dart';

sealed class LocalResult {}

final class Question extends LocalResult {
  Question(this.query);
  final FinanceQuestion query;
}

final class Entry extends LocalResult {
  Entry(this.text, this.drafts);
  final String text;
  final List<SmartDraft> drafts;
}

/// One conversation, one account. Only a new entry can reach the interpreter.
class AssistantSession {
  AssistantSession(this.currency, {SmartEntryEngine? engine})
    : engine = engine ?? SmartEntryEngine();

  final String currency;
  final SmartEntryEngine engine;
  final memory = FinancialContext();
  FinanceQuestion? _previous;
  final _responses = <String, Map<String, dynamic>>{};
  void clearResponses() => _responses.clear();

  LocalResult route(String text) {
    final question = FinanceQuery.parse(text, previous: _previous);
    if (question != null) return Question(question);
    return Entry(text, memory.parse(engine, text, currency));
  }

  void rememberQuestion(FinanceQuestion question) {
    _previous = question.kind == FinanceQuestionKind.unsupported
        ? null
        : question;
    memory.remember([]);
  }

  void rememberEntry(List<SmartDraft> drafts) {
    _previous = null;
    memory.remember(drafts);
  }

  Future<List<SmartDraft>?> refine(
    Entry entry,
    AssistantApi Function() connect, {
    required bool Function() current,
  }) async {
    final text = entry.text;
    final response = _responses[text] ?? await connect().understand(text);
    if (!current()) return null;
    // Validation precedes mutation. A cached response still needs checking
    // against the current local evidence, aliases and conversation.
    final result = memory.merge(text, response, entry.drafts, engine, currency);
    _responses.remove(text);
    if (_responses.length >= 8) _responses.remove(_responses.keys.first);
    _responses[text] = response;
    return result;
  }

  void clear() {
    _responses.clear();
    memory.aliases.clear();
    rememberEntry([]);
  }
}
