import 'package:flutter/material.dart';
import '../api_client.dart';
import '../theme.dart';

/// Consistent pill badge for live availability, previews, and booking statuses.
class StatusChip extends StatelessWidget {
  final String label;
  final Color foreground;
  final Color background;
  final IconData? icon;
  final bool dense;

  const StatusChip({
    super.key,
    required this.label,
    required this.foreground,
    required this.background,
    this.icon,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 7 : 9,
        vertical: dense ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 11 : 12, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: dense ? 10 : 11,
              fontWeight: FontWeight.w700,
              color: foreground,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Clean section heading with optional trailing action button.
class SectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: ManipurTheme.ink,
              letterSpacing: -0.2,
            ),
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: ManipurTheme.primaryBlue,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              actionLabel!,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }
}

/// Visually distinct yet cohesive service card for Home and Services screens.
class ServiceCardTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accentColor;
  final Color accentBg;
  final String? badgeLabel;
  final Color? badgeFg;
  final Color? badgeBg;
  final VoidCallback onTap;

  const ServiceCardTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.accentBg,
    this.badgeLabel,
    this.badgeFg,
    this.badgeBg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ManipurTheme.border),
            boxShadow: ManipurTheme.softShadow(),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accentBg,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(icon, color: accentColor, size: 23),
                  ),
                  const Spacer(),
                  if (badgeLabel != null)
                    StatusChip(
                      label: badgeLabel!,
                      foreground: badgeFg ?? accentColor,
                      background: badgeBg ?? accentBg,
                      dense: true,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: ManipurTheme.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: ManipurTheme.muted,
                  height: 1.28,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lightweight pulsing skeleton loader for weak connectivity / initial fetch states.
class ShimmerBox extends StatefulWidget {
  final double? width;
  final double height;
  final double radius;

  const ShimmerBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 12,
  });

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
    _anim = Tween<double>(begin: 0.45, end: 0.95).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _anim,
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: const Color(0xFFE2E8F0),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

/// Skeleton list mimicking white cards during data loading.
class SkeletonCardList extends StatelessWidget {
  final int count;

  const SkeletonCardList({super.key, this.count = 3});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(
        count,
        (i) => Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ManipurTheme.border),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ShimmerBox(width: 40, height: 40, radius: 12),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShimmerBox(width: 140, height: 14, radius: 6),
                        SizedBox(height: 8),
                        ShimmerBox(width: 90, height: 11, radius: 6),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: 14),
              ShimmerBox(height: 12, radius: 6),
              SizedBox(height: 8),
              ShimmerBox(width: 180, height: 12, radius: 6),
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean empty state card with icon, clear copy, and optional primary action.
class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color accentColor;
  final Color accentBg;

  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.accentColor = ManipurTheme.primaryBlue,
    this.accentBg = ManipurTheme.surfaceSoft,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ManipurTheme.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: accentBg,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: accentColor, size: 28),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: ManipurTheme.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: ManipurTheme.muted,
              height: 1.4,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            SizedBox(
              width: 190,
              child: OutlinedButton(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Consistent inline error banner with retry option.
class AppErrorState extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;

  const AppErrorState({
    super.key,
    required this.message,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ManipurTheme.dangerBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: ManipurTheme.danger, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: ManipurTheme.danger,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: ManipurTheme.danger,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: const Size(0, 32),
              ),
              child: const Text('Retry', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
            ),
        ],
      ),
    );
  }
}

/// Elevated white card with clipped transparent Material child so nested
/// ListTile / InkWell splashes always render cleanly without assertion errors.
class SurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final Color? borderColor;
  final double borderWidth;
  final bool elevated;

  const SurfaceCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.radius = ManipurTheme.radiusLg,
    this.borderColor,
    this.borderWidth = 1.0,
    this.elevated = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: borderColor ?? ManipurTheme.border,
          width: borderWidth,
        ),
        boxShadow: elevated ? ManipurTheme.softShadow() : const [],
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: padding != null ? Padding(padding: padding!, child: child) : child,
      ),
    );
  }
}

/// FSSAI-standard square-outlined veg / non-veg dot indicator for Indian food menus.
class VegDot extends StatelessWidget {
  final bool isVeg;
  final double size;

  const VegDot({super.key, required this.isVeg, this.size = 15});

  @override
  Widget build(BuildContext context) {
    final color = isVeg ? ManipurTheme.okGreen : ManipurTheme.danger;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3.5),
        border: Border.all(color: color, width: 1.4),
      ),
      child: Center(
        child: Container(
          width: size * 0.46,
          height: size * 0.46,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      ),
    );
  }
}

/// Compact horizontal step progress tracker for active rides & food orders.
class OrderStepTracker extends StatelessWidget {
  final List<String> steps;
  final int activeIndex;
  final Color activeColor;

  const OrderStepTracker({
    super.key,
    required this.steps,
    required this.activeIndex,
    this.activeColor = ManipurTheme.primaryBlue,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(steps.length, (i) {
        final done = i <= activeIndex;
        final isLast = i == steps.length - 1;
        return Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: done ? activeColor : ManipurTheme.borderStrong,
                      shape: BoxShape.circle,
                    ),
                  ),
                  if (!isLast)
                    Expanded(
                      child: Container(
                        height: 2.5,
                        color: i < activeIndex ? activeColor : ManipurTheme.border,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                steps[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: done ? FontWeight.w700 : FontWeight.w500,
                  color: done ? ManipurTheme.ink : ManipurTheme.muted,
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}

/// Consistent inline feedback banner (success / info / warning).
class AppBannerNotice extends StatelessWidget {
  final String message;
  final IconData icon;
  final Color foreground;
  final Color background;
  final Color borderColor;
  final VoidCallback? onDismiss;

  const AppBannerNotice({
    super.key,
    required this.message,
    this.icon = Icons.info_outline_rounded,
    this.foreground = ManipurTheme.primaryBlueDark,
    this.background = ManipurTheme.surfaceSoft,
    this.borderColor = ManipurTheme.infoBorder,
    this.onDismiss,
  });

  factory AppBannerNotice.success(String message, {VoidCallback? onDismiss}) =>
      AppBannerNotice(
        message: message,
        icon: Icons.check_circle_rounded,
        foreground: ManipurTheme.okGreen,
        background: ManipurTheme.okBg,
        borderColor: ManipurTheme.okBorder,
        onDismiss: onDismiss,
      );

  factory AppBannerNotice.warning(String message, {VoidCallback? onDismiss}) =>
      AppBannerNotice(
        message: message,
        icon: Icons.warning_amber_rounded,
        foreground: ManipurTheme.amber,
        background: ManipurTheme.amberBg,
        borderColor: ManipurTheme.amberBorder,
        onDismiss: onDismiss,
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(ManipurTheme.radiusMd),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: foreground),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: foreground,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
          if (onDismiss != null)
            IconButton(
              icon: Icon(Icons.close_rounded, size: 16, color: foreground),
              onPressed: onDismiss,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              padding: EdgeInsets.zero,
            ),
        ],
      ),
    );
  }
}

/// Reusable KPI metric tile for consistent dashboard density.
class MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final Color? accent;

  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: accent ?? ManipurTheme.ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: ManipurTheme.muted,
          ),
        ),
      ],
    );
  }
}

/// Shared modal dialog letting testers point installed APKs at any live
/// HTTPS tunnel URL (e.g. Cloudflare Tunnel / ngrok over cellular data)
/// without rebuilding the app.
Future<bool> showServerUrlDialog(BuildContext context, ManipurApiClient api) async {
  final updated = await showDialog<bool>(
    context: context,
    builder: (_) => _ServerUrlDialog(api: api),
  );
  return updated == true;
}

class _ServerUrlDialog extends StatefulWidget {
  final ManipurApiClient api;

  const _ServerUrlDialog({required this.api});

  @override
  State<_ServerUrlDialog> createState() => _ServerUrlDialogState();
}

class _ServerUrlDialogState extends State<_ServerUrlDialog> {
  late final TextEditingController _ctrl;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.api.baseUrl);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save({bool reset = false}) async {
    final raw = reset ? '' : _ctrl.text.trim();
    if (!reset && !raw.startsWith('http://') && !raw.startsWith('https://')) {
      setState(() => _error = 'Enter a full URL starting with https:// or http://');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    await widget.api.setBaseUrl(raw);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('Server URL'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Paste your HTTPS tunnel URL (e.g. from Cloudflare Tunnel) to connect over cellular data.',
            style: TextStyle(fontSize: 12.5, color: ManipurTheme.muted),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Backend URL',
              hintText: 'https://your-tunnel.trycloudflare.com',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(fontSize: 12, color: ManipurTheme.danger, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => _save(reset: true),
          child: const Text('Reset'),
        ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _saving ? null : () => _save(),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
