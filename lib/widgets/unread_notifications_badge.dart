import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/notification_provider.dart';

/// Wraps a bell icon with a red unread-count badge ("99+" past 99).
///
/// Watches [unreadNotificationsCountStreamProvider], which refreshes the
/// inbox every 10 seconds while a badge is on screen, so new requests and
/// alerts show up without reloading the page.
class UnreadNotificationsBadge extends ConsumerWidget {
  const UnreadNotificationsBadge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref
        .watch(unreadNotificationsCountStreamProvider)
        .maybeWhen(data: (n) => n, orElse: () => 0);
    return Badge(
      isLabelVisible: unread > 0,
      backgroundColor: Colors.red.shade600,
      textColor: Colors.white,
      offset: const Offset(6, -6),
      label: Text(
        unread > 99 ? '99+' : '$unread',
        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
      ),
      child: child,
    );
  }
}
