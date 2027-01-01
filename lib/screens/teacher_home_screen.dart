import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../controllers/paper_controller.dart';
import '../models/paper_draft.dart';
import '../models/subscription_entitlement.dart';
import '../navigation/app_routes.dart';
import '../services/app_settings.dart';
import '../services/app_style.dart';
import '../services/auth_service.dart';
import '../services/paper_library.dart';
import '../services/promotion_service.dart';
import '../services/subscription_guard.dart';
import '../services/subscription_state.dart';
import '../theme/design_tokens.dart';
import '../widgets/td_ui.dart';
import 'omr_scanner_screen.dart';
import 'papers_library_screen.dart';
import 'profile_screen.dart';

/// The Home tab.
///
/// One greeting, two actions, three recent papers. Everything a teacher might
/// build later lives one tap away in Papers or More — this page is only for
/// starting the next class.
class TeacherHomeScreen extends StatefulWidget {
  /// The four-tab shell hosts this screen and draws its own chrome; when the
  /// screen is pushed on its own it keeps a back-less page scaffold.
  final bool embedded;

  /// Lets Home hand the teacher to another tab (Papers) instead of opening a
  /// second copy of the library.
  final ValueChanged<int>? onNavigate;

  const TeacherHomeScreen({
    super.key,
    this.embedded = false,
    this.onNavigate,
  });

  @override
  State<TeacherHomeScreen> createState() => _TeacherHomeScreenState();
}

class _TeacherHomeScreenState extends State<TeacherHomeScreen>
    with WidgetsBindingObserver {
  String? draftTitle;
  int loadGeneration = 0;
  List<PaperEntry> recent = [];
  PromotionFeed promotions = const PromotionFeed();
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    AppStyle.mood.value = WorkspaceMood.home;
    WidgetsBinding.instance.addObserver(this);
    SubscriptionState.instance.addListener(_subscriptionChanged);
    load();
  }

  void _subscriptionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SubscriptionState.instance.removeListener(_subscriptionChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) load();
  }

  Future<void> _refreshByUser() async {
    SubscriptionState.instance.cycleDiagnosticPlan(
      accountEmail: AuthService.email,
    );
    await load();
  }

  Future<void> load() async {
    final generation = ++loadGeneration;
    final subscription = SubscriptionState.instance;
    if (!subscription.initialized) {
      await subscription.initialize(refresh: false);
    }
    unawaited(subscription.refresh());
    String? storedTitle;
    try {
      final prefs = await SharedPreferences.getInstance();
      var raw = prefs.getString(PaperController.scopedDraftKey);
      if (raw == null) {
        raw = prefs.getString(PaperController.draftKey);
        if (raw != null) {
          await prefs.setString(PaperController.scopedDraftKey, raw);
          await prefs.remove(PaperController.draftKey);
        }
      }
      if (raw != null) {
        final snapshot = jsonDecode(raw) as Map<String, dynamic>;
        // A draft becomes a Recent only after an exact composed-paper snapshot
        // exists. Merely choosing a title or counts must not create a recent.
        if (snapshot['version'] == 1 &&
            snapshot['draft'] is Map &&
            snapshot['paper'] is Map) {
          final title = (snapshot['draft']['title'] as String?)?.trim();
          storedTitle =
              title == null || title.isEmpty ? 'Generated paper' : title;
        }
      }
    } catch (_) {
      // A corrupt draft must not hide the saved-paper library.
    }
    // Keep promotions independent from the local paper library. A slow or
    // corrupt paper index must not prevent a newly signed-in account from
    // receiving an active in-app offer popup.
    List<PaperEntry> entries = const [];
    var libraryFailed = false;
    try {
      entries = await PaperLibrary.loadEntries();
    } catch (_) {
      libraryFailed = true;
    }
    PromotionFeed feed = const PromotionFeed();
    if (!AppSettings.offlineMode.value) {
      try {
        feed = await PromotionService.load();
      } catch (_) {
        // Promotions are optional network content; never hide papers for them.
      }
    }
    if (mounted && generation == loadGeneration) {
      setState(() {
        draftTitle = storedTitle;
        recent = entries.take(8).toList();
        promotions = feed;
        loading = false;
        error = libraryFailed
            ? 'Your papers could not be loaded. Pull down to retry.'
            : null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation == loadGeneration) _showOfferPopup(feed);
      });
    }
  }

  Future<void> _showOfferPopup(PromotionFeed feed) async {
    // A promotion may be text-only. Requiring an image here made valid active
    // ads silently disappear even though the database and RLS query succeeded.
    if (feed.ads.isEmpty) return;
    final ad = feed.ads.first;
    final prefs = await SharedPreferences.getInstance();
    // Seen state belongs to the account, not only the physical device: a new
    // tutor signing in on a shared phone must still receive the offer.
    final account = AuthService.userId ?? 'signed_out';
    final safeAccount = account.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final seenKey = 'promotion_ad_seen_${safeAccount}_${ad.id}';
    if (prefs.getBool(seenKey) == true || !mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    await prefs.setBool(seenKey, true);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(ad.title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (ad.imageUrl.startsWith('https://')) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    ad.imageUrl,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    cacheWidth: 1080,
                    errorBuilder: (_, __, ___) => const SizedBox(
                      height: 120,
                      child: Center(
                        child: TdIcon(
                          PhosphorIconsRegular.image,
                          size: 26,
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (ad.body.trim().isNotEmpty)
                Text(ad.body)
              else
                const Text('Open this offer to learn more.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              if (ad.buttonUrl == '/plans' && mounted) {
                Navigator.pushNamed(context, AppRoutes.plans);
              }
            },
            child: Text(ad.buttonText),
          ),
        ],
      ),
    );
  }

  Future<void> create({bool quick = false}) async {
    await Navigator.pushNamed(
      context,
      AppRoutes.createPaper,
      arguments: quick ? const CreatePaperArgs(quickStart: true) : null,
    );
    // The editor can move the workspace tint; coming back to the desk
    // restores the accent for the tab the teacher is actually on.
    AppStyle.mood.value = WorkspaceMood.home;
    if (mounted) await load();
  }

  Future<void> _openScreen(Widget screen) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
    if (mounted) await load();
  }

  Future<void> _openPremium(Widget screen, PremiumFeature feature) async {
    if (!mounted) return;
    if (await SubscriptionGuard.require(context, feature)) {
      if (!mounted) return;
      await _openScreen(screen);
    }
  }

  void _openPapers() {
    final navigate = widget.onNavigate;
    if (navigate != null) {
      navigate(1);
      return;
    }
    _openScreen(const PapersLibraryScreen());
  }

  @override
  Widget build(BuildContext context) {
    final body = RefreshIndicator(
      color: AppColors.emerald,
      backgroundColor: AppColors.surface,
      onRefresh: _refreshByUser,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 760;
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              wide ? 28 : AppSpacing.gutter,
              wide ? 24 : 8,
              wide ? 28 : AppSpacing.gutter,
              28,
            ),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 860),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _greeting(),
                      const SizedBox(height: 22),
                      const TdSectionHeading('Quick Actions'),
                      _quickActions(wide),
                      if (_expiryWarning() case final warning?) ...[
                        const SizedBox(height: 12),
                        warning,
                      ],
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        TdCard(
                          onTap: load,
                          child: Row(
                            children: [
                              const TdIcon(
                                PhosphorIconsRegular.warningCircle,
                                size: 18,
                                color: AppColors.amberInk,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  error!,
                                  style: const TextStyle(
                                    fontSize: 12.6,
                                    color: AppColors.text,
                                  ),
                                ),
                              ),
                              const TdIcon(
                                PhosphorIconsRegular.arrowClockwise,
                                size: 16,
                                color: AppColors.muted,
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      TdSectionHeading(
                        'Recent',
                        trailing: InkWell(
                          onTap: _openPapers,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            child: Text(
                              'See all',
                              style: TextStyle(
                                fontSize: 12.4,
                                fontWeight: FontWeight.w600,
                                color: AppColors.emerald,
                              ),
                            ),
                          ),
                        ),
                      ),
                      _recentList(),
                      ..._promotionBlocks(),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );

    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(child: body),
    );
  }

  // ── header ────────────────────────────────────────────────────────

  Widget _greeting() {
    final name = AuthService.displayName.trim();
    final hour = DateTime.now().hour;
    final salutation = hour < 12
        ? 'Good morning'
        : (hour < 17 ? 'Good afternoon' : 'Good evening');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                salutation,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                name.isEmpty ? 'Teacher' : name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.display,
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  border: Border.all(color: AppColors.hairline),
                ),
                child: const Text(
                  "Tutor's Desk",
                  style: TextStyle(
                    fontSize: 11.2,
                    fontWeight: FontWeight.w500,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (promotions.notifications.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: TdIconButton(
              icon: PhosphorIconsRegular.bellRinging,
              tooltip: 'Notifications',
              onTap: _showNotifications,
            ),
          ),
        TdAvatar(
          size: 42,
          initials: _initials(name),
          onTap: () => _openScreen(const ProfileScreen()),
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

  // ── quick actions ─────────────────────────────────────────────────

  Widget _quickActions(bool wide) {
    final cards = [
      _heroCard(
        title: 'New Paper',
        detail: 'Create exam or test',
        icon: PhosphorIconsRegular.filePlus,
        filled: true,
        onTap: () => create(),
      ),
      _heroCard(
        title: 'Scan OMR',
        detail: 'Instant grading',
        icon: PhosphorIconsRegular.scan,
        filled: false,
        onTap: () => _openPremium(
          const OMrScannerScreen(autoScan: true),
          PremiumFeature.omrScanner,
        ),
      ),
    ];
    if (wide) {
      return Row(
        children: [
          Expanded(child: cards[0]),
          const SizedBox(width: 14),
          Expanded(child: cards[1]),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: cards[0]),
        const SizedBox(width: 12),
        Expanded(child: cards[1]),
      ],
    );
  }

  Widget _heroCard({
    required String title,
    required String detail,
    required IconData icon,
    required bool filled,
    required VoidCallback onTap,
  }) {
    final foreground = filled ? Colors.white : AppColors.emerald;
    return SizedBox(
      height: 108,
      child: Material(
        color: filled ? AppColors.emerald : AppColors.mint,
        borderRadius: BorderRadius.circular(AppRadii.card),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadii.card),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.card),
              border: Border.all(
                color: filled ? AppColors.emerald : AppColors.mintBorder,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TdIcon(icon, size: 22, color: foreground),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: foreground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.6,
                        color: filled
                            ? Colors.white.withOpacity(.82)
                            : AppColors.emeraldMid,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── recent ────────────────────────────────────────────────────────

  Widget _recentList() {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 22),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: AppColors.emerald,
            ),
          ),
        ),
      );
    }
    final tiles = <Widget>[];
    final draft = draftTitle?.trim();
    if (draft != null && draft.isNotEmpty) {
      tiles.add(
        _recentCard(
          title: draft,
          meta: 'Unsaved paper · tap to continue',
          pill: 'Draft',
          onTap: () => create(),
        ),
      );
    }
    for (final entry in recent.take(3)) {
      tiles.add(
        _recentCard(
          title: entry.title.trim().isEmpty ? 'Untitled paper' : entry.title,
          meta: '${_shortDate(entry.createdAt)} · ${entry.kindLabel}',
          pill: entry.subject.trim().isEmpty ? null : entry.subject.trim(),
          onTap: _openPapers,
        ),
      );
    }
    if (tiles.isEmpty) {
      return TdEmptyState(
        icon: PhosphorIconsRegular.files,
        title: 'No papers yet',
        message: 'A paper you create or import shows up here, ready for the '
            'next class.',
        action: SizedBox(
          width: 160,
          child: TdPrimaryButton(
            label: 'Create paper',
            onPressed: () => create(),
          ),
        ),
      );
    }
    return Column(
      children: [
        for (final tile in tiles)
          Padding(padding: const EdgeInsets.only(bottom: 10), child: tile),
      ],
    );
  }

  Widget _recentCard({
    required String title,
    required String meta,
    required VoidCallback onTap,
    String? pill,
  }) {
    return TdCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.cardTitle,
                      ),
                    ),
                    if (pill != null) ...[
                      const SizedBox(width: 8),
                      TdInlinePill(pill),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.6,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const TdIcon(
            PhosphorIconsRegular.caretRight,
            size: 16,
            color: AppColors.muted,
          ),
        ],
      ),
    );
  }

  String _shortDate(DateTime date) {
    final d = date.toLocal();
    return '${d.day.toString().padLeft(2, '0')}/'
        '${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  // ── quiet extras ──────────────────────────────────────────────────

  Widget? _expiryWarning() {
    final entitlement = SubscriptionState.instance.entitlement;
    if (!entitlement.renewalDueSoon()) return null;
    final days = entitlement.renewalDaysRemaining() ?? 0;
    return TdAmberBanner(
      icon: PhosphorIconsRegular.warningCircle,
      text: days == 1
          ? 'Your plan expires within 1 day. Pay the monthly bill to keep '
              'access.'
          : 'Your plan expires within $days days. Pay the monthly bill to '
              'keep access.',
      onTap: () => Navigator.pushNamed(context, AppRoutes.plans),
    );
  }

  List<Widget> _promotionBlocks() {
    final blocks = <Widget>[];
    for (final item in promotions.notifications.take(3)) {
      blocks.add(
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: TdCard(
            onTap: item.actionUrl == '/plans'
                ? () => Navigator.pushNamed(context, AppRoutes.plans)
                : null,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const TdIcon(
                  PhosphorIconsRegular.bellRinging,
                  size: 17,
                  color: AppColors.emerald,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.message,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.8,
                          height: 1.4,
                          color: AppColors.muted,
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
    if (promotions.prizes.isNotEmpty) {
      final prize = promotions.prizes.first;
      blocks.add(
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: TdCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                if (prize.imageUrl.startsWith('https://'))
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      prize.imageUrl,
                      width: 40,
                      height: 40,
                      fit: BoxFit.cover,
                      cacheWidth: 120,
                      cacheHeight: 120,
                      errorBuilder: (_, __, ___) => const TdIcon(
                        PhosphorIconsRegular.trophy,
                        size: 20,
                        color: AppColors.emerald,
                      ),
                    ),
                  )
                else
                  const TdIcon(
                    PhosphorIconsRegular.trophy,
                    size: 20,
                    color: AppColors.emerald,
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        prize.title,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.text,
                        ),
                      ),
                      if ([prize.valueText, prize.description]
                          .any((text) => text.trim().isNotEmpty))
                        Text(
                          [prize.valueText, prize.description]
                              .where((text) => text.trim().isNotEmpty)
                              .join(' · '),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.8,
                            height: 1.4,
                            color: AppColors.muted,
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
    return blocks;
  }

  void _showNotifications() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
          children: [
            const Text(
              'Notifications',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: 10),
            if (promotions.notifications.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'No new notifications',
                    style: TextStyle(color: AppColors.muted),
                  ),
                ),
              )
            else
              ..._promotionBlocks(),
          ],
        ),
      ),
    );
  }
}
