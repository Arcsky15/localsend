import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/model/update_info.dart';
import 'package:localsend_app/provider/update_provider.dart';
import 'package:localsend_app/provider/version_provider.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/update_strings.dart';
import 'package:localsend_app/widget/custom_progress_bar.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';
import 'package:url_launcher/url_launcher.dart';

class UpdateDialog extends StatelessWidget {
  const UpdateDialog({super.key});

  static Future<void> open(BuildContext context) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const UpdateDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref) {
        final updateState = ref.watch(updateProvider);
        final versionAsync = ref.watch(versionProvider);
        final release = updateState.availableRelease;
        final strings = updateStrings;
        final theme = Theme.of(context);

        if (release == null) {
          return const SizedBox.shrink();
        }

        final currentVersion = versionAsync.maybeWhen(
          data: (v) => v.version,
          orElse: () => '...',
        );
        final isBusy = updateState.status == UpdateCheckStatus.downloading || updateState.status == UpdateCheckStatus.installing;
        final isPortable = ref.notifier(updateProvider).isPortableMode;
        final canInstallDirectly = checkPlatform([TargetPlatform.windows]) && updateState.selectedAsset != null;

        return PopScope(
          canPop: !isBusy,
          child: AlertDialog(
            title: Row(
              children: [
                Icon(Icons.system_update_alt, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(child: Text(strings.dialogTitle)),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480, maxHeight: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Chip(
                        label: Text('$currentVersion → ${release.version}'),
                        visualDensity: VisualDensity.compact,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          updateState.repository,
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          release.body.isNotEmpty ? release.body : strings.noReleaseNotes,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (updateState.status == UpdateCheckStatus.downloading) ...[
                    Text(
                      _formatDownloadProgress(
                        strings.downloadingLabel,
                        updateState.downloadedBytes,
                        updateState.totalBytes,
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    CustomProgressBar(progress: updateState.downloadProgress),
                  ] else if (updateState.status == UpdateCheckStatus.installing) ...[
                    Text(strings.installingLabel, style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    const CustomProgressBar(progress: null),
                  ] else if (updateState.status == UpdateCheckStatus.error && updateState.errorMessage != null) ...[
                    Text(
                      updateState.errorMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
                    ),
                  ] else if (canInstallDirectly) ...[
                    Text(
                      isPortable ? strings.portableNotice : strings.installerNotice,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ] else if (checkPlatform([TargetPlatform.windows])) ...[
                    Text(
                      strings.noWindowsAssetNotice,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              if (updateState.status == UpdateCheckStatus.downloading) ...[
                TextButton(
                  onPressed: () {
                    ref.notifier(updateProvider).cancelDownload();
                  },
                  child: Text(strings.cancelButton),
                ),
              ] else if (updateState.status != UpdateCheckStatus.installing) ...[
                TextButton(
                  onPressed: () async {
                    await ref.notifier(updateProvider).skipVersion(release.version);
                    if (context.mounted) {
                      context.pop();
                    }
                  },
                  child: Text(strings.skipVersionButton),
                ),
                TextButton(
                  onPressed: () => context.pop(),
                  child: Text(strings.laterButton),
                ),
                if (release.htmlUrl.isNotEmpty && !canInstallDirectly)
                  FilledButton(
                    onPressed: () async {
                      await launchUrl(
                        Uri.parse(release.htmlUrl),
                        mode: LaunchMode.externalApplication,
                      );
                      if (context.mounted) {
                        context.pop();
                      }
                    },
                    child: Text(strings.openReleasePageButton),
                  ),
                if (canInstallDirectly)
                  FilledButton(
                    onPressed: () async {
                      await ref.notifier(updateProvider).downloadAndInstallUpdate();
                    },
                    child: Text(
                      updateState.status == UpdateCheckStatus.error ? strings.retryButton : strings.updateNowButton,
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}

String _formatDownloadProgress(String label, int received, int total) {
  final receivedMb = (received / (1024 * 1024)).toStringAsFixed(1);
  if (total <= 0) {
    return '$label ($receivedMb MB)';
  }
  final totalMb = (total / (1024 * 1024)).toStringAsFixed(1);
  final percent = ((received / total) * 100).clamp(0, 100).toStringAsFixed(0);
  return '$label $percent% ($receivedMb / $totalMb MB)';
}
