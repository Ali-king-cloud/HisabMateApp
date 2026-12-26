import 'dart:convert';

import '../../models/smart_transaction_draft.dart';

/// A hint only. The provider receives isolated action words, never the draft.
abstract interface class IntentProvider {
  Future<String> suggest(List<String> actions);
}

Future<Intent?> optionalHint(
  SmartDraft draft,
  IntentProvider provider, {
  required bool optedIn,
}) async {
  if (!optedIn ||
      draft.blocked ||
      draft.intent != Intent.unknown ||
      draft.confidence >= 70) {
    return null;
  }
  final actions = draft.source
      .split(' ')
      .where(
        const {
          'paid',
          'gave',
          'diye',
          'liye',
          'wapas',
          'lent',
          'loan',
          'udhar',
          'split',
          'borrowed',
          'ko',
          'se',
          'ne',
          'received',
          'repaid',
        }.contains,
      )
      .toList();
  if (actions.isEmpty) return null;
  try {
    final raw = await provider
        .suggest(actions)
        .timeout(const Duration(seconds: 3));
    if (raw.length > 80) return null;
    final map = jsonDecode(raw);
    if (map is! Map<String, dynamic> ||
        map.length != 1 ||
        map['intent'] is! String) {
      return null;
    }
    return Intent.values
        .where((i) => i != Intent.unknown && i.name == map['intent'])
        .firstOrNull;
  } catch (_) {
    return null;
  }
}
