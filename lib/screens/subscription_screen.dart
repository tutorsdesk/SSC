import 'dart:async';

import 'package:flutter/material.dart';
import '../widgets/offline_banner.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/subscription_entitlement.dart';
import '../services/app_style.dart';
import '../services/auth_service.dart';
import '../services/rupantor_pay_service.dart';
import '../services/subscription_state.dart';
import '../theme/design_tokens.dart';
import '../widgets/problem_dialog.dart';
import '../widgets/td_ui.dart';

class _PlanFeature {
  final IconData icon;
  final String title;
  final String detail;
  final bool included;

  const _PlanFeature({
    required this.icon,
    required this.title,
    required this.detail,
    this.included = true,
  });
}

/// Subscription screen.
///  • Free tutors: plan-specific features and the secure checkout flow
///    (tap a plan → complete checkout → that plan activates after verification).
///  • Paid tutors: a confirmation showing the capabilities of the active plan.
class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key});

  /// ⚠️ Set your own contact details here.
  static const String hotline = '01715041725';

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen>
    with WidgetsBindingObserver {
  bool _hasPaidPlan = false;
  bool _showPlanPicker = false;
  bool _loading = true;

  final RupantorPayService _payments = RupantorPayService();
  List<RupantorPlan> _plans = const [];
  RupantorPlan? _plan;
  bool _buying = false;
  Timer? _poll;
  String? _waitingTrx;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppStyle.load();
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      SubscriptionState.instance.refresh().then((_) {
        if (mounted) {
          setState(
            () => _hasPaidPlan = SubscriptionState.instance.entitlement.isPaid,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final state = SubscriptionState.instance;
    await state.initialize(refresh: false);
    if (!mounted) return;

    // Render from verified cache immediately. Pricing/network reconciliation
    // must never delay the first useful plan-screen frame.
    final initialPlans = _plans.isEmpty ? RupantorPlan.fallbackPlans : _plans;
    setState(() {
      _hasPaidPlan = state.entitlement.isPaid && !state.isExpired;
      _plans = initialPlans;
      _plan ??= initialPlans.first;
      _loading = false;
    });
    unawaited(state.refresh());

    // Reconcile authoritative plan rows after the screen is interactive. The
    // promotion feed is intentionally not fetched here; it is unrelated to
    // pricing and already has its own home-screen lifecycle.
    final plans = await _payments.plans().catchError((_) => initialPlans);
    if (!mounted) return;
    setState(() {
      _hasPaidPlan = state.entitlement.isPaid && !state.isExpired;
      _plans = plans;
      if (_plan == null || !plans.any((plan) => plan.id == _plan!.id)) {
        _plan = plans.isEmpty ? null : plans.first;
      }
    });
  }

  Future<void> _problem(String title, String message, {String? detail}) =>
      showProblemDialog(
        context,
        title: title,
        message: message,
        detail: detail,
      );

  // ── Secure checkout flow ────────────────────────────────────────────────

  void _openPlanPicker() {
    final current = SubscriptionState.instance.entitlement.plan;
    final alternatives = _plans.where((plan) => plan.plan != current).toList();
    setState(() {
      _showPlanPicker = true;
      _plan = alternatives.isEmpty ? null : alternatives.first;
    });
  }

  Future<void> _renewCurrentPlan() async {
    final current = SubscriptionState.instance.entitlement.plan;
    final matching = _plans.where((plan) => plan.plan == current);
    if (matching.isEmpty) {
      await _problem(
        'Plan temporarily unavailable',
        'Your current plan could not be loaded. Check your connection and try again.',
      );
      return;
    }
    setState(() => _plan = matching.first);
    await _buy();
  }

  Future<void> _buy() async {
    final plan = _plan;
    if (_buying || plan == null) return;
    if (!requireOnline(context, 'Payment')) return;
    if (!AuthService.isLoggedIn) {
      await _problem(
        'Sign in first',
        "Subscriptions are linked to your Tutor's Desk account. Sign in before paying",
      );
      return;
    }
    setState(() {
      _buying = true;
      _waitingTrx = null;
    });
    try {
      final payment = await _payments.initiate(plan: plan.plan);
      if (!mounted) return;
      final opened = await RupantorPayService.openCheckout(payment.checkoutUrl);
      if (!mounted) return;
      if (!opened) {
        await _problem(
          'Could not open secure checkout',
          'The payment page could not be opened. Check your browser and try again.',
        );
        return;
      }
      _showWaiting(payment.orderId);
    } on RupantorPayError catch (e) {
      if (mounted) await _problem('Payment could not be started', e.message);
    } catch (e) {
      if (mounted) {
        await _problem(
          'Payment could not be started',
          'Something went wrong talking to the payment server.',
          detail: '$e',
        );
      }
    } finally {
      if (mounted) setState(() => _buying = false);
    }
  }

  /// Non-dismissible "paying" dialog with an automatic check every 4 s.
  void _showWaiting(String trxId) {
    _waitingTrx = trxId;
    int attempts = 0;
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) async {
      attempts++;
      if (!mounted) return;
      try {
        final status = await _payments.verify(trxId);
        if (!mounted) return;
        if (status == 'active') {
          _poll?.cancel();
          Navigator.of(context).pop(); // close the waiting dialog
          await _activate();
          return;
        }
        if (status == 'failed') {
          _poll?.cancel();
          Navigator.of(context).pop();
          await _problem(
            'This payment failed',
            'The payment provider rejected this payment — no money left your account. '
                'You can try again straight away.',
          );
          return;
        }
        if (attempts >= 30) {
          _poll?.cancel();
          Navigator.of(context).pop();
          await _problem(
            'Payment not detected yet',
            'The payment provider has not confirmed the money yet. It can take a little '
                'while — tap "Check again" any time, or contact support if '
                'it still does not activate.',
          );
        }
      } on RupantorPayError {
        // Network blip while polling — just wait for the next tick.
      }
    });
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Waiting for payment confirmation…'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Complete the secure checkout, then come back here — the app activates your plan after verification.',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Payment reference: $trxId',
                style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () {
                _poll?.cancel();
                Navigator.pop(c);
                _manualCheck(trxId);
              },
              child: const Text('Check now'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _manualCheck(String trxId) async {
    setState(() => _buying = true);
    try {
      final status = await _payments.verify(trxId);
      if (!mounted) return;
      if (status == 'active') {
        await _activate();
      } else if (status == 'failed') {
        await _problem(
          'This payment failed',
          'The payment provider rejected this payment — no money left your account.',
        );
      } else {
        await _problem(
          'Still waiting',
          'The payment provider has not confirmed the payment yet. Try again in a minute, '
              'or contact support with the payment reference.',
        );
      }
    } on RupantorPayError catch (e) {
      if (mounted) await _problem('Could not check the payment', e.message);
    } finally {
      if (mounted) setState(() => _buying = false);
    }
  }

  Future<void> _activate() async {
    if (!mounted) return;
    await SubscriptionState.instance.refreshAfterPayment();
    if (mounted) {
      setState(() {
        _hasPaidPlan = SubscriptionState.instance.entitlement.isPaid;
        _showPlanPicker = false;
      });
    }
    await _load();
    if (!mounted) return;
    final planName = SubscriptionState.instance.entitlement.plan.displayName;
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('🎉 $planName is active!'),
        content: const Text(
          'Thank you for supporting Tutor\'s Desk.\n\n'
          'Your verified subscription is now active. Premium features '
          'will refresh without restarting the app.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Great!'),
          ),
        ],
      ),
    );
  }

  RupantorPlan _displayPlan(SubscriptionEntitlement entitlement) {
    return RupantorPlan(
      plan: entitlement.plan,
      priceBdt: 0,
      durationDays: 0,
      subjectLimit: entitlement.subjectLimit,
      monthlyPaperLimit: entitlement.monthlyPaperLimit,
      noWatermark: entitlement.noWatermark,
      aiAssistant: entitlement.aiAssistant,
      aiDailyLimit: entitlement.aiDailyLimit,
      omrScanner: entitlement.omrScanner,
      label: entitlement.plan.displayName,
    );
  }

  List<_PlanFeature> _featuresFor(RupantorPlan plan) {
    final subjectText = plan.subjectLimit == null
        ? 'Unlimited subject selection'
        : 'Up to ${plan.subjectLimit} selected subjects';
    final paperText = plan.monthlyPaperLimit == null
        ? 'Unlimited papers'
        : '${plan.monthlyPaperLimit} papers per Asia/Dhaka month';
    return [
      _PlanFeature(
        icon: PhosphorIcons.fileText,
        title: 'Paper creation',
        detail: '$paperText • $subjectText',
      ),
      _PlanFeature(
        icon: PhosphorIcons.filePdf,
        title: 'PDF export & printing',
        detail: plan.noWatermark
            ? 'Clean papers with no watermark'
            : 'Available with the Tutor\'s Desk watermark',
      ),
      _PlanFeature(
        icon: PhosphorIcons.rocketLaunch,
        title: 'AI Assistant',
        detail: plan.aiAssistant
            ? '${plan.aiDailyLimit} requests per Asia/Dhaka day'
            : 'Not included in this plan',
        included: plan.aiAssistant && plan.aiDailyLimit > 0,
      ),
      _PlanFeature(
        icon: PhosphorIcons.scan,
        title: 'OMR Scanner',
        detail: plan.omrScanner
            ? 'Scan and process answer sheets'
            : 'Included with Professional only',
        included: plan.omrScanner,
      ),
    ];
  }

  String _planSummary(RupantorPlan plan) {
    final subjects = plan.subjectLimit == null
        ? 'Unlimited subjects'
        : '${plan.subjectLimit} subjects';
    final papers = plan.monthlyPaperLimit == null
        ? 'unlimited papers'
        : '${plan.monthlyPaperLimit} papers/month';
    final watermark = plan.noWatermark ? 'no watermark' : 'watermark on';
    final ai = plan.aiAssistant ? '${plan.aiDailyLimit} AI/day' : 'no AI';
    final omr = plan.omrScanner ? 'OMR' : 'no OMR';
    return '$papers • $subjects • $watermark • $ai • $omr';
  }

  // ── UI ───────────────────────────────────────────────────────────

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
                title: 'Plan & Billing',
                onBack: () => Navigator.of(context).maybePop(),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.emerald,
                      ),
                    )
                  : (_hasPaidPlan && !_showPlanPicker
                      ? _proBody()
                      : _buyBody()),
            ),
          ],
        ),
      ),
    );
  }

  // ══ Paid plan ═══════════════════════════════════════════════════
  Widget _proBody() {
    final entitlement = SubscriptionState.instance.entitlement;
    final activePlan = _displayPlan(entitlement);
    final features = _featuresFor(activePlan);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        4,
        AppSpacing.gutter,
        28,
      ),
      children: [
        TdCard(
          highlighted: true,
          color: AppColors.mint,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Current Plan',
                      style: TextStyle(
                        fontSize: 13.6,
                        fontWeight: FontWeight.w600,
                        color: AppColors.text,
                      ),
                    ),
                  ),
                  TdInlinePill(
                    '${activePlan.label} Active',
                    tone: TdTone.emerald,
                    icon: PhosphorIconsRegular.sealCheck,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _priceText(activePlan),
                style: const TextStyle(
                  fontSize: 22,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.3,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                _renewalLine(entitlement),
                style: const TextStyle(
                  fontSize: 11.8,
                  color: AppColors.muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const TdSectionHeading('What this plan includes'),
        TdCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: [
              for (final feature in features)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TdIcon(
                        feature.included
                            ? feature.icon
                            : PhosphorIconsRegular.lock,
                        size: 16,
                        color: feature.included
                            ? AppColors.emerald
                            : AppColors.muted,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              feature.title,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.text,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              feature.detail,
                              style: const TextStyle(
                                fontSize: 11.4,
                                height: 1.35,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        TdPrimaryButton(
          label: _buying ? 'Starting secure checkout…' : 'Manage Plan',
          onPressed: _buying ? null : _renewCurrentPlan,
        ),
        const SizedBox(height: 10),
        TdGhostButton(
          label: 'Change plan',
          onPressed: _buying ? null : _openPlanPicker,
        ),
      ],
    );
  }

  // ══ Choosing a plan ═════════════════════════════════════════════
  Widget _buyBody() {
    final currentPlan = SubscriptionState.instance.entitlement.plan;
    // An active plan is renewed through the monthly-payment action, so the
    // change-plan list only presents genuine alternatives. Once it expires,
    // the effective plan is Free and every plan is offered again.
    final visiblePlans = _hasPaidPlan
        ? _plans.where((plan) => plan.plan != currentPlan).toList()
        : _plans;
    final selected = _plan;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        4,
        AppSpacing.gutter,
        28,
      ),
      children: [
        TdCard(
          highlighted: true,
          color: AppColors.mint,
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const TdIcon(
                PhosphorIconsRegular.crown,
                size: 20,
                color: AppColors.emerald,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _hasPaidPlan
                          ? 'Choose a new plan'
                          : "Choose a Tutor's Desk plan",
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    const Text(
                      'Prices below are read live from the plan table; the '
                      'charge is in BDT.',
                      style: TextStyle(
                        fontSize: 11.6,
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
        const SizedBox(height: 18),
        const TdSectionHeading('Available Plans'),
        if (_plans.isEmpty)
          const TdCard(
            child: Text(
              'Plans could not be loaded. Check your connection and try again.',
              style: TextStyle(fontSize: 12.6, color: AppColors.muted),
            ),
          )
        else
          for (final plan in visiblePlans) _planCard(plan),
        const SizedBox(height: 6),
        const Text(
          'Secure checkout · the plan activates once the payment is verified.',
          style: TextStyle(fontSize: 11.4, color: AppColors.muted),
        ),
        const SizedBox(height: 12),
        TdPrimaryButton(
          label:
              _buying ? 'Starting secure checkout…' : 'Continue to payment',
          onPressed: (_buying || selected == null) ? null : _buy,
        ),
      ],
    );
  }

  Widget _planCard(RupantorPlan plan) {
    final current = _hasPaidPlan &&
        SubscriptionState.instance.entitlement.plan == plan.plan;
    final selected = _plan?.id == plan.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TdCard(
        onTap: _buying ? null : () => setState(() => _plan = plan),
        highlighted: selected || current,
        color: selected || current ? AppColors.mint : null,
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
                          plan.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                      if (current) ...[
                        const SizedBox(width: 8),
                        const TdInlinePill('Current', tone: TdTone.emerald),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _planSummary(plan),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.2,
                      height: 1.35,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _priceText(plan),
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  plan.monthlyPaperLimit == null
                      ? 'Unlimited papers'
                      : '${plan.monthlyPaperLimit} papers/month',
                  style: const TextStyle(
                    fontSize: 10.8,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
            if (selected || current) ...[
              const SizedBox(width: 8),
              const TdIcon(
                PhosphorIconsFill.checkCircle,
                size: 18,
                color: AppColors.emerald,
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _priceText(RupantorPlan plan) {
    final monthly = plan.durationDays >= 28 && plan.durationDays <= 31;
    return monthly
        ? '৳${plan.priceBdt} / mo'
        : '৳${plan.priceBdt} / ${plan.durationDays}d';
  }

  String _renewalLine(SubscriptionEntitlement entitlement) {
    final expires = entitlement.expiresAt?.toLocal();
    if (expires == null) return 'Active on this account';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return 'Renews on ${expires.day} ${months[expires.month - 1]} '
        '${expires.year}';
  }
}
