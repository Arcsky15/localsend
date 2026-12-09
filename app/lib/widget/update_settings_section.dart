import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/model/update_info.dart';
import 'package:localsend_app/provider/update_provider.dart';
import 'package:localsend_app/util/native/app_updater.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/util/update_strings.dart';
import 'package:localsend_app/widget/dialogs/text_field_with_actions.dart';
import 'package:localsend_app/widget/dialogs/update_dialog.dart';
import 'package:localsend_app/widget/tv_focus_ring.dart';
import 'package:refena_flutter/refena_flutter.dart';

class UpdateSettingsSection extends StatefulWidget {
  final bool advanced;

  const UpdateSettingsSection({
    required this.advanced,
    super.key,
  });

  @override
  State<UpdateSettingsSection> createState() => _UpdateSettingsSectionState();
}

class _UpdateSettingsSectionState extends State<UpdateSettingsSection> with Refena {
  late final TextEditingController _repoController;

  @override
  void initState() {
    super.initState();
    _repoController = TextEditingController();
    ensureRef((ref) async {
      await ref.notifier(updateProvider).ensureInitialized();
      if (mounted) {
        setState(() {
          _repoController.text = ref.read(updateProvider).repository;
        });
      }
    });
  }

  @override
  void dispose() {
    _repoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!checkPlatformIsDesktop()) {
      return const SizedBox.shrink();
    }

    final updateState = context.watch(updateProvider);
    final strings = updateStrings;
    final theme = Theme.of(context);

    if (_repoController.text.isEmpty && updateState.repository.isNotEmpty) {
      _repoController.text = updateState.repository;
    }

    final isChecking = updateState.status == UpdateCheckStatus.checking;
    final hasUpdate = updateState.availableRelease != null;
    final String buttonLabel;
    if (isChecking) {
      buttonLabel = strings.checkingButton;
    } else if (hasUpdate) {
      buttonLabel = strings.viewUpdateButton;
    } else {
      buttonLabel = strings.checkNowButton;
    }

    String? statusDescription;
    Color? statusColor;
    if (hasUpdate) {
      statusDescription = strings.updateAvailableMessage(updateState.availableRelease!.version);
      statusColor = theme.colorScheme.primary;
    } else if (updateState.status == UpdateCheckStatus.upToDate) {
      statusDescription = strings.upToDateMessage;
    } else if (updateState.status == UpdateCheckStatus.error && updateState.errorMessage != null) {
      statusDescription = '${strings.checkFailedTitle}: ${updateState.errorMessage}';
      statusColor = theme.colorScheme.error;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.only(left: 15, right: 15, top: 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(strings.sectionTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              _UpdateEntryRow(
                label: strings.autoCheckLabel,
                description: strings.autoCheckDescription,
                child: TvFocusRing.around(
                  shape: RoundedRectangleBorder(borderRadius: theme.inputDecorationTheme.borderRadius),
                  child: Stack(
                    children: [
                      Container(
                        width: double.infinity,
                        height: 50,
                        decoration: BoxDecoration(
                          color: theme.inputDecorationTheme.fillColor,
                          borderRadius: theme.inputDecorationTheme.borderRadius,
                        ),
                      ),
                      Positioned.fill(
                        child: Center(
                          child: Switch(
                            value: updateState.autoCheckEnabled,
                            onChanged: (value) async {
                              await ref.notifier(updateProvider).setAutoCheckEnabled(value);
                            },
                            activeTrackColor: theme.colorScheme.primary,
                            activeThumbColor: theme.colorScheme.onPrimary,
                            inactiveThumbColor: theme.colorScheme.outline,
                            inactiveTrackColor: theme.colorScheme.surface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _UpdateEntryRow(
                label: strings.checkNowLabel,
                description: statusDescription,
                descriptionColor: statusColor,
                child: TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: hasUpdate ? theme.colorScheme.primary : theme.inputDecorationTheme.fillColor,
                    shape: RoundedRectangleBorder(borderRadius: theme.inputDecorationTheme.borderRadius),
                    foregroundColor: hasUpdate ? theme.colorScheme.onPrimary : theme.colorScheme.onSurface,
                  ),
                  onPressed: isChecking
                      ? null
                      : () async {
                          if (hasUpdate) {
                            await UpdateDialog.open(context);
                            return;
                          }
                          final release = await ref.notifier(updateProvider).checkForUpdates(manual: true);
                          if (!context.mounted) {
                            return;
                          }
                          if (release != null) {
                            await UpdateDialog.open(context);
                          } else {
                            final latestState = ref.read(updateProvider);
                            if (latestState.status == UpdateCheckStatus.upToDate) {
                              context.showSnackBar(strings.upToDateMessage);
                            } else if (latestState.errorMessage != null) {
                              context.showSnackBar('${strings.checkFailedTitle}: ${latestState.errorMessage}');
                            }
                          }
                        },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Text(
                      buttonLabel,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: hasUpdate ? theme.colorScheme.onPrimary : null,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
              if (widget.advanced)
                _UpdateEntryRow(
                  label: strings.sourceRepoLabel,
                  description: strings.sourceRepoDescription,
                  child: TextFieldWithActions(
                    name: strings.sourceRepoLabel,
                    controller: _repoController,
                    allowEmpty: false,
                    onSubmitted: (value) async {
                      final ok = await ref.notifier(updateProvider).setRepository(value);
                      if (!context.mounted) {
                        return;
                      }
                      setState(() {
                        _repoController.text = ref.read(updateProvider).repository;
                      });
                      if (!ok) {
                        context.showSnackBar(strings.sourceRepoInvalid);
                      }
                    },
                    actions: [
                      Tooltip(
                        message: strings.resetSourceTooltip,
                        child: IconButton(
                          onPressed: () {
                            _repoController.text = normalizeGitHubRepository(defaultUpdateRepository) ?? 'Arcsky15/localsend';
                          },
                          icon: const Icon(Icons.restore),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UpdateEntryRow extends StatelessWidget {
  final String label;
  final String? description;
  final Color? descriptionColor;
  final Widget child;

  const _UpdateEntryRow({
    required this.label,
    required this.child,
    this.description,
    this.descriptionColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label),
                if (description != null)
                  Text(
                    description!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: descriptionColor ?? theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 150,
            child: child,
          ),
        ],
      ),
    );
  }
}
