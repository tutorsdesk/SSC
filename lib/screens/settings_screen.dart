import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../data/question_sync.dart';
import '../services/app_settings.dart';
import '../services/app_version.dart';
import '../services/auth_service.dart';
import '../services/local_diagnostics.dart';
import '../theme/design_tokens.dart';
import '../widgets/app_update_dialogs.dart';
import '../widgets/offline_banner.dart';
import '../widgets/td_ui.dart';
import 'profile_screen.dart';
import 'root_gate.dart';

/// Settings: who you are, two preferences, and the app housekeeping.
///
/// The glass-effect controls are gone with the glass itself; what is left is
/// the pair of switches that actually change how the app behaves offline and
/// on paper.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _signingOut = false;

  Future<void> _diagnostics() async {
    final report = await LocalDiagnostics.report();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Local diagnostics'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Only error types, app code locations, build and platform are '
                'stored. No messages, account details or attachments. Nothing '
                'is sent automatically.',
              ),
              const SizedBox(height: 16),
              SelectableText(report, style: const TextStyle(fontSize: 11)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await LocalDiagnostics.clear();
              if (dialog.mounted) Navigator.pop(dialog);
            },
            child: const Text('Clear records'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _syncQuestions() async {
    if (!requireOnline(context, 'Syncing the question bank')) return;
    final added = await QuestionSync.refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            added > 0
                ? '$added new questions downloaded.'
                : 'Your question bank is already up to date.',
          ),
        ),
      );
  }

  Future<void> _signOut() async {
    if (_signingOut) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Papers and scans stay on this device. You can sign back in with '
          'the same email.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Stay'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (go != true) return;
    setState(() => _signingOut = true);
    try {
      await AuthService.signOut();
    } catch (_) {
      // A failed sign-out must not trap the teacher inside the workspace.
    }
    if (!mounted) return;
    RootGate.restart(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter - 8,
              ),
              child: TdTopBar(
                title: 'Settings',
                onBack: () => Navigator.of(context).maybePop(),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.gutter,
                  4,
                  AppSpacing.gutter,
                  28,
                ),
                children: [
                  _profileCard(),
                  const SizedBox(height: 20),
                  const TdSectionHeading('Preferences'),
                  _preferences(),
                  const SizedBox(height: 20),
                  const TdSectionHeading('App'),
                  _appCard(),
                  const SizedBox(height: 14),
                  _signOutCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _profileCard() {
    final name = AuthService.displayName.trim();
    final label = name.isEmpty ? 'Teacher' : name;
    final email = AuthService.email ?? 'Signed in on this device';
    return TdCard(
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const ProfileScreen()),
      ),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          TdAvatar(size: 52, initials: _initials(label)),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.8,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const TdIcon(
                      PhosphorIconsRegular.pencilSimple,
                      size: 12,
                      color: AppColors.emerald,
                    ),
                    const SizedBox(width: 4),
                    const Text(
                      'Edit Profile',
                      style: TextStyle(
                        fontSize: 11.8,
                        fontWeight: FontWeight.w600,
                        color: AppColors.emerald,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _initials(String name) {
    final parts = name
        .split(RegExp(r'\s+'))
        .where((part) => part.trim().isNotEmpty)
        .toList();
    if (parts.isEmpty) return '';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }

  Widget _preferences() {
    return TdCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: AppSettings.offlineMode,
            builder: (context, offline, _) => Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Offline Mode',
                          style: TextStyle(
                            fontSize: 13.8,
                            fontWeight: FontWeight.w500,
                            color: AppColors.text,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Skip background updates and syncing while you '
                          'teach.',
                          style: TextStyle(
                            fontSize: 11.4,
                            height: 1.35,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: offline,
                    onChanged: AppSettings.setOfflineMode,
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1, thickness: 1, color: AppColors.hairline),
          ValueListenableBuilder<String>(
            valueListenable: AppSettings.sheetLanguage,
            builder: (context, language, _) => Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Language',
                      style: TextStyle(
                        fontSize: 13.8,
                        fontWeight: FontWeight.w500,
                        color: AppColors.text,
                      ),
                    ),
                  ),
                  TdSegmented(
                    labels: const ['English', 'Bangla'],
                    index: language == 'en' ? 0 : 1,
                    expanded: false,
                    onChanged: (i) =>
                        AppSettings.setSheetLanguage(i == 0 ? 'en' : 'bn'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _appCard() {
    return TdCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          TdListRow(
            icon: PhosphorIconsRegular.arrowsClockwise,
            title: 'Sync question bank',
            onTap: _syncQuestions,
          ),
          const Divider(height: 1, thickness: 1, color: AppColors.hairline),
          TdListRow(
            icon: PhosphorIconsRegular.downloadSimple,
            title: 'Check for updates',
            subtitle: 'Version $kAppVersion',
            onTap: () => AppUpdateDialogs.checkNow(context),
          ),
          const Divider(height: 1, thickness: 1, color: AppColors.hairline),
          TdListRow(
            icon: PhosphorIconsRegular.shield,
            title: 'Local diagnostics',
            subtitle: 'On this device only',
            onTap: _diagnostics,
          ),
          const Divider(height: 1, thickness: 1, color: AppColors.hairline),
          TdListRow(
            icon: PhosphorIconsRegular.info,
            title: 'App version',
            trailing: Text(
              'v$kAppVersion',
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            chevron: false,
          ),
        ],
      ),
    );
  }

  Widget _signOutCard() {
    return TdCard(
      onTap: _signingOut ? null : _signOut,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Sign Out',
              style: TextStyle(
                fontSize: 13.8,
                fontWeight: FontWeight.w500,
                color: AppColors.danger,
              ),
            ),
          ),
          const TdIcon(
            PhosphorIconsRegular.signOut,
            size: 17,
            color: AppColors.danger,
          ),
        ],
      ),
    );
  }
}
