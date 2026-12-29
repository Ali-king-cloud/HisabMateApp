import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/plan_controller.dart';
import '../database/plan_repository.dart';
import '../database/ledger_repository.dart';
import '../database/firestore_database.dart';
import '../services/plans.dart';
import '../services/ledger.dart';
import '../widgets/finance_dialogs.dart';

class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Budgets & bills')),
    body: const SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: PlanList(),
    ),
  );
}

class PlanList extends StatelessWidget {
  const PlanList({super.key, this.alerts = false});
  final bool alerts;
  Future<void> edit(
    BuildContext context,
    PlanController c,
    bool bill, {
    Plan? plan,
    bool single = false,
  }) async {
    final fields = await reviewFields(
      context,
      single
          ? 'Review this bill'
          : bill
          ? 'Recurring bill'
          : 'Budget',
      plan?.fields(single: single) ??
          {
            'Category': '',
            'Amount': '',
            'Currency': 'PKR',
            'Period': 'month',
            if (bill) 'Date': dayLabel(DateTime.now()) else 'Alert %': '80',
          },
      (v) => Plan.validate(v, single: single),
      action: single ? 'Confirm paid' : 'Save plan',
    );
    if (fields != null) {
      await c.refreshPlans(
        () =>
            single ? c.repo.resolve(plan!, fields) : c.repo.save(plan, fields),
      );
    }
  }

  @override
  Widget build(BuildContext context) => GetBuilder<PlanController>(
    global: false,
    dispose: (state) => state.controller?.onDelete(),
    init: PlanController(
      PlanRepository(LedgerRepository(Get.find<FirestoreDatabase>())),
    ),
    builder: (c) {
      if (c.expired) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!alerts)
            Wrap(
              spacing: 8,
              children: [
                for (final bill in [false, true])
                  OutlinedButton(
                    onPressed: c.busy ? null : () => edit(context, c, bill),
                    child: Text(bill ? 'Add bill' : 'Add budget'),
                  ),
                IconButton(
                  onPressed: c.busy ? null : () => c.refreshPlans(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          if (c.busy) const LinearProgressIndicator(),
          if (c.error != null) Text(c.error!),
          if (!alerts && c.plans.isEmpty && !c.busy && c.error == null)
            const Text(
              'No plans loaded. Choose a daily, weekly or monthly plan.',
            ),
          for (final p in c.plans.where((p) => !alerts || c.alert(p)))
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${p.category} · ${p.currency} ${decimal(p.minor)} / ${p.period.name}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      c.summary(p),
                      style: TextStyle(
                        color: c.alert(p)
                            ? const Color(0xff995018)
                            : const Color(0xff164b38),
                      ),
                    ),
                    if (alerts)
                      TextButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const PlanScreen()),
                        ).then((_) => c.refreshPlans()),
                        child: const Text('Open plans'),
                      )
                    else if (!c.busy)
                      Wrap(
                        children: [
                          if (p.bill && c.alert(p))
                            FilledButton(
                              onPressed: () =>
                                  edit(context, c, true, plan: p, single: true),
                              child: const Text('Review payment'),
                            ),
                          if (p.bill)
                            TextButton(
                              onPressed: () async {
                                if (await confirmAction(
                                  context,
                                  'Skip ${dayLabel(p.due)}?',
                                  'Skip',
                                )) {
                                  await c.refreshPlans(
                                    () => c.repo.resolve(p, null),
                                  );
                                }
                              },
                              child: const Text('Skip once'),
                            ),
                          TextButton(
                            onPressed: () => edit(context, c, p.bill, plan: p),
                            child: Text(p.bill ? 'Edit series' : 'Edit'),
                          ),
                          TextButton(
                            onPressed: () async {
                              if (await confirmAction(
                                context,
                                'Remove ${p.category} plan?',
                                'Remove',
                              )) {
                                await c.refreshPlans(
                                  () => c.repo.save(p, null),
                                );
                              }
                            },
                            child: Text(p.bill ? 'Cancel series' : 'Remove'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
