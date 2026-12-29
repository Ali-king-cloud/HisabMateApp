import 'package:material_ui/material_ui.dart';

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
