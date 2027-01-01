import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../theme/design_tokens.dart';

/// The calm classroom kit.
///
/// Everything the four tabs and the work screens share lives here: one white
/// card, one emerald button, one amber nudge, one bottom bar. Screens should
/// reach for these instead of inventing a local decoration, which is how a
/// product stays quiet as it grows.
///
/// Icons are Phosphor only — [PhosphorIconsRegular] by default and
/// [PhosphorIconsFill] for the selected tab — so no Material glyph sneaks in.

/// A Phosphor icon that can switch to its filled twin when selected.
class TdIcon extends StatelessWidget {
  final IconData icon;
  final IconData? filledIcon;
  final bool filled;
  final double size;
  final Color? color;

  const TdIcon(
    this.icon, {
    super.key,
    this.filledIcon,
    this.filled = false,
    this.size = 20,
    this.color,
  });

  @override
  Widget build(BuildContext context) => Icon(
        filled ? (filledIcon ?? icon) : icon,
        size: size,
        color: color ?? AppColors.text,
      );
}

/// The white card: hairline rim, 16px radius, whisper shadow.
class TdCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Color? color;
  final bool highlighted;

  /// Rim colour for a card that is not emerald (an amber "needs a look" card).
  /// Defaults to the emerald rim of [highlighted], then the hairline.
  final Color? borderColor;
  final double radius;

  const TdCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.onTap,
    this.color,
    this.highlighted = false,
    this.borderColor,
    this.radius = AppRadii.card,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );
    final content = Padding(padding: padding, child: child);
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          color: color ?? AppColors.surface,
          border: Border.all(
            color: borderColor ??
                (highlighted ? AppColors.emerald : AppColors.hairline),
            width: borderColor != null || highlighted ? 1.2 : 1,
          ),
          boxShadow: AppShadows.card,
        ),
        child: Material(
          color: Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            borderRadius: BorderRadius.circular(radius),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// A quiet section label above a group of cards.
class TdSectionHeading extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const TdSectionHeading(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 2, 2, 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .1,
                  color: AppColors.text,
                ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

/// Small outline pill used for the per-paper actions (`Edit`, `PDF`, …).
class TdPillButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  /// Emerald fill instead of the white outline — for the one commit action on
  /// a card (Save, Apply, Continue).
  final bool filled;

  const TdPillButton({
    super.key,
    required this.label,
    required this.icon,
    this.onTap,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final ink = filled
        ? (enabled ? AppColors.onColor : AppColors.muted)
        : (enabled ? AppColors.text : AppColors.disabled);
    return Material(
      color: filled
          ? (enabled ? AppColors.emerald : AppColors.progressTrack)
          : AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        child: Container(
          height: 27,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(
              color: filled ? Colors.transparent : AppColors.hairline,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TdIcon(icon, size: 13, color: ink),
              const SizedBox(width: 5),
              Text(label, style: AppTypography.pill.copyWith(color: ink)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Filter chip: emerald fill when selected, hairline outline otherwise.
class TdChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const TdChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.emerald : AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(
              color: selected ? AppColors.emerald : AppColors.hairline,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.6,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? Colors.white : AppColors.text,
            ),
          ),
        ),
      ),
    );
  }
}

/// The amber nudge: "Review 3 unclear", "Needs review: Q12 & Q19 missed".
class TdAmberBanner extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final IconData icon;
  final bool showChevron;

  const TdAmberBanner({
    super.key,
    required this.text,
    this.onTap,
    this.icon = PhosphorIconsRegular.warningCircle,
    this.showChevron = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.amberFill,
      borderRadius: BorderRadius.circular(AppRadii.control),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.control),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.control),
            border: Border.all(color: AppColors.amberBorder),
          ),
          child: Row(
            children: [
              TdIcon(icon, size: 17, color: AppColors.amberInk),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  text,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.amberInk,
                  ),
                ),
              ),
              if (showChevron || onTap != null)
                const TdIcon(
                  PhosphorIconsRegular.caretRight,
                  size: 15,
                  color: AppColors.amberInk,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Solid emerald action. The only saturated button on a page.
class TdPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? trailingIcon;
  final IconData? leadingIcon;
  final double height;

  const TdPrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.trailingIcon,
    this.leadingIcon,
    this.height = 46,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return SizedBox(
      height: height,
      child: Material(
        color: enabled ? AppColors.emerald : AppColors.disabled,
        borderRadius: BorderRadius.circular(AppRadii.control),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(AppRadii.control),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (leadingIcon != null) ...[
                  TdIcon(leadingIcon!, size: 17, color: Colors.white),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.button.copyWith(color: Colors.white),
                  ),
                ),
                if (trailingIcon != null) ...[
                  const SizedBox(width: 8),
                  TdIcon(trailingIcon!, size: 17, color: Colors.white),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// White button with a hairline rim — Share, Print, secondary actions.
class TdGhostButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;

  const TdGhostButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.height = 46,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.control),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(AppRadii.control),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  TdIcon(icon!, size: 16, color: AppColors.text),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.button.copyWith(
                      color: AppColors.text,
                      fontSize: 13.6,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One number in a [TdStatStrip].
class TdStat {
  final String value;
  final String label;
  final Color? color;
  final IconData? icon;

  const TdStat(this.value, this.label, {this.color, this.icon});
}

/// The three-across summary card: Graded / Avg Score / Flagged.
class TdStatStrip extends StatelessWidget {
  final List<TdStat> stats;

  const TdStatStrip({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (var i = 0; i < stats.length; i++) {
      if (i > 0) {
        children.add(
          Container(width: 1, height: 34, color: AppColors.hairline),
        );
      }
      children.add(Expanded(child: _cell(stats[i])));
    }
    return TdCard(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      child: Row(children: children),
    );
  }

  Widget _cell(TdStat stat) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (stat.icon != null) ...[
                TdIcon(
                  stat.icon!,
                  size: 15,
                  color: stat.color ?? AppColors.text,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                stat.value,
                style: TextStyle(
                  fontSize: 21,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.3,
                  color: stat.color ?? AppColors.text,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            stat.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.6, color: AppColors.muted),
          ),
        ],
      );
}

/// Segmented control (30Q / 50Q / 100Q, Batch / Auto, English / Bangla).
class TdSegmented extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final bool expanded;

  const TdSegmented({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.expanded = true,
  });

  @override
  Widget build(BuildContext context) {
    final row = Row(
      mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
      children: [
        for (var i = 0; i < labels.length; i++)
          _segment(i, labels[i], i == index),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: AppColors.hairline),
      ),
      child: row,
    );
  }

  Widget _segment(int i, String label, bool selected) {
    final cell = Material(
      color: selected ? AppColors.emerald : Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadii.segment),
      child: InkWell(
        onTap: () => onChanged(i),
        borderRadius: BorderRadius.circular(AppRadii.segment),
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.6,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? Colors.white : AppColors.muted,
            ),
          ),
        ),
      ),
    );
    return expanded ? Expanded(child: cell) : cell;
  }
}

/// Top bar: back chevron, title (+ optional quiet subtitle), trailing actions.
class TdTopBar extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final List<Widget> actions;
  final bool centered;

  const TdTopBar({
    super.key,
    required this.title,
    this.subtitle,
    this.onBack,
    this.actions = const <Widget>[],
    this.centered = false,
  });

  @override
  Widget build(BuildContext context) {
    final heading = Column(
      crossAxisAlignment:
          centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: AppColors.text,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 1),
          Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.6, color: AppColors.muted),
          ),
        ],
      ],
    );

    return SizedBox(
      height: 56,
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: onBack == null
                ? null
                : TdIconButton(
                    icon: PhosphorIconsRegular.caretLeft,
                    onTap: onBack,
                    size: 20,
                  ),
          ),
          if (centered) const Spacer(),
          Expanded(flex: centered ? 6 : 1, child: heading),
          if (centered) const Spacer(),
          ...actions,
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}

/// Square, quiet icon button used in top bars and row trailing slots.
class TdIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final Color? background;
  final Color? color;
  final String? tooltip;

  const TdIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.size = 19,
    this.background,
    this.color,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: background ?? Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadii.control),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.control),
        child: SizedBox(
          width: 40,
          height: 40,
          child: Center(
            child: TdIcon(icon, size: size, color: color ?? AppColors.text),
          ),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

/// One destination of the four-tab shell.
class TdDestination {
  final String label;
  final IconData icon;
  final IconData filledIcon;

  const TdDestination(this.label, this.icon, this.filledIcon);
}

/// Home · Papers · Results · More — the labels never change, not even on the
/// Batches screen or the editor.
const List<TdDestination> kTdDestinations = <TdDestination>[
  TdDestination('Home', PhosphorIconsRegular.house, PhosphorIconsFill.house),
  TdDestination('Papers', PhosphorIconsRegular.files, PhosphorIconsFill.files),
  TdDestination(
    'Results',
    PhosphorIconsRegular.chartLineUp,
    PhosphorIconsFill.chartLineUp,
  ),
  TdDestination(
    'More',
    PhosphorIconsRegular.dotsThreeCircle,
    PhosphorIconsFill.dotsThreeCircle,
  ),
];

/// White bar, hairline top border, emerald indicator above the active tab.
class TdBottomBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;

  const TdBottomBar({super.key, required this.index, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.navBar,
        border: Border(top: BorderSide(color: AppColors.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              for (var i = 0; i < kTdDestinations.length; i++)
                Expanded(child: _item(i)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(int i) {
    final destination = kTdDestinations[i];
    final selected = i == index;
    final color = selected ? AppColors.emerald : AppColors.navInactive;
    return InkWell(
      onTap: () => onTap(i),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 2.5,
            width: selected ? 26 : 0,
            decoration: BoxDecoration(
              color: AppColors.emerald,
              borderRadius: BorderRadius.circular(AppRadii.pill),
            ),
          ),
          const SizedBox(height: 8),
          TdIcon(
            destination.icon,
            filledIcon: destination.filledIcon,
            filled: selected,
            size: 21,
            color: color,
          ),
          const SizedBox(height: 4),
          Text(
            destination.label,
            style: AppTypography.navLabel.copyWith(
              color: color,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// The Windows shell: a slim white rail instead of a bottom bar.
class TdSideRail extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  final Widget? footer;

  const TdSideRail({
    super.key,
    required this.index,
    required this.onTap,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 92,
      decoration: const BoxDecoration(
        color: AppColors.navBar,
        border: Border(right: BorderSide(color: AppColors.hairline)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          children: [
            const SizedBox(height: 18),
            const _RailBrand(),
            const SizedBox(height: 22),
            for (var i = 0; i < kTdDestinations.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                child: _railItem(i),
              ),
            const Spacer(),
            if (footer != null) footer!,
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Widget _railItem(int i) {
    final destination = kTdDestinations[i];
    final selected = i == index;
    return Material(
      color: selected ? AppColors.mint : Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadii.control),
      child: InkWell(
        onTap: () => onTap(i),
        borderRadius: BorderRadius.circular(AppRadii.control),
        child: SizedBox(
          height: 62,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TdIcon(
                destination.icon,
                filledIcon: destination.filledIcon,
                filled: selected,
                size: 22,
                color: selected ? AppColors.emerald : AppColors.navInactive,
              ),
              const SizedBox(height: 5),
              Text(
                destination.label,
                style: AppTypography.navLabel.copyWith(
                  color: selected ? AppColors.emerald : AppColors.navInactive,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailBrand extends StatelessWidget {
  const _RailBrand();

  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 40,
        decoration: const BoxDecoration(
          color: AppColors.emerald,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: const TdIcon(
          PhosphorIconsFill.graduationCap,
          size: 21,
          color: Colors.white,
        ),
      );
}

/// Circular avatar. Falls back to initials on a mint disc.
class TdAvatar extends StatelessWidget {
  final double size;
  final String? imageUrl;
  final String? initials;
  final VoidCallback? onTap;

  const TdAvatar({
    super.key,
    this.size = 38,
    this.imageUrl,
    this.initials,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim() ?? '';
    final label = (initials ?? '').trim();
    final disc = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.mint,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.mintBorder),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: url.startsWith('https://')
          ? Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _fallback(label),
            )
          : _fallback(label),
    );
    if (onTap == null) return disc;
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: disc,
    );
  }

  Widget _fallback(String label) {
    if (label.isEmpty) {
      return TdIcon(
        PhosphorIconsFill.user,
        size: size * .55,
        color: AppColors.emerald,
      );
    }
    return Text(
      label,
      style: TextStyle(
        fontSize: size * .38,
        fontWeight: FontWeight.w700,
        color: AppColors.emerald,
      ),
    );
  }
}

/// Rounded search field used by Papers.
class TdSearchField extends StatelessWidget {
  final TextEditingController? controller;
  final String hint;
  final ValueChanged<String>? onChanged;

  /// Supplied when the screen needs to drop focus itself (tapping outside the
  /// field, or leaving the tab).
  final FocusNode? focusNode;

  const TdSearchField({
    super.key,
    this.controller,
    this.hint = 'Search…',
    this.onChanged,
    this.focusNode,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          const SizedBox(width: 12),
          const TdIcon(
            PhosphorIconsRegular.magnifyingGlass,
            size: 17,
            color: AppColors.muted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              textInputAction: TextInputAction.search,
              onChanged: onChanged,
              style: const TextStyle(fontSize: 13.4, color: AppColors.text),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: const TextStyle(
                  fontSize: 13.4,
                  color: AppColors.muted,
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          const SizedBox(width: 10),
        ],
      ),
    );
  }
}

/// A row inside a grouped card: icon, label, optional trailing bit, chevron.
class TdListRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool chevron;
  final bool showDivider;

  const TdListRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.chevron = true,
    this.showDivider = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            border: showDivider
                ? const Border(top: BorderSide(color: AppColors.hairline))
                : null,
          ),
          child: Row(
            children: [
              TdIcon(icon, size: 18, color: AppColors.text),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.text,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          fontSize: 11.6,
                          height: 1.35,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) trailing!,
              if (trailing != null && chevron) const SizedBox(width: 6),
              if (chevron)
                const TdIcon(
                  PhosphorIconsRegular.caretRight,
                  size: 15,
                  color: AppColors.muted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A card of rows with a quiet heading inside the card.
class TdGroupCard extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const TdGroupCard({super.key, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          const Divider(height: 1, thickness: 1, color: AppColors.hairline),
        );
      }
      rows.add(children[i]);
    }
    return TdCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 10),
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 13.4,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
          ),
          const Divider(height: 1, thickness: 1, color: AppColors.hairline),
          ...rows,
        ],
      ),
    );
  }
}

/// Small tinted pill: emerald for good, amber for "look twice".
enum TdTone { neutral, emerald, amber }

class TdInlinePill extends StatelessWidget {
  final String text;
  final TdTone tone;
  final IconData? icon;

  const TdInlinePill(
    this.text, {
    super.key,
    this.tone = TdTone.neutral,
    this.icon,
  });

  Color get _fill => switch (tone) {
        TdTone.neutral => AppColors.surfaceAlt,
        TdTone.emerald => AppColors.mint,
        TdTone.amber => AppColors.amberFill,
      };

  Color get _ink => switch (tone) {
        TdTone.neutral => AppColors.muted,
        TdTone.emerald => AppColors.emerald,
        TdTone.amber => AppColors.amberInk,
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: icon == null ? 8 : 7,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: _fill,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(
          color:
              tone == TdTone.amber ? AppColors.amberBorder : Colors.transparent,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            TdIcon(icon!, size: 11.5, color: _ink),
            const SizedBox(width: 3),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 11.4,
              fontWeight: FontWeight.w600,
              height: 1.1,
              color: _ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// Empty / hint state for a tab or list.
class TdEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  const TdEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) => TdCard(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(13),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.mint,
              ),
              child: TdIcon(icon, size: 26, color: AppColors.emerald),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14.5,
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
                  fontSize: 12.4,
                  height: 1.5,
                  color: AppColors.muted,
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 14), action!],
          ],
        ),
      );
}

/// Tells a tab whether it is the one on screen inside a shell's IndexedStack.
///
/// An IndexedStack keeps every tab alive, so a tab cannot use initState to
/// know it was shown again. Watching this scope lets it refresh on the
/// visible transition instead of polling or rebuilding the whole page.
class TdTabScope extends InheritedWidget {
  final bool visible;

  const TdTabScope({super.key, required this.visible, required super.child});

  /// Null when the tab is not inside a shell (a pushed route, a test).
  static bool? isVisible(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TdTabScope>()?.visible;

  @override
  bool updateShouldNotify(TdTabScope oldWidget) =>
      oldWidget.visible != visible;
}
