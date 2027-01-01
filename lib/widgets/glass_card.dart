import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../theme/app_theme.dart';
import '../theme/design_tokens.dart';
import 'animations.dart';
import 'motion_policy.dart';
import 'app_icon.dart';

/// The shared card surface for the calm classroom theme.
///
/// The name is historical: this used to be a frosted-glass sheet. It is now a
/// plain white card — one hairline rim, a 16px radius and a shadow you have to
/// look for. Keeping the class name means every screen that already uses it
/// inherits the calm surface without a rewrite.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final Color? tint;
  final bool highlighted;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.margin,
    this.radius = AppRadii.card,
    this.tint,
    this.highlighted = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rim = highlighted ? AppColors.emerald : AppColors.hairline;
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: tint ?? AppColors.surface,
        border: Border.all(color: rim, width: highlighted ? 1.2 : 1),
        boxShadow: AppShadows.card,
      ),
      child: AnimatedContainer(
        duration: MotionPolicy.duration(context, 200),
        curve: Curves.easeOut,
        padding: padding,
        child: child,
      ),
    );

    final wrapped = Padding(
      padding: margin ?? EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: onTap == null
            ? surface
            : Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onTap,
                  child: surface,
                ),
              ),
      ),
    );
    return RepaintBoundary(child: wrapped);
  }
}

/// Section heading for grouped lists — a quiet label above a card.
class SectionTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Object? icon;

  const SectionTitle({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 2, 2, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                AppIcon(icon!, size: 16, color: AppColors.muted),
                const SizedBox(width: 7),
              ],
              Flexible(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                    letterSpacing: .1,
                  ),
                ),
              ),
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 3),
            Text(
              subtitle!,
              style: const TextStyle(
                fontSize: 12.2,
                height: 1.45,
                color: AppColors.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Small rounded status pill (PRO / DEMO / counts / hints).
class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final Object? icon;

  const StatusPill({
    super.key,
    required this.label,
    this.color = AppTheme.primary,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(.10),
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: color.withOpacity(.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            AppIcon(icon!, size: 12, color: color),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11.4,
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Inline feedback banner (success / error / info).
class InfoBanner extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;

  const InfoBanner({
    super.key,
    required this.text,
    required this.color,
    this.icon = PhosphorIcons.info,
  });

  factory InfoBanner.success(String text) => InfoBanner(
        text: text,
        color: AppTheme.success,
        icon: PhosphorIcons.checkCircle,
      );

  factory InfoBanner.error(String text) => InfoBanner(
        text: text,
        color: AppTheme.danger,
        icon: PhosphorIcons.warningCircle,
      );

  @override
  Widget build(BuildContext context) {
    return FadeSlideIn(
      offset: const Offset(0, 8),
      duration: MotionPolicy.duration(context, 280),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: color.withOpacity(.07),
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(color: color.withOpacity(.24)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon(icon, size: 17, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(fontSize: 12.8, height: 1.5, color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen friendly empty / hint state.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
  });

  @override
  Widget build(BuildContext context) {
    return FadeSlideIn(
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 30),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.mint,
              ),
              child: AppIcon(icon, size: 30, color: AppColors.emerald),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.6,
                  height: 1.5,
                  color: AppColors.muted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Non-blocking busy indicator used while papers/PDFs are generated.
class BusyIndicator extends StatelessWidget {
  final String message;
  const BusyIndicator({super.key, this.message = 'Working...'});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 34),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: AppColors.emerald,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                height: 1.5,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
