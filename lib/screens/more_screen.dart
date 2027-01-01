import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/subscription_entitlement.dart';
import '../services/auth_service.dart';
import '../services/subscription_guard.dart';
import '../services/subscription_state.dart';
import '../theme/design_tokens.dart';
import '../widgets/td_ui.dart';
import 'ai_tools_screen.dart';
import 'blank_omr_sheet_screen.dart';
import 'omr_roster_sheet.dart';
import 'settings_screen.dart';
import 'subscription_screen.dart';

/// The More tab: the drawer that used to be a grid of tiles on Home.
///
/// Tools first, account second, and the plan state visible as one quiet pill —
/// a teacher should never have to hunt for Settings again.
class MoreTabScreen extends StatefulWidget {
  final bool embedded;

  const MoreTabScreen({super.key, this.embedded = true});

  @override
  State<MoreTabScreen> createState() => _MoreTabScreenState();
}

class _MoreTabScreenState extends State<MoreTabScreen> {
  @override
  void initState() {
    super.initState();
    SubscriptionState.instance.addListener(_changed);
  }

  @override
  void dispose() {
    SubscriptionState.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _open(Widget screen) => Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => screen),
      );

  Future<void> _aiAssistant() async {
    if (await SubscriptionGuard.require(context, PremiumFeature.aiAssistant)) {
      if (!mounted) return;
      await _open(const AiToolsScreen());
    }
  }

  Future<void> _rosters() async {
    await showOmRosterEditor(context);
  }

  Future<void> _help() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Help and Support',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Tell us what went wrong — the paper, the scan, the plan — and '
                'we will answer on the same number the app has always used.',
                style: TextStyle(
                  fontSize: 12.6,
                  height: 1.5,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 14),
              TdCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    const TdIcon(
                      PhosphorIconsRegular.headset,
                      size: 18,
                      color: AppColors.emerald,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            SubscriptionScreen.hotline,
                            style: TextStyle(
                              fontSize: 13.6,
                              fontWeight: FontWeight.w600,
                              color: AppColors.text,
                            ),
                          ),
                          Text(
                            AuthService.email ?? 'support@tutorsdesk.app',
                            style: const TextStyle(
                              fontSize: 11.6,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TdIconButton(
                      icon: PhosphorIconsRegular.copy,
                      tooltip: 'Copy the hotline',
                      onTap: () async {
                        await Clipboard.setData(
                          const ClipboardData(
                            text: SubscriptionScreen.hotline,
                          ),
                        );
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                      },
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

  @override
  Widget build(BuildContext context) {
    final content = ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        8,
        AppSpacing.gutter,
        28,
      ),
      children: [
        const Text('More', style: AppTypography.display),
        const SizedBox(height: 6),
        _identity(),
        const SizedBox(height: 20),
        TdGroupCard(
          title: 'Tools',
          children: [
            TdListRow(
              icon: PhosphorIconsRegular.sparkle,
              title: 'AI Assistant',
              onTap: _aiAssistant,
            ),
            TdListRow(
              icon: PhosphorIconsRegular.usersThree,
              title: 'Batch Rosters',
              onTap: _rosters,
            ),
            TdListRow(
              icon: PhosphorIconsRegular.fileText,
              title: 'Blank OMR Sheet',
              onTap: () => _open(const BlankOmrSheetScreen()),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TdGroupCard(
          title: 'Account & App',
          children: [
            TdListRow(
              icon: PhosphorIconsRegular.wallet,
              title: 'Plan and Billing',
              trailing: _planPill(),
              onTap: () => _open(const SubscriptionScreen()),
            ),
            TdListRow(
              icon: PhosphorIconsRegular.gear,
              title: 'Settings',
              onTap: () => _open(const SettingsScreen()),
            ),
            TdListRow(
              icon: PhosphorIconsRegular.question,
              title: 'Help and Support',
              onTap: _help,
            ),
          ],
        ),
      ],
    );

    if (!widget.embedded) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        body: SafeArea(child: content),
      );
    }
    return content;
  }

  Widget? _planPill() {
    final entitlement = SubscriptionState.instance.entitlement;
    if (!entitlement.isPaid) return null;
    return TdInlinePill(entitlement.plan.displayName, tone: TdTone.emerald);
  }

  Widget _identity() {
    final name = AuthService.displayName.trim();
    final label = name.isEmpty ? 'Teacher' : name;
    return Row(
      children: [
        TdAvatar(size: 24, initials: _initials(label)),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            '$label · Teacher',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.2, color: AppColors.muted),
          ),
        ),
      ],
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
}
