import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../services/app_settings.dart';
import 'app_icon.dart';

/// Visual language used by the supplied home-screen reference: solid white
/// canvas, white cards, black icons, and neutral grey borders.
abstract final class ReferencePalette {
  static const background = Colors.white;
  static const surface = Colors.white;
  static const ink = Color(0xFF050505);
  static const mutedInk = Color(0xFF666666);
  static const border = Color(0xFFD6D6D6);
}

/// Renders either a regular Phosphor icon or a duotone Phosphor icon without
/// switching icon libraries. Reference screens intentionally use black ink.
class ReferenceIcon extends StatelessWidget {
  final Object icon;
  final double size;
  final Color color;
  final Color secondaryColor;
  final double secondaryOpacity;

  const ReferenceIcon(
    this.icon, {
    super.key,
    this.size = 34,
    this.color = ReferencePalette.ink,
    this.secondaryColor = ReferencePalette.mutedInk,
    this.secondaryOpacity = .24,
  });

  @override
  Widget build(BuildContext context) => AppIcon(icon, size: size, color: color);
}

class ReferenceImageIcon extends StatelessWidget {
  final String asset;
  final double size;

  const ReferenceImageIcon(this.asset, {super.key, this.size = 34});

  @override
  Widget build(BuildContext context) => Image.asset(
        asset,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
      );
}

class ReferenceAiMark extends StatelessWidget {
  const ReferenceAiMark({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox(
        width: 64,
        height: 52,
        child: CustomPaint(painter: _ReferenceAiPainter()),
      );
}

class _ReferenceAiPainter extends CustomPainter {
  const _ReferenceAiPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = ReferencePalette.ink
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 7;
    final a = Path()
      ..moveTo(5, size.height - 8)
      ..lineTo(size.width * .42, 6)
      ..lineTo(size.width * .72, size.height - 8);
    canvas.drawPath(a, stroke);
    canvas.drawLine(
      Offset(size.width * .23, size.height * .57),
      Offset(size.width * .56, size.height * .57),
      stroke,
    );
    canvas.drawCircle(
      Offset(size.width * .88, 9),
      4,
      Paint()..color = ReferencePalette.ink,
    );
    canvas.drawLine(
      Offset(size.width * .88, 22),
      Offset(size.width * .88, size.height - 8),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _ReferenceAiPainter oldDelegate) => false;
}

class ReferenceCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double radius;

  const ReferenceCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(18),
    this.radius = 16,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );
    return ValueListenableBuilder<double>(
      valueListenable: AppSettings.glassIntensity,
      builder: (context, intensity, _) {
        // iPhone-style frosted glass: blurred backdrop, translucent white
        // fill, a bright top sheen, a light rim and a soft lift shadow.
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.06 + 0.04 * intensity),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: 14 + 6 * intensity,
                sigmaY: 14 + 6 * intensity,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white.withOpacity(0.92),
                      Colors.white.withOpacity(0.78),
                    ],
                  ),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.9),
                    width: 1.1,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  shape: shape,
                  child: InkWell(
                    onTap: onTap,
                    customBorder: shape,
                    borderRadius: BorderRadius.circular(radius),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(radius),
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.center,
                                  colors: [
                                    Colors.white.withOpacity(0.55),
                                    Colors.white.withOpacity(0),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Padding(padding: padding, child: child),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class ReferenceActionCard extends StatelessWidget {
  static const _iconSize = 40.0;

  final Object icon;
  final String? asset;
  final Widget? customIcon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;
  final bool large;
  final bool multiline;
  final bool locked;

  const ReferenceActionCard({
    super.key,
    required this.icon,
    this.asset,
    this.customIcon,
    required this.label,
    this.subtitle,
    required this.onTap,
    this.large = false,
    this.multiline = false,
    this.locked = false,
  });

  Widget _icon() =>
      customIcon ??
      (asset == null
          ? ReferenceIcon(icon, size: _iconSize)
          : ReferenceImageIcon(asset!, size: _iconSize));

  Widget _lockIcon() => const AppIcon(
        PhosphorIcons.lock,
        size: 18,
        color: ReferencePalette.mutedInk,
      );

  @override
  Widget build(BuildContext context) => ReferenceCard(
        onTap: onTap,
        padding: large
            ? const EdgeInsets.fromLTRB(18, 18, 18, 22)
            : const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
        child: large
            ? Stack(
                children: [
                  Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              label,
                              textAlign: TextAlign.left,
                              style: const TextStyle(
                                color: ReferencePalette.ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                letterSpacing: .45,
                              ),
                            ),
                            if (subtitle != null) ...[
                              const SizedBox(height: 3),
                              Text(
                                subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: ReferencePalette.mutedInk,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      _icon(),
                    ],
                  ),
                  if (locked) Positioned(right: 0, top: 0, child: _lockIcon()),
                ],
              )
            : Row(
                children: [
                  _icon(),
                  const SizedBox(width: 12),
                  Expanded(
                    child: multiline
                        ? Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                label,
                                maxLines: subtitle == null ? 2 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: ReferencePalette.ink,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w400,
                                  letterSpacing: .05,
                                ),
                              ),
                              if (subtitle != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: ReferencePalette.mutedInk,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ],
                          )
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              label,
                              maxLines: 1,
                              style: const TextStyle(
                                color: ReferencePalette.ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w400,
                                letterSpacing: .05,
                              ),
                            ),
                          ),
                  ),
                  if (locked) ...[const SizedBox(width: 12), _lockIcon()],
                ],
              ),
      );
}

class ReferenceBottomBar extends StatelessWidget {
  final VoidCallback onSettings;

  const ReferenceBottomBar({super.key, required this.onSettings});

  Widget _item({
    required Object icon,
    required String label,
    required VoidCallback onTap,
    String? asset,
  }) =>
      Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                asset == null
                    ? ReferenceIcon(icon, size: 30)
                    : ReferenceImageIcon(asset, size: 30),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: const TextStyle(
                    color: ReferencePalette.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        height: 106,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            // Match the upper tab: 200 logical pixels narrower than the
            // former 360-pixel reference width.
            constraints: const BoxConstraints(maxWidth: 160),
            child: Material(
              color: ReferencePalette.surface,
              elevation: 8,
              shadowColor: Colors.black26,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  height: 106,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        _item(
                          icon: PhosphorIcons.house,
                          label: 'Home',
                          onTap: () {},
                        ),
                        _item(
                          icon: PhosphorIcons.gear,
                          label: 'Settings',
                          onTap: onSettings,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Small uppercase label that introduces a dashboard group. Keeps the home
/// screen scannable without introducing a new colour.
class ReferenceSectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const ReferenceSectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: ReferencePalette.mutedInk,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            if (actionLabel != null && onAction != null)
              InkWell(
                onTap: onAction,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  child: Text(
                    actionLabel!,
                    style: const TextStyle(
                      color: ReferencePalette.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

/// Calm placeholder for a list or section that has nothing to show yet.
class ReferenceEmptyState extends StatelessWidget {
  final Object icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const ReferenceEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: const Color(0xFFF2F2F2),
                borderRadius: BorderRadius.circular(18),
              ),
              child: ReferenceIcon(
                icon,
                size: 26,
                color: ReferencePalette.mutedInk,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: ReferencePalette.ink,
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: ReferencePalette.mutedInk,
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  foregroundColor: ReferencePalette.ink,
                  side: const BorderSide(color: ReferencePalette.ink),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                ),
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      );
}

/// Compact plan/status pill. [emphasized] fills it black for the current plan.
class ReferenceStatusChip extends StatelessWidget {
  final String label;
  final bool emphasized;

  const ReferenceStatusChip({
    super.key,
    required this.label,
    this.emphasized = false,
  });

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: emphasized
              ? ReferencePalette.ink
              : const Color(0xFFF2F2F2),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: emphasized ? Colors.white : ReferencePalette.mutedInk,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: .3,
          ),
        ),
      );
}
