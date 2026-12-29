import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../settings/application/app_lock_controller.dart';
import '../../settings/application/theme_controller.dart';
import '../data/apps_script_boilerplate.dart';
import '../data/google_sheets_secret_store.dart';
import '../data/google_sheets_service.dart';
import '../data/cisa_sync_service.dart';
import '../application/developer_unlock.dart';
import '../data/background_sync_service.dart';
import '../../settings/data/drive_service.dart';
import '../../settings/data/local_backup_service.dart';
import '../../attendance/data/attendance_repository.dart';
import '../../hub/presentation/members_page.dart';
import '../../hub/data/event_repository.dart';
import '../../../data/session_repository.dart';

import 'cloud_backup_page.dart';
import 'cisa_sync_settings_page.dart';
import 'manage_backup_data_page.dart';
import '../../reminders/application/attendance_reminder_service.dart';
import '../../reminders/application/reminder_settings_controller.dart';
import '../../reminders/presentation/reminders_settings_section.dart';
import '../../../core/crashlytics/crash_reporting_service.dart';
import '../../../core/design/app_shimmer.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/design/fluid_loading_border.dart';
import '../../../core/design/widgets/conv_primitives.dart';
import '../../../core/design/widgets/conv_theme.dart';
import '../../../core/design/widgets/skeleton_switcher.dart';

const String _privacyPolicyUrl =
    'https://shir0o.github.io/attd/PRIVACY_POLICY.html';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.themeController,
    required this.driveService,
    required this.localBackupService,
    required this.attendanceRepository,
    required this.eventRepository,
    required this.sessionRepository,
    this.appLockController,
    this.backgroundSyncService,
    this.crashReportingService,
    this.reminderSettingsController,
    this.reminderService,
    this.googleSheetsSecretStore,
    this.disableAnimations = false,
  });

  final ThemeController themeController;
  final DriveService driveService;
  final LocalBackupService localBackupService;
  final AttendanceRepository attendanceRepository;
  final EventRepository eventRepository;
  final SessionRepository sessionRepository;
  final AppLockController? appLockController;
  final BackgroundSyncService? backgroundSyncService;
  final CrashReportingService? crashReportingService;
  final ReminderSettingsController? reminderSettingsController;
  final AttendanceReminderService? reminderService;
  final GoogleSheetsSecretStore? googleSheetsSecretStore;
  final bool disableAnimations;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _googleSheetsService = GoogleSheetsService();
  late final GoogleSheetsSecretStore _sheetsSecretStore;
  final _sheetsUrlController = TextEditingController();
  final _sheetsSecretController = TextEditingController();
  final _cisaSyncService = CisaSyncService();
  bool _isSavingUrl = false;
  bool _isSavingSecret = false;
  GoogleSheetsSecretStatus _sheetsSecretStatus = GoogleSheetsSecretStatus.ok;
  bool _isInitialLoading = true;
  bool _isOperating = false;
  bool _restoring = false;
  bool _dataModified = false;
  bool _devUnlocked = false;
  final _developerUnlock = DeveloperUnlock();

  @override
  void initState() {
    super.initState();
    _sheetsSecretStore =
        widget.googleSheetsSecretStore ?? GoogleSheetsSecretStore();
    _loadIntegrationSettings();
  }

  Future<void> _performOperation(Future<void> Function() action) async {
    setState(() => _isOperating = true);
    try {
      await action();
    } finally {
      if (mounted) {
        setState(() => _isOperating = false);
      }
    }
  }

  BackgroundSyncService get _backgroundSync =>
      widget.backgroundSyncService ?? BackgroundSyncService();

  void _markDataModified() {
    if (!_dataModified) {
      setState(() => _dataModified = true);
    }
  }

  Future<void> _restoreLocalBackup() async {
    final messenger = ScaffoldMessenger.of(context);
    File? file;
    try {
      file = await widget.localBackupService.pickBackupFile();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not open the file picker: $e')),
      );
      return;
    }
    if (!mounted || file == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore from local backup?'),
        content: const Text(
          'This replaces the sessions, families, events and history on this '
          'device with the selected ZIP. Previous copies are kept only while the '
          'restore runs and are removed once it succeeds.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm_local_restore'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _restoring = true);
    try {
      final restored = await widget.localBackupService.restoreFromBackup(file);
      await Future.wait([
        widget.sessionRepository.refresh(),
        widget.attendanceRepository.refresh(),
        widget.eventRepository.refresh(),
      ]);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Restored ${restored.length} file${restored.length == 1 ? '' : 's'} '
            'from ${file.uri.pathSegments.last}.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Restore failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _loadIntegrationSettings() async {
    setState(() => _isInitialLoading = true);
    final prefs = await SharedPreferences.getInstance();
    // Simulate a brief delay to ensure skeleton is visible on first load
    if (!widget.disableAnimations) {
      await Future.delayed(const Duration(milliseconds: 800));
    }
    final devUnlocked = await _developerUnlock.isUnlocked();
    final secretRead = await _sheetsSecretStore.read();
    if (!mounted) return;
    setState(() {
      _devUnlocked = devUnlocked;
      _sheetsUrlController.text = prefs.getString('googleSheetsUrl') ?? '';
      _sheetsSecretController.text = secretRead.secret;
      _sheetsSecretStatus = secretRead.status;
      _isInitialLoading = false;
    });
  }

  /// Seven taps on the version number in About unlock the integration
  /// settings for this install (issue: hide attd/bnpb/cisa plumbing).
  Future<void> _handleVersionTap() async {
    if (_devUnlocked) return;
    final remaining = await _developerUnlock.registerTap();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    if (remaining == 0) {
      setState(() => _devUnlocked = true);
      messenger.showSnackBar(
        const SnackBar(content: Text('Developer options unlocked')),
      );
    } else if (remaining <= 3) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('$remaining more…'),
          duration: const Duration(milliseconds: 900),
        ),
      );
    }
  }

  Future<void> _saveGoogleSheetsUrl(String url) async {
    final trimmedUrl = url.trim();
    if (trimmedUrl.isNotEmpty) {
      final uri = Uri.tryParse(trimmedUrl);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('URL must use HTTPS (https://).'),
              ),
            );
        }
        return;
      }
    }
    setState(() => _isSavingUrl = true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('googleSheetsUrl', trimmedUrl);
    if (!mounted) return;
    setState(() => _isSavingUrl = false);
  }

  Future<void> _saveGoogleSheetsSecret(String secret) async {
    if (_sheetsSecretStatus == GoogleSheetsSecretStatus.unavailable) return;
    setState(() {
      _isSavingSecret = true;
      _sheetsSecretStatus = GoogleSheetsSecretStatus.ok;
    });
    String? error;
    try {
      await _sheetsSecretStore.write(secret);
    } catch (_) {
      error = 'Could not save the Sync Secret.';
    }
    if (!mounted) return;
    setState(() => _isSavingSecret = false);
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error)),
      );
    }
  }

  String? get _sheetsSecretMessage => switch (_sheetsSecretStatus) {
        GoogleSheetsSecretStatus.unavailable =>
          'Could not read the saved secret from secure storage. Reopen Settings to try again.',
        GoogleSheetsSecretStatus.lost =>
          'The saved secret could not be recovered. Enter it again.',
        GoogleSheetsSecretStatus.ok => null,
      };

  @override
  void dispose() {
    _googleSheetsService.close();
    _sheetsUrlController.dispose();
    _sheetsSecretController.dispose();
    _cisaSyncService.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.conv;
    final colorScheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop && result == null) {
          // If popped without a result (e.g. system back), return our flag
          Navigator.of(context).pop(_dataModified);
        }
      },
      child: Scaffold(
        backgroundColor: c.bg,
        appBar: AppBar(
          backgroundColor: c.bg,
          elevation: 0,
          leading: IconButton(
            icon: Icon(Icons.arrow_back, color: c.ink),
            onPressed: () => Navigator.of(context).pop(_dataModified),
          ),
          title: const ConvEyebrow('Settings'),
          centerTitle: true,
        ),
        body: FluidLoadingBorder(
          isLoading: _isOperating,
          child: SkeletonSwitcher(
            loading: _isInitialLoading,
            disableAnimations: widget.disableAnimations,
            skeleton: _buildSkeleton(context),
            child: ListenableBuilder(
              listenable: widget.driveService,
              builder: (context, _) {
                final isSyncing = widget.driveService.isSyncing;
                final isSignedIn = widget.driveService.currentUser != null;

                return ListView(
                  key: const ValueKey('content'),
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 32),
                  children: [
                    Text(
                      'Settings',
                      style: AppTypography.fraunces(
                        fontSize: 32,
                        fontWeight: FontWeight.w400,
                        letterSpacing: -0.96,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 20),

                    // ── Appearance ───────────────────────────────────────────
                    _SettingSection(
                      title: 'Appearance',
                      children: [
                        ListenableBuilder(
                          listenable: widget.themeController,
                          builder: (context, _) {
                            return _SettingRow(
                              icon: Icons.palette,
                              title: 'Theme Mode',
                              showChevron: false,
                              trailing: DropdownButtonHideUnderline(
                                child: DropdownButton<ThemeMode>(
                                  value: widget.themeController.themeMode,
                                  alignment: Alignment.centerRight,
                                  icon: Icon(
                                    Icons.arrow_drop_down,
                                    color: c.ink3,
                                  ),
                                  style: AppTypography.geist(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: c.ink2,
                                  ),
                                  selectedItemBuilder: (BuildContext context) {
                                    return ThemeMode.values
                                        .map((ThemeMode mode) {
                                      return Container(
                                        alignment: Alignment.centerRight,
                                        child: Text(
                                          _getThemeLabel(mode),
                                          textAlign: TextAlign.right,
                                        ),
                                      );
                                    }).toList();
                                  },
                                  items: ThemeMode.values.map((mode) {
                                    return DropdownMenuItem(
                                      value: mode,
                                      alignment: Alignment.centerRight,
                                      child: Text(_getThemeLabel(mode)),
                                    );
                                  }).toList(),
                                  onChanged: (value) {
                                    if (value != null) {
                                      widget.themeController.updateThemeMode(
                                        value,
                                      );
                                    }
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // ── Privacy ───────────────────────────────────────────────
                    if (widget.appLockController != null ||
                        widget.crashReportingService != null) ...[
                      _SettingSection(
                        title: 'Privacy',
                        children: [
                          if (widget.appLockController != null)
                            _AppLockTile(controller: widget.appLockController!),
                          if (widget.crashReportingService != null)
                            _CrashReportingTile(
                                service: widget.crashReportingService!),
                        ],
                      ),
                      const SizedBox(height: 24),
                    ],

                    // ── Reminders ─────────────────────────────────────────────
                    if (widget.reminderSettingsController != null) ...[
                      _SettingSection(
                        title: 'Reminders',
                        children: [
                          RemindersSettingsSection(
                            controller: widget.reminderSettingsController!,
                            reminderService: widget.reminderService,
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                    ],

                    // ── Cloud Sync (Google Drive) ─────────────────────────────
                    _SettingSection(
                      title: 'Cloud Sync (Google Drive)',
                      children: [
                        // Google Drive hero card
                        ConvCard(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: c.primary.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Icon(
                                      Icons.cloud_sync,
                                      color: c.primary,
                                      size: 22,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Google Drive',
                                          style: AppTypography.geist(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                            color: c.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          isSignedIn
                                              ? (widget.driveService.currentUser
                                                      ?.email ??
                                                  'Signed in')
                                              : 'Not signed in',
                                          style: AppTypography.geist(
                                            fontSize: 13,
                                            color: c.ink3,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isSignedIn) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: c.present,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 16),
                              if (!isSignedIn)
                                FilledButton.icon(
                                  onPressed: _isOperating
                                      ? null
                                      : () async {
                                          final scaffoldMessenger =
                                              ScaffoldMessenger.of(context);
                                          await _performOperation(() async {
                                            try {
                                              await widget.driveService
                                                  .signIn();
                                              if (widget.driveService
                                                      .currentUser !=
                                                  null) {
                                                await widget.driveService
                                                    .setDriveSyncEnabled(true);
                                                // Auto-sync is always on while
                                                // signed in.
                                                await _backgroundSync
                                                    .registerPeriodicSync();
                                              }
                                            } catch (e) {
                                              scaffoldMessenger.showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    'Sign in failed: $e',
                                                  ),
                                                ),
                                              );
                                            }
                                          });
                                        },
                                  icon: const Icon(Icons.login, size: 18),
                                  label: const Text('Sign In'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: c.primary,
                                    foregroundColor: c.onPrimary,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                )
                              else
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: _isOperating
                                            ? null
                                            : () async {
                                                final confirmed =
                                                    await _showConfirmDialog(
                                                  context,
                                                  title: 'Sign Out?',
                                                  message:
                                                      'You will no longer be able to sync with Google Drive until you sign in again.',
                                                  confirmLabel: 'Sign Out',
                                                );
                                                if (confirmed == true) {
                                                  await _performOperation(
                                                    () async {
                                                      await widget.driveService
                                                          .signOut();
                                                      await _backgroundSync
                                                          .cancelSync();
                                                    },
                                                  );
                                                }
                                              },
                                        icon:
                                            const Icon(Icons.logout, size: 18),
                                        label: const Text('Sign Out'),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: c.absent,
                                          side: BorderSide(color: c.absent),
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 12,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: FilledButton.icon(
                                        onPressed: isSyncing || _isOperating
                                            ? null
                                            : () async {
                                                final scaffoldMessenger =
                                                    ScaffoldMessenger.of(
                                                        context);
                                                final url = _sheetsUrlController
                                                    .text
                                                    .trim();
                                                await _performOperation(
                                                    () async {
                                                  try {
                                                    if (url.isNotEmpty) {
                                                      await Future.wait([
                                                        widget.driveService
                                                            .syncFiles(
                                                          actionTitle:
                                                              'Sheets & Drive Sync',
                                                          tags: [
                                                            'Manual',
                                                            'Sheets',
                                                          ],
                                                        ),
                                                        _googleSheetsService
                                                            .syncAttendance(
                                                          url,
                                                          secret:
                                                              _sheetsSecretController
                                                                  .text,
                                                        ),
                                                      ]);
                                                      _markDataModified();
                                                      scaffoldMessenger
                                                          .showSnackBar(
                                                        const SnackBar(
                                                          content: Text(
                                                            'Backed up to Drive and Synced to Sheets.',
                                                          ),
                                                        ),
                                                      );
                                                    } else {
                                                      await widget.driveService
                                                          .syncFiles(
                                                        actionTitle:
                                                            'Manual Drive Sync',
                                                        tags: ['Manual'],
                                                      );
                                                      _markDataModified();
                                                      scaffoldMessenger
                                                          .showSnackBar(
                                                        const SnackBar(
                                                          content: Text(
                                                            'Sync completed successfully',
                                                          ),
                                                        ),
                                                      );
                                                    }
                                                  } on SyncInterruptedException catch (e) {
                                                    scaffoldMessenger
                                                        .showSnackBar(
                                                      SnackBar(
                                                        content:
                                                            Text(e.message),
                                                      ),
                                                    );
                                                  } catch (e) {
                                                    scaffoldMessenger
                                                        .showSnackBar(
                                                      SnackBar(
                                                        content: Text(
                                                            'Sync failed: $e'),
                                                      ),
                                                    );
                                                  }
                                                });
                                              },
                                        icon: isSyncing
                                            ? const SizedBox(
                                                width: 16,
                                                height: 16,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: Colors.white,
                                                ),
                                              )
                                            : const Icon(Icons.sync, size: 18),
                                        label: Text(
                                          isSyncing ? 'Syncing…' : 'Sync Now',
                                        ),
                                        style: FilledButton.styleFrom(
                                          backgroundColor: c.primary,
                                          foregroundColor: c.onPrimary,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 12,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        if (isSignedIn) ...[
                          _SettingRow(
                            key: const ValueKey('auto_sync_status_tile'),
                            icon: Icons.autorenew,
                            title: 'Auto-Sync',
                            subtitle: _formatLastBackgroundSync(
                              widget.driveService.lastBackgroundSyncTime,
                              widget.driveService.lastBackgroundSyncStatus,
                            ),
                            showChevron: false,
                          ),
                          _SettingRow(
                            icon: Icons.history,
                            title: 'Version history',
                            subtitle:
                                'Restore a snapshot · overwrite local or cloud',
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => CloudBackupPage(
                                    driveService: widget.driveService,
                                  ),
                                ),
                              );
                              _markDataModified();
                            },
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 24),

                    // ── Integrations ───────────────────────────────────────────
                    _SettingSection(
                      title: 'Integrations',
                      children: [
                        _GoogleSheetsSection(
                          isSavingUrl: _isSavingUrl,
                          sheetsUrlController: _sheetsUrlController,
                          onSave: _saveGoogleSheetsUrl,
                          isSavingSecret: _isSavingSecret,
                          sheetsSecretController: _sheetsSecretController,
                          secretMessage: _sheetsSecretMessage,
                          secretReadOnly: _sheetsSecretStatus ==
                              GoogleSheetsSecretStatus.unavailable,
                          onSaveSecret: _saveGoogleSheetsSecret,
                        ),
                        if (_devUnlocked)
                          _SettingRow(
                            key: const ValueKey('cisa_campus_tracker_tile'),
                            icon: Icons.sync_alt,
                            title: 'CISA Campus Tracker',
                            subtitle:
                                'Configure attendance sync to CISA Campus Work Tracker',
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => CisaSyncSettingsPage(
                                    cisaSyncService: _cisaSyncService,
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // ── Data Management ───────────────────────────────────────
                    _SettingSection(
                      title: 'Data Management',
                      children: [
                        _SettingRow(
                          key: const ValueKey('manage_members_tile'),
                          icon: Icons.people_outline,
                          title: 'Manage Members',
                          subtitle: 'Add, edit, or remove members',
                          onTap: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => MembersPage(
                                  attendanceRepository:
                                      widget.attendanceRepository,
                                  sessionRepository: widget.sessionRepository,
                                ),
                              ),
                            );
                            _markDataModified();
                          },
                        ),
                        if (_devUnlocked)
                          _SettingRow(
                            key: const ValueKey('manage_backup_data_tile'),
                            icon: Icons.cleaning_services,
                            title: 'Manage Backup Data',
                            subtitle: 'Clean up hidden or orphaned records',
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ManageBackupDataPage(
                                    attendanceRepository:
                                        widget.attendanceRepository,
                                    eventRepository: widget.eventRepository,
                                    sessionRepository: widget.sessionRepository,
                                  ),
                                ),
                              );
                              _markDataModified();
                            },
                          ),
                        _SettingRow(
                          icon: Icons.save,
                          title: 'Backup to Local Storage',
                          subtitle: 'Create a full backup on this device',
                          onTap: () async {
                            final scaffoldMessenger =
                                ScaffoldMessenger.of(context);
                            try {
                              await widget.localBackupService.createBackup();
                            } catch (e) {
                              scaffoldMessenger.showSnackBar(
                                SnackBar(
                                  content: Text('Backup failed: $e'),
                                ),
                              );
                            }
                          },
                        ),
                        _SettingRow(
                          key: const ValueKey('restore_local_backup_tile'),
                          icon: Icons.settings_backup_restore,
                          title: 'Restore from Local Storage',
                          subtitle: _restoring
                              ? 'Restoring…'
                              : 'Replace local data from a backup ZIP',
                          onTap: _restoring ? null : _restoreLocalBackup,
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // ── Information ───────────────────────────────────────────
                    _SettingSection(
                      title: 'Information',
                      children: [
                        _SettingRow(
                          icon: Icons.feedback_outlined,
                          title: 'Feedback & Support',
                          subtitle: 'Report a bug or request a feature',
                          onTap: () async {
                            String? encodeQueryParameters(
                                Map<String, String> params) {
                              return params.entries
                                  .map((MapEntry<String, String> e) =>
                                      '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}')
                                  .join('&');
                            }

                            final Uri emailLaunchUri = Uri(
                              scheme: 'mailto',
                              path: 'twangdeveloper@gmail.com',
                              query: encodeQueryParameters(<String, String>{
                                'subject': 'Attendance Tracker Feedback',
                                'body':
                                    'App Version: 1.2.0+13\n\nDescribe your feedback or bug here...',
                              }),
                            );

                            try {
                              await launchUrl(
                                emailLaunchUri,
                                mode: LaunchMode.externalApplication,
                              );
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Could not launch email app'),
                                  ),
                                );
                              }
                            }
                          },
                        ),
                        _SettingRow(
                          icon: Icons.security,
                          title: 'Privacy Policy',
                          subtitle: 'How your data is handled',
                          onTap: () {
                            showModalBottomSheet(
                              context: context,
                              isScrollControlled: true,
                              useSafeArea: true,
                              backgroundColor: colorScheme.surface,
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(28),
                                ),
                              ),
                              builder: (context) => DraggableScrollableSheet(
                                initialChildSize: 0.9,
                                minChildSize: 0.5,
                                maxChildSize: 0.95,
                                expand: false,
                                builder: (context, scrollController) {
                                  return Column(
                                    children: [
                                      const SizedBox(height: 12),
                                      Container(
                                        width: 32,
                                        height: 4,
                                        decoration: BoxDecoration(
                                          color: colorScheme.onSurfaceVariant
                                              .withValues(alpha: 0.4),
                                          borderRadius:
                                              BorderRadius.circular(2),
                                        ),
                                      ),
                                      Expanded(
                                        child: ListView(
                                          controller: scrollController,
                                          padding: const EdgeInsets.all(24),
                                          children: [
                                            Text(
                                              'Privacy Policy',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .headlineMedium
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.bold,
                                                    color:
                                                        colorScheme.onSurface,
                                                  ),
                                            ),
                                            const SizedBox(height: 24),
                                            Text(
                                              'Attendance Tracker is designed with privacy as a core principle. Your data belongs to you.',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleMedium
                                                  ?.copyWith(
                                                    color: colorScheme.primary,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                            ),
                                            const SizedBox(height: 32),
                                            _buildPolicyPoint(
                                              context,
                                              Icons.storage,
                                              'Local-First Storage',
                                              'Your attendance records, member lists and events are stored on your device. We do not run a server that stores your attendance data.',
                                            ),
                                            _buildPolicyPoint(
                                              context,
                                              Icons.bug_report_outlined,
                                              'Opt-In Crash Diagnostics',
                                              'Crash and error reports go to Firebase Crashlytics (Google) only if you agree. They include error details, the app version and device model; the app does not attach names, emails, rosters or tokens. Change this any time under Privacy.',
                                            ),
                                            _buildPolicyPoint(
                                              context,
                                              Icons.cloud_off,
                                              'No Ads or Tracking',
                                              'No advertising identifiers, analytics or tracking. We do not sell or share personal information.',
                                            ),
                                            _buildPolicyPoint(
                                              context,
                                              Icons.folder_shared,
                                              'Syncs You Choose',
                                              'Google Drive sync uses the drive.file scope, so the app only sees files it created. Apps Script, CISA tracker and Claude connector sync send data only to destinations you set up, over HTTPS.',
                                            ),
                                            _buildPolicyPoint(
                                              context,
                                              Icons.archive_outlined,
                                              'Plain Backups and Exports',
                                              'Backup ZIPs, Drive snapshots, reports and handoff files are not encrypted by the app. Anyone with the file can read it, so keep them somewhere safe.',
                                            ),
                                            _buildPolicyPoint(
                                              context,
                                              Icons.key_outlined,
                                              'Stored Credentials',
                                              'The CISA sync token and Apps Script Sync Secret are kept in your device\'s secure storage (Keychain or Keystore) with no plaintext fallback, and Google sign-in is handled by Google. App exports and backups do not include them.',
                                            ),
                                            _buildPolicyPoint(
                                              context,
                                              Icons.gavel_outlined,
                                              'Your Rights',
                                              'You can view, export, correct and delete your data in the app and your Google Drive. California residents can also ask us to know, delete or correct personal information and to opt out of sale or sharing (we do neither). To make a request, email yilongwang05@gmail.com; we reply within 45 days.',
                                            ),
                                            const SizedBox(height: 24),
                                            Center(
                                              child: FilledButton.tonalIcon(
                                                key: const ValueKey(
                                                  'privacy_policy_link',
                                                ),
                                                onPressed: () async {
                                                  try {
                                                    await launchUrl(
                                                      Uri.parse(
                                                        _privacyPolicyUrl,
                                                      ),
                                                      mode: LaunchMode
                                                          .externalApplication,
                                                    );
                                                  } catch (e) {
                                                    if (context.mounted) {
                                                      ScaffoldMessenger.of(
                                                        context,
                                                      ).showSnackBar(
                                                        const SnackBar(
                                                          content: Text(
                                                            'Could not open the Privacy Policy',
                                                          ),
                                                        ),
                                                      );
                                                    }
                                                  }
                                                },
                                                icon: const Icon(
                                                  Icons.open_in_new,
                                                ),
                                                label: const Text(
                                                  'Read full Privacy Policy',
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 48),
                                            Center(
                                              child: Text(
                                                'Effective Date: December 29, 2026',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall
                                                    ?.copyWith(
                                                      color: colorScheme
                                                          .onSurfaceVariant,
                                                    ),
                                              ),
                                            ),
                                            const SizedBox(height: 24),
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            );
                          },
                        ),
                        _SettingRow(
                          icon: Icons.info_outline,
                          title: 'About',
                          subtitle: 'Version 1.2.0+13',
                          onTap: () {
                            showModalBottomSheet(
                              context: context,
                              isScrollControlled: true,
                              useSafeArea: true,
                              backgroundColor: colorScheme.surface,
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(28),
                                ),
                              ),
                              builder: (context) => DraggableScrollableSheet(
                                initialChildSize: 0.6,
                                minChildSize: 0.4,
                                maxChildSize: 0.9,
                                expand: false,
                                builder: (context, scrollController) {
                                  return Column(
                                    children: [
                                      const SizedBox(height: 12),
                                      Container(
                                        width: 32,
                                        height: 4,
                                        decoration: BoxDecoration(
                                          color: colorScheme.onSurfaceVariant
                                              .withValues(alpha: 0.4),
                                          borderRadius:
                                              BorderRadius.circular(2),
                                        ),
                                      ),
                                      Expanded(
                                        child: ListView(
                                          controller: scrollController,
                                          padding: const EdgeInsets.all(24),
                                          children: [
                                            Center(
                                              child: Container(
                                                width: 80,
                                                height: 80,
                                                decoration: BoxDecoration(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                    20,
                                                  ),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.black
                                                          .withValues(
                                                        alpha: 0.1,
                                                      ),
                                                      blurRadius: 10,
                                                      spreadRadius: 2,
                                                    ),
                                                  ],
                                                ),
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                    20,
                                                  ),
                                                  child: Image.asset(
                                                    'assets/icon/icon.png',
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 24),
                                            Center(
                                              child: Text(
                                                'Attendance Tracker',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .headlineMedium
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color:
                                                          colorScheme.onSurface,
                                                    ),
                                              ),
                                            ),
                                            Center(
                                              child: GestureDetector(
                                                behavior:
                                                    HitTestBehavior.opaque,
                                                onTap: _handleVersionTap,
                                                child: Text(
                                                  'Version 1.2.0+13',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .bodyMedium
                                                      ?.copyWith(
                                                        color: colorScheme
                                                            .onSurfaceVariant,
                                                      ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 32),
                                            _buildPolicyPoint(
                                              context,
                                              Icons.copyright,
                                              'Legalese',
                                              '© 2026 Attendance Tracker Contributors. All rights reserved.',
                                            ),
                                            const SizedBox(height: 48),
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                    Center(
                      child: ConvEyebrow('Attendance · Version 1.2.0+13'),
                    ),
                    const SizedBox(height: 24),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  String _getThemeLabel(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.system:
        return 'System Default';
      case ThemeMode.light:
        return 'Light';
      case ThemeMode.dark:
        return 'Dark';
    }
  }

  Widget _buildSkeleton(BuildContext context) {
    return ListView(
      key: const ValueKey('settings_skeleton'),
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 32),
      children: [
        AppShimmer(
          width: 160,
          height: 36,
          borderRadius: BorderRadius.circular(8),
          disableAnimations: widget.disableAnimations,
        ),
        const SizedBox(height: 20),
        _buildSkeletonSection(context, 1),
        const SizedBox(height: 24),
        _buildSkeletonSection(context, 1, hasButtons: true),
        const SizedBox(height: 24),
        _buildSkeletonSection(context, 4),
        const SizedBox(height: 24),
        _buildSkeletonSection(context, 3),
        const SizedBox(height: 48),
      ],
    );
  }

  Widget _buildSkeletonSection(BuildContext context, int tileCount,
      {bool hasButtons = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 12),
          child: AppShimmer(
            width: 90,
            height: 11,
            borderRadius: BorderRadius.circular(4),
            disableAnimations: widget.disableAnimations,
          ),
        ),
        if (hasButtons) ...[
          _buildSkeletonCard(context, withDot: true),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: AppShimmer(
                  height: 44,
                  width: double.infinity,
                  borderRadius: BorderRadius.circular(14),
                  disableAnimations: widget.disableAnimations,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppShimmer(
                  height: 44,
                  width: double.infinity,
                  borderRadius: BorderRadius.circular(14),
                  disableAnimations: widget.disableAnimations,
                ),
              ),
            ],
          ),
        ] else
          for (int i = 0; i < tileCount; i++) ...[
            _buildSkeletonTile(context),
            if (i < tileCount - 1) const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _buildSkeletonCard(BuildContext context, {bool withDot = false}) {
    return ConvCard(
      padding: const EdgeInsets.all(18),
      child: _skeletonRow(context, dense: false, withDot: withDot),
    );
  }

  Widget _buildSkeletonTile(BuildContext context) {
    return ConvCardSoft(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: _skeletonRow(context, dense: true),
    );
  }

  Widget _skeletonRow(
    BuildContext context, {
    required bool dense,
    bool withDot = false,
  }) {
    final size = dense ? 40.0 : 44.0;
    return Row(
      children: [
        AppShimmer(
          width: size,
          height: size,
          borderRadius: BorderRadius.circular(dense ? 12 : 14),
          disableAnimations: widget.disableAnimations,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppShimmer(
                width: 140,
                height: 14,
                borderRadius: BorderRadius.circular(4),
                disableAnimations: widget.disableAnimations,
              ),
              const SizedBox(height: 8),
              AppShimmer(
                width: 200,
                height: 12,
                borderRadius: BorderRadius.circular(4),
                disableAnimations: widget.disableAnimations,
              ),
            ],
          ),
        ),
        if (withDot) ...[
          const SizedBox(width: 8),
          AppShimmer(
            width: 8,
            height: 8,
            borderRadius: BorderRadius.circular(4),
            disableAnimations: widget.disableAnimations,
          ),
        ],
      ],
    );
  }

  Future<bool?> _showConfirmDialog(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  Widget _buildPolicyPoint(
    BuildContext context,
    IconData icon,
    String title,
    String description,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colorScheme.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Icon(icon, color: colorScheme.primary, size: 20),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 16,
                    color: colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Google Sheets Section (inside Cloud Sync card) ────────────────────────────

class _GoogleSheetsSection extends StatefulWidget {
  const _GoogleSheetsSection({
    required this.isSavingUrl,
    required this.sheetsUrlController,
    required this.onSave,
    required this.isSavingSecret,
    required this.sheetsSecretController,
    required this.secretMessage,
    required this.secretReadOnly,
    required this.onSaveSecret,
  });

  final bool isSavingUrl;
  final TextEditingController sheetsUrlController;
  final ValueChanged<String> onSave;
  final bool isSavingSecret;
  final TextEditingController sheetsSecretController;
  final String? secretMessage;
  final bool secretReadOnly;
  final ValueChanged<String> onSaveSecret;

  @override
  State<_GoogleSheetsSection> createState() => _GoogleSheetsSectionState();
}

class _GoogleSheetsSectionState extends State<_GoogleSheetsSection> {
  bool _obscureSecret = true;

  @override
  Widget build(BuildContext context) {
    final isSavingUrl = widget.isSavingUrl;
    final sheetsUrlController = widget.sheetsUrlController;
    final onSave = widget.onSave;
    final isSavingSecret = widget.isSavingSecret;
    final sheetsSecretController = widget.sheetsSecretController;
    final secretMessage = widget.secretMessage;
    final secretReadOnly = widget.secretReadOnly;
    final onSaveSecret = widget.onSaveSecret;
    const script = appsScriptSyncBoilerplate;
    final c = context.conv;
    return ConvCardSoft(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ElevatedButton.icon(
            onPressed: () async {
              await Clipboard.setData(const ClipboardData(text: script));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Boilerplate copied to clipboard!'),
                  ),
                );
              }
            },
            icon: const Icon(Icons.copy),
            label: const Text('Copy Apps Script Boilerplate'),
            style: ElevatedButton.styleFrom(
              backgroundColor: c.primary,
              foregroundColor: c.onPrimary,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '1. Create a Google Sheet and open Extensions > Apps Script.\n'
            '2. Paste the copied script.\n'
            '3. Under Project Settings > Script Properties, add '
            'ATTENDANCE_SYNC_TOKEN with the same value as Sync Secret.\n'
            '4. Deploy as Web App (Execute as: Me, Who has access: Anyone).\n'
            '5. Paste the deployment URL and Sync Secret below.\n'
            'Existing deployments must be updated and redeployed this way.',
            style: AppTypography.geist(
              fontSize: 14,
              color: c.ink3,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('google_sheets_url_field'),
            controller: sheetsUrlController,
            decoration: InputDecoration(
              labelText: 'Web App URL',
              hintText: 'https://script.google.com/macros/s/...',
              border: const OutlineInputBorder(),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (sheetsUrlController.text.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.clear, size: 20),
                      tooltip: 'Clear URL',
                      onPressed: () {
                        sheetsUrlController.clear();
                        onSave('');
                      },
                    ),
                  if (isSavingUrl)
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: Padding(
                        padding: EdgeInsets.all(4.0),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                ],
              ),
            ),
            onChanged: onSave,
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('google_sheets_secret_field'),
            controller: sheetsSecretController,
            obscureText: _obscureSecret,
            readOnly: secretReadOnly,
            decoration: InputDecoration(
              labelText: 'Sync Secret',
              hintText: 'Shared secret for ATTENDANCE_SYNC_TOKEN',
              errorText: secretMessage,
              errorMaxLines: 2,
              border: const OutlineInputBorder(),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(
                      _obscureSecret ? Icons.visibility_off : Icons.visibility,
                      size: 20,
                    ),
                    tooltip: _obscureSecret ? 'Show Secret' : 'Hide Secret',
                    onPressed: () {
                      setState(() => _obscureSecret = !_obscureSecret);
                    },
                  ),
                  if (sheetsSecretController.text.isNotEmpty && !secretReadOnly)
                    IconButton(
                      icon: const Icon(Icons.clear, size: 20),
                      tooltip: 'Clear Secret',
                      onPressed: () {
                        sheetsSecretController.clear();
                        onSaveSecret('');
                        setState(() {});
                      },
                    ),
                  if (isSavingSecret)
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: Padding(
                        padding: EdgeInsets.all(4.0),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                ],
              ),
            ),
            onChanged: (value) {
              onSaveSecret(value);
              setState(() {});
            },
          ),
          if (sheetsUrlController.text.trim().isNotEmpty &&
              sheetsSecretController.text.trim().isEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Sync Secret is not set. Add one and redeploy the Apps Script '
              'so only this app can write to your sheet.',
              style: AppTypography.geist(
                fontSize: 13,
                color: c.ink3,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Shared Widgets ────────────────────────────────────────────────────────────

class _SettingSection extends StatelessWidget {
  const _SettingSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 12),
          child: ConvEyebrow(title),
        ),
        for (int i = 0; i < children.length; i++) ...[
          children[i],
          if (i < children.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// Reusable leading icon — primary-tinted rounded square (JSX SettingRow icon).
class _SettingLeadingIcon extends StatelessWidget {
  const _SettingLeadingIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.conv;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: c.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: c.primary, size: 20),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.showChevron = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;

  /// Card width (at 1x text) that leaves room for the title to sit beside a
  /// wide trailing control such as the theme dropdown's "System Default".
  /// Narrower cards — a 320 dp phone, or a larger text scale — move the
  /// control under the title so the title keeps a readable line instead of
  /// being squeezed to one letter per line.
  static const double _inlineRowWidth = 300;

  @override
  Widget build(BuildContext context) {
    final c = context.conv;
    final control = trailing;
    final chevron = control == null && showChevron
        ? Icon(Icons.chevron_right, color: c.ink3, size: 22)
        : null;

    final titles = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: AppTypography.geist(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: c.ink,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            style: AppTypography.geist(fontSize: 12, color: c.ink3),
          ),
        ],
      ],
    );

    return ConvCardSoft(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Nonlinear scaling: ask the scaler for the 14 px step we care about.
          final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

          if (control == null ||
              constraints.maxWidth >= _inlineRowWidth * textScale) {
            return Row(
              children: [
                _SettingLeadingIcon(icon),
                const SizedBox(width: 14),
                Expanded(child: titles),
                if (control != null || chevron != null)
                  const SizedBox(width: 12),
                if (control != null) control,
                if (chevron != null) chevron,
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _SettingLeadingIcon(icon),
                  const SizedBox(width: 14),
                  Expanded(child: titles),
                ],
              ),
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerRight, child: control),
            ],
          );
        },
      ),
    );
  }
}

class _AppLockTile extends StatefulWidget {
  const _AppLockTile({required this.controller});

  final AppLockController controller;

  @override
  State<_AppLockTile> createState() => _AppLockTileState();
}

class _AppLockTileState extends State<_AppLockTile> {
  bool _supported = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChange);
    _probe();
  }

  Future<void> _probe() async {
    final ok = await widget.controller.canUseAppLock();
    if (!mounted) return;
    setState(() => _supported = ok);
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChange);
    super.dispose();
  }

  Future<void> _toggle(bool value) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = value
        ? await widget.controller.enable()
        : await widget.controller.disable();
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            value
                ? 'Authentication failed. App lock not enabled.'
                : 'Authentication failed. App lock still enabled.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return _SettingRow(
      icon: Icons.lock_outline,
      title: 'App Lock',
      subtitle: _supported
          ? 'Require biometrics or device passcode to open Attendance'
          : 'Set up biometrics or a device passcode to use App Lock',
      trailing: ConvToggle(
        value: widget.controller.isEnabled,
        onChanged: (!_supported || _busy) ? null : _toggle,
      ),
    );
  }
}

class _CrashReportingTile extends StatelessWidget {
  const _CrashReportingTile({required this.service});

  final CrashReportingService service;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        return _SettingRow(
          icon: Icons.shield_outlined,
          title: 'Crash Diagnostics',
          subtitle:
              'Send crash details, app version, device/OS info, and a Crashlytics installation ID to help fix issues. No attendee names are collected.',
          showChevron: false,
          trailing: ConvToggle(
            value: service.isCollectionEnabled,
            onChanged: (val) => service.setCollectionEnabled(val),
          ),
        );
      },
    );
  }
}

String _formatLastBackgroundSync(DateTime? time, String? status) {
  if (time == null) {
    if (status != null && status.isNotEmpty) {
      return 'Status: $status';
    }
    return 'Periodic background backup every 12 hours';
  }
  final now = DateTime.now();
  final diff = now.difference(time);
  String timeStr;
  if (diff.inMinutes < 1) {
    timeStr = 'Just now';
  } else if (diff.inMinutes < 60) {
    timeStr = '${diff.inMinutes}m ago';
  } else if (diff.inHours < 24) {
    timeStr = '${diff.inHours}h ago';
  } else {
    timeStr = '${diff.inDays}d ago';
  }
  return 'Last auto-synced $timeStr${status != null ? ' · $status' : ''}';
}
