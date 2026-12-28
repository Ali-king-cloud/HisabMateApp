import '../services/receipt.dart';
import '../database/local_database.dart' show PossibleDuplicate;
import 'plan_screen.dart';

import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/ledger_controller.dart';
import '../database/firestore_database.dart';
import '../database/ledger_repository.dart';
import '../services/ledger.dart';

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String label,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(label),
          ),
        ],
      ),
    ) ??
    false;

Future<Map<String, String>?> reviewFields(
  BuildContext context,
  String title,
  Map<String, String> fields,
  String? Function(Map<String, String>) validate, {
  String action = 'Save changes',
  Map<String, String> hints = const {},
}) async {
  final values = {...fields};
  String? problem;
  return showDialog<Map<String, String>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, refresh) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final field in fields.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextFormField(
                    initialValue: field.value,
                    maxLines: field.key == 'Items' ? 5 : 1,
                    decoration: InputDecoration(
                      labelText: field.key,
                      helperText: hints[field.key],
                    ),
                    onChanged: (v) => values[field.key] = v.trim(),
                  ),
                ),
              if (problem != null)
                Text(
                  problem!,
                  style: const TextStyle(color: Color(0xff9d3a23)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              problem = validate(values);
              if (problem == null) {
                Navigator.pop(ctx, values);
              } else {
                refresh(() {});
              }
            },
            child: Text(action),
          ),
        ],
      ),
    ),
  );
}

class LedgerScreen extends StatelessWidget {
  const LedgerScreen({super.key});
  Future<void> _scan(
    BuildContext context,
    LedgerController c,
    bool camera,
  ) async {
    final draft = await c.scan(camera);
    if (!context.mounted || draft == null) return;
    final fields = await reviewFields(
      context,
      'Check receipt',
      draft.fields,
      Receipt.validate,
      action: 'Confirm & save',
      hints: draft.confidence,
    );
    if (!context.mounted || fields == null) return;
    bool saved;
    try {
      saved = await c.confirmReceipt(fields);
    } on PossibleDuplicate {
      if (!context.mounted ||
          !await confirmAction(
            context,
            'Similar receipt found. Save a separate expense?',
            'Save another',
          )) {
        return;
      }
      saved = await c.confirmReceipt(fields, separate: true);
    }
    if (saved && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Receipt queued for sync.')));
    }
  }

  Future<void> _edit(
    BuildContext context,
    LedgerController c,
    Spending row,
  ) async {
    final fields = await reviewFields(context, 'Edit expense', {
      'Category': row.category,
      'Amount': decimal(row.minor),
      'Currency': row.currency,
      'Date': dayLabel(row.date),
    }, validateExpense);
    if (fields == null) return;
    final next = Spending(
      row.id,
      fields['Category']!,
      fields['Currency']!.toUpperCase(),
      parseMinor(fields['Amount']!)!,
      fields['Date'] == dayLabel(row.date)
          ? row.date
          : DateTime.parse(fields['Date']!),
    );
    await c.change(row, next);
  }

  @override
  Widget build(BuildContext context) => GetBuilder<LedgerController>(
    global: false,
    init: LedgerController(LedgerRepository(Get.find<FirestoreDatabase>())),
    builder: (c) => Scaffold(
      backgroundColor: const Color(0xfff6f7f2),
      appBar: AppBar(
        title: const Text('My expenses'),
        actions: [
          IconButton(
            tooltip: 'Budgets & bills',
            icon: const Icon(Icons.event_note_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const PlanScreen()),
            ).then((_) => c.reload()),
          ),
          IconButton(
            onPressed: c.expired ? null : c.reload,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: c.expired
          ? const Center(child: Text('Reopen for this account.'))
          : SafeArea(
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: c.rows.length + 2,
                itemBuilder: (ctx, index) {
                  if (index == 0) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (c.canScan)
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final camera in [true, false])
                                TextButton.icon(
                                  onPressed: c.scanning || c.saving
                                      ? null
                                      : () => _scan(context, c, camera),
                                  icon: Icon(
                                    camera
                                        ? Icons.camera_alt_outlined
                                        : Icons.photo_outlined,
                                  ),
                                  label: Text(
                                    camera ? 'Scan receipt' : 'Choose photo',
                                  ),
                                ),
                              if (c.scanning) const LinearProgressIndicator(),
                            ],
                          ),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final p in Period.values)
                              ChoiceChip(
                                label: Text(p.name),
                                selected: c.period == p,
                                onSelected: (_) {
                                  c.period = p;
                                  c.reload();
                                },
                              ),
                          ],
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.calendar_today_outlined),
                          label: Text(c.window.label),
                          onPressed: () async {
                            final selected = await showDatePicker(
                              context: ctx,
                              initialDate: c.date,
                              firstDate: DateTime(1900),
                              lastDate: DateTime.now(),
                            );
                            if (selected != null) {
                              c.date = selected;
                              c.reload();
                            }
                          },
                        ),
                        TextFormField(
                          key: ValueKey(c.searchVersion),
                          initialValue: c.query,
                          onChanged: (v) => c.filter(search: v),
                          onFieldSubmitted: (v) =>
                              c.filter(search: v, remember: true),
                          decoration: const InputDecoration(
                            labelText: 'Category or merchant',
                            prefixIcon: Icon(Icons.search),
                          ),
                        ),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final item in {...c.recent, ...c.categories})
                              ActionChip(
                                label: Text(item),
                                onPressed: () =>
                                    c.filter(search: item, remember: true),
                              ),
                            if (c.query.isNotEmpty)
                              ActionChip(
                                label: const Text('Clear'),
                                onPressed: () {
                                  c.filter(search: '', remember: true);
                                  FocusScope.of(ctx).unfocus();
                                },
                              ),
                          ],
                        ),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final code in ['', ...c.currencies])
                              ChoiceChip(
                                label: Text(
                                  code.isEmpty ? 'All currencies' : code,
                                ),
                                selected: c.currency == code,
                                onSelected: (_) => c.filter(code: code),
                              ),
                          ],
                        ),
                        Container(
                          margin: const EdgeInsets.symmetric(vertical: 12),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xff123f31),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.ledger.partial || c.ledger.more
                                    ? 'Partial totals · loaded records'
                                    : 'Period totals',
                                style: const TextStyle(color: Colors.white),
                              ),
                              for (final total in c.totals.entries)
                                Text(
                                  '${total.key} ${decimal(total.value)}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 23,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              if (c.rows.any((r) => r.pending))
                                const Text(
                                  'Includes queued expenses',
                                  style: TextStyle(color: Colors.white),
                                ),
                            ],
                          ),
                        ),
                        if (c.error != null) Text(c.error!),
                        if (!c.busy && c.error == null && c.rows.isEmpty)
                          const Text('No matching expenses loaded.'),
                      ],
                    );
                  }
                  if (index > c.rows.length) {
                    return c.busy || c.saving
                        ? const LinearProgressIndicator()
                        : c.ledger.more
                        ? OutlinedButton(
                            onPressed: c.more,
                            child: const Text('Load more'),
                          )
                        : const SizedBox(height: 24);
                  }
                  final row = c.rows[index - 1];
                  return Card(
                    child: ListTile(
                      title: Text('${row.category} · ${row.label}'),
                      subtitle: Text(
                        [
                          dayLabel(row.date),
                          if (row.merchant.isNotEmpty) row.merchant,
                          if (row.pending) 'Pending sync',
                        ].join(' · '),
                      ),
                      trailing: row.pending || c.saving
                          ? null
                          : PopupMenuButton<String>(
                              itemBuilder: (_) => [
                                for (final label in ['Edit', 'Delete'])
                                  PopupMenuItem(
                                    value: label,
                                    child: Text(label),
                                  ),
                              ],
                              onSelected: (value) async {
                                if (value == 'Edit') {
                                  await _edit(ctx, c, row);
                                } else if (await confirmAction(
                                  ctx,
                                  'Delete ${row.category} · ${row.label}?',
                                  'Delete',
                                )) {
                                  await c.change(row, null);
                                }
                              },
                            ),
                    ),
                  );
                },
              ),
            ),
    ),
  );
}
