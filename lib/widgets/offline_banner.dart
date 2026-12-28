import 'dart:async';

import 'package:flutter/material.dart';

import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../services/connectivity_service.dart';
import 'app_icon.dart';

/// The banner is built above the app Navigator by MaterialApp.builder. Use a
/// key for the actual Navigator so app-level dialogs can be pushed from
/// outside the widget tree.
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// Shows a non-blocking strip at the top while the device is offline. The
/// bundled question bank, PDF export and OMR scanning keep working, so the
/// app never blocks on launch. Online-only actions call [requireOnline].
class ConnectivityBanner extends StatefulWidget {
  final Widget child;
  const ConnectivityBanner({super.key, required this.child});

  @override
  State<ConnectivityBanner> createState() => _ConnectivityBannerState();
}

class _ConnectivityBannerState extends State<ConnectivityBanner> {
  bool _offline = false;
  StreamSubscription<bool>? _sub;

  @override
  void initState() {
    super.initState();
    _offline = !ConnectivityService.instance.isOnline;
    // Subscribe before the first check so an offline result cannot be missed.
    _sub = ConnectivityService.instance.changes.listen(_onConnectivity);
    ConnectivityService.instance.start();
    // The first real check lands asynchronously — sync up when it does.
    ConnectivityService.instance.refresh().then(_onConnectivity);
  }

  void _onConnectivity(bool online) {
    if (!mounted) return;
    final next = !online;
    if (next != _offline) setState(() => _offline = next);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_offline)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1B1F2A),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        AppIcon(
                          PhosphorIcons.cloudSlash,
                          size: 18,
                          color: Colors.white70,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Offline. Papers, PDFs and OMR scanning still work. '
                            'Sign-in, sync, payments and AI need internet.',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Call before an online-only action (sign-in, sync, payment, AI). Returns
/// true when online. When offline it explains the problem in a short message
/// and returns false, so the app itself never blocks.
bool requireOnline(BuildContext context, String action) {
  if (ConnectivityService.instance.isOnline) return true;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(
          '$action needs an internet connection. Try again when you are online.'),
    ),
  );
  return false;
}
