import 'package:flutter/material.dart';
import '../theme.dart';

/// Persistent status strip for weak connectivity / offline / Manipur zone pause mode.
class ConnectionBanner extends StatelessWidget {
  final bool isOffline;
  final bool isZonePaused;
  final String message;

  const ConnectionBanner({
    super.key,
    required this.isOffline,
    required this.isZonePaused,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    if (!isOffline && !isZonePaused) return const SizedBox.shrink();
    final bg = isZonePaused ? ManipurTheme.dangerBg : ManipurTheme.amberBg;
    final fg = isZonePaused ? ManipurTheme.danger : ManipurTheme.amber;
    final icon = isZonePaused ? Icons.pause_circle_filled : Icons.wifi_off;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      color: bg,
      child: Row(
        children: [
          Icon(icon, color: fg, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
