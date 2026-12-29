import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../core/app_state.dart';
import '../core/control_center.dart';
import 'generic_module.dart' show disposeControllersLater;

/// Builds the Control Center bound to the app's settings storage.
ControlCenter controlCenterFor(AppState app) => ControlCenter(
  readSetting: (key) => app.settings[key],
  writeSetting: (key, value) => app.setSetting(key, value, notify: false),
);

/// "Report a problem" — builds a report (version, error-log summary,
/// user description, NO personal data), queues it locally and lets
/// the user share or copy it. There is no backend yet, so nothing is
/// sent anywhere automatically.
Future<void> showReportProblem(BuildContext context, AppState app) async {
  final controller = TextEditingController();
  final cc = controlCenterFor(app);
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Report a problem'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Describe what happened. The report includes the app '
              'version and a summary of recent errors only — no '
              'personal data, amounts, notes or keys.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'What happened?',
                hintText: 'Example: Save button did not work in Finance',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Errors logged on this phone: ${cc.errorLog().length} · '
              'Queued reports: ${cc.queuedReports().length}',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('Copy report'),
          onPressed: () async {
            try {
              final report = await cc.queueUserReport(controller.text);
              await Clipboard.setData(ClipboardData(text: report));
              if (ctx.mounted) {
                Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Report copied ✓')),
                  );
                }
              }
            } catch (_) {
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text('Could not copy the report. Try again.'),
                  ),
                );
              }
            }
          },
        ),
        FilledButton.icon(
          icon: const Icon(Icons.share, size: 18),
          label: const Text('Share report'),
          onPressed: () async {
            try {
              final report = await cc.queueUserReport(controller.text);
              if (ctx.mounted) Navigator.pop(ctx);
              await SharePlus.instance.share(
                ShareParams(text: report, subject: 'MyLife OS problem report'),
              );
            } catch (_) {
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text('Could not share the report. Try copy.'),
                  ),
                );
              }
            }
          },
        ),
      ],
    ),
  );
  disposeControllersLater([controller]);
}

/// Ready-made button for Settings / dashboard.
class ReportProblemButton extends ConsumerWidget {
  const ReportProblemButton({super.key, this.filled = false});
  final bool filled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    final label = const Text('Report a problem');
    const icon = Icon(Icons.bug_report_outlined);
    void open() => showReportProblem(context, app);
    return filled
        ? FilledButton.icon(icon: icon, label: label, onPressed: open)
        : OutlinedButton.icon(icon: icon, label: label, onPressed: open);
  }
}
