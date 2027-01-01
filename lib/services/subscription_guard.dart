import 'dart:async';

import 'package:flutter/material.dart';

import '../models/plan_tier.dart';
import '../models/subscription_entitlement.dart';
import '../repositories/subscription_repository.dart';
import 'auth_service.dart';
import 'subscription_state.dart';

/// Centralized UI gate. The route should remain discoverable, but every
/// action still calls the same entitlement check before doing work.
class SubscriptionGuard {
  static Future<bool> require(
    BuildContext context,
    PremiumFeature feature, {
    String? title,
  }) async {
    final state = SubscriptionState.instance;
    if (!state.initialized) {
      // Load the safe cached entitlement first so a Free user gets the lock
      // explanation immediately rather than waiting on a network round trip.
      await state.initialize(refresh: false);
    }
    // The entitlement load above may have taken a frame; a screen popped while
    // it ran must not have a sheet pushed onto its dead context.
    if (!context.mounted) return false;
    if (!state.canUse(feature)) {
      final reason = state.reasonFor(feature);
      if (AuthService.isLoggedIn) unawaited(state.refresh());
      await _showUpgrade(context, reason, title);
      return false;
    }
    // A cached paid entitlement is still expiry-checked by the view model.
    // Allow the already-authorized tap immediately, then reconcile the server
    // state in the background so the overlay never feels delayed.
    if (AuthService.isLoggedIn) unawaited(state.refresh());
    return true;
  }

  static Future<void> _showUpgrade(
    BuildContext context,
    UpgradeReason? reason,
    String? title,
  ) async {
    final message = switch (reason) {
      UpgradeReason.aiDailyLimit =>
        'Daily AI limit reached. Resets at midnight.',
      UpgradeReason.aiAssistant =>
        'AI Assistant requires an active Pro or Professional plan.',
      UpgradeReason.omrScanner => 'OMR Scanner is available on Professional.',
      UpgradeReason.watermark => 'Upgrade to remove the PDF watermark.',
      UpgradeReason.paperEditor =>
        'The Question Paper Editor is available on the Professional plan.',
      UpgradeReason.subjectLimit =>
        'Your current plan has reached its subject limit.',
      null => 'This feature is not available on your current plan.',
    };
    if (context.mounted) {
      // Live tiers, fetched per open so a price change in the server table
      // shows up without an app update. Failure simply hides the list.
      final tiers = SubscriptionRepository().fetchPlanTiers();
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title ?? 'Upgrade required'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message),
                FutureBuilder<List<PlanTier>>(
                  future: tiers,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.only(top: 14),
                        child: LinearProgressIndicator(minHeight: 2),
                      );
                    }
                    final list = snapshot.data ?? const <PlanTier>[];
                    if (list.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 14),
                        const Text(
                          'Plans',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        for (final t in list)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('${t.name}: ${t.summary}'),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                // Just paid? Refresh the entitlement from the server, then say
                // what changed. The dialog stays closed only after the check.
                await SubscriptionState.instance.refresh();
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (context.mounted) {
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Subscription status checked. Try the feature again.',
                      ),
                    ),
                  );
                }
              },
              child: const Text('Check status'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                Navigator.of(context).pushNamed('/plans');
              },
              child: const Text('Upgrade Plan'),
            ),
          ],
        ),
      );
    }
  }
}
