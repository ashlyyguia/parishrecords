import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/notification_routes.dart';
import '../models/notification.dart';
import '../providers/notification_provider.dart';
import 'notification_panel.dart';
import 'unread_notifications_badge.dart';

/// Header bell for every role: unread badge + dropdown of the newest
/// notifications. Replaces the old sidebar "Notifications" item.
class NotificationBell extends ConsumerStatefulWidget {
  const NotificationBell({super.key, this.decorated = false, this.iconColor});

  /// Rounded-square tinted background (admin top bar style).
  final bool decorated;
  final Color? iconColor;

  @override
  ConsumerState<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends ConsumerState<NotificationBell> {
  final MenuController _menu = MenuController();

  String? get _role => ref.read(currentUserRoleProvider);

  void _go(String route) {
    _menu.close();
    if (mounted) context.go(route);
  }

  Future<void> _open(LocalNotification n) async {
    final router = GoRouter.of(context);
    final role = _role;
    final repo = ref.read(notificationsRepositoryProvider);
    final route = resolveNotificationTapRoute(notification: n, userRole: role) ??
        notificationsRouteForRole(role);
    _menu.close();
    router.go(route);
    if (!n.read) {
      // Fire and forget: Firestore web writes never resolve while offline, so
      // navigation must not wait on them. The badge catches up on refresh.
      repo.setRead(n.id, true).then((_) {
        if (mounted) ref.invalidate(notificationsProvider);
      }).catchError((_) {});
    }
  }

  Future<void> _markAllRead(List<LocalNotification> all) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ids = all.where((n) => !n.read && !n.archived).map((n) => n.id).toList();
    if (ids.isEmpty) return;
    try {
      await ref.read(notificationsRepositoryProvider).bulkSetRead(ids, true);
      if (!mounted) return;
      ref.invalidate(notificationsProvider);
    } catch (_) {
      messenger?.showSnackBar(
        const SnackBar(content: Text("Couldn't mark notifications as read")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final notifications = ref.watch(notificationsProvider);
    final iconColor = widget.iconColor ?? colorScheme.onSurfaceVariant;

    return MenuAnchor(
      controller: _menu,
      alignmentOffset: const Offset(0, 8),
      style: MenuStyle(
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      menuChildren: [
        NotificationPanel(
          notifications: notifications,
          onOpen: _open,
          onMarkAllRead: () => _markAllRead(notifications.value ?? const []),
          onSeeAll: () => _go(notificationsRouteForRole(_role)),
          onRetry: () => ref.invalidate(notificationsProvider),
        ),
      ],
      builder: (context, controller, _) {
        return IconButton(
          tooltip: 'Notifications',
          onPressed: () => controller.isOpen ? controller.close() : controller.open(),
          style: widget.decorated
              ? IconButton.styleFrom(
                  backgroundColor: colorScheme.surfaceContainerHighest,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                )
              : null,
          icon: UnreadNotificationsBadge(
            child: Icon(Icons.notifications_outlined, size: 22, color: iconColor),
          ),
        );
      },
    );
  }
}
