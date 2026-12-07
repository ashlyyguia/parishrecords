import 'package:flutter/material.dart';

/// Compact, tappable stat tile for the parishioner dashboard.
///
/// Horizontal layout (icon tile, then number + label + caption) so the
/// card stays short instead of leaving a tall empty gap between the icon
/// and the number. A soft tint of [color] in the corner ties the card to
/// its icon.
class DashboardKpiCard extends StatefulWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  /// Short hint under the label, e.g. "In your household".
  final String? caption;

  const DashboardKpiCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    required this.onTap,
    this.caption,
  });

  /// Card height used by the dashboard grid (and its loading skeleton).
  static const double height = 104;

  @override
  State<DashboardKpiCard> createState() => _DashboardKpiCardState();
}

class _DashboardKpiCardState extends State<DashboardKpiCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final color = widget.color;
    final radius = BorderRadius.circular(16);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(
                color.withValues(alpha: 0.08),
                colorScheme.surface,
              ),
              colorScheme.surface,
            ],
          ),
          border: Border.all(
            color: _hovered
                ? color.withValues(alpha: 0.45)
                : colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
          boxShadow: [
            BoxShadow(
              color: (_hovered ? color : colorScheme.shadow).withValues(
                alpha: _hovered ? 0.14 : 0.04,
              ),
              blurRadius: _hovered ? 16 : 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: radius,
            child: LayoutBuilder(
              builder: (context, box) {
                // Two-up on phones leaves ~160px per card: shrink the icon
                // and drop the arrow so the label still fits.
                final compact = box.maxWidth < 200;
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16),
                  child: Row(
                    children: [
                      Container(
                        width: compact ? 40 : 48,
                        height: compact ? 40 : 48,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          widget.icon,
                          color: color,
                          size: compact ? 22 : 26,
                        ),
                      ),
                      SizedBox(width: compact ? 10 : 14),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.value,
                              style: textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: colorScheme.onSurface,
                                height: 1.1,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.title,
                              style: textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSurface.withValues(
                                  alpha: 0.85,
                                ),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (widget.caption != null)
                              Text(
                                widget.caption!,
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                      if (!compact)
                        AnimatedSlide(
                          duration: const Duration(milliseconds: 160),
                          offset: _hovered ? const Offset(0.2, 0) : Offset.zero,
                          child: Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 14,
                            color: _hovered
                                ? color
                                : colorScheme.onSurfaceVariant.withValues(
                                    alpha: 0.5,
                                  ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
