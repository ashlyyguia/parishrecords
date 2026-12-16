import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/notification.dart';
import '../utils/relative_time.dart';

/// Dropdown content shown under the header bell: the newest notifications,
/// a mark-all action and a link to the full inbox. Pure UI — the bell wires
/// it to providers.
class NotificationPanel extends StatefulWidget {
  const NotificationPanel({
    super.key,
    required this.notifications,
    required this.onOpen,
    required this.onMarkAllRead,
    required this.onSeeAll,
    required this.onRetry,
    this.now,
  });

  final AsyncValue<List<LocalNotification>> notifications;
  final ValueChanged<LocalNotification> onOpen;
  final VoidCallback onMarkAllRead;
  final VoidCallback onSeeAll;
  final VoidCallback onRetry;
  final DateTime? now;

  static const int maxItems = 8;

  static List<LocalNotification> visibleItems(List<LocalNotification> all) {
    final list = all.where((n) => !n.archived).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list.take(maxItems).toList();
  }

  static int unreadCount(List<LocalNotification> all) =>
      all.where((n) => !n.read && !n.archived).length;

  @override
  State<NotificationPanel> createState() => _NotificationPanelState();
}

class _NotificationPanelState extends State<NotificationPanel> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  AsyncValue<List<LocalNotification>> get notifications => widget.notifications;
  ValueChanged<LocalNotification> get onOpen => widget.onOpen;
  VoidCallback get onMarkAllRead => widget.onMarkAllRead;
  VoidCallback get onSeeAll => widget.onSeeAll;
  VoidCallback get onRetry => widget.onRetry;
  DateTime? get now => widget.now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final screenWidth = MediaQuery.of(context).size.width;
    final width = math.min(360.0, screenWidth - 24);
    final data = notifications.value;
    final unread = data == null ? 0 : NotificationPanel.unreadCount(data);

    Widget body;
    if (data != null) {
      final items = NotificationPanel.visibleItems(data);
      body = items.isEmpty
          ? _message(context, Icons.notifications_none, "You're all caught up")
          : Scrollbar(
              controller: _scroll,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _scroll,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _row(context, items[i]),
                    ],
                  ],
                ),
              ),
            );
    } else if (notifications.hasError) {
      body = Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Couldn't load notifications",
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      );
    } else {
      body = const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return SizedBox(
      width: width,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Text(
                    'Notifications',
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (unread > 0) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '$unread unread',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (unread > 0)
                    TextButton(
                      onPressed: onMarkAllRead,
                      child: const Text('Mark all as read'),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(child: body),
            const Divider(height: 1),
            TextButton(
              onPressed: onSeeAll,
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text('See all notifications'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, LocalNotification n) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return InkWell(
      onTap: () => onOpen(n),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(top: 6, right: 8),
              decoration: BoxDecoration(
                color: n.read ? Colors.transparent : colorScheme.primary,
                shape: BoxShape.circle,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    n.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: n.read ? FontWeight.w500 : FontWeight.w700,
                    ),
                  ),
                  if (n.body.isNotEmpty)
                    Text(
                      n.body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatRelativeTime(n.createdAt, now: now),
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _message(BuildContext context, IconData icon, String text) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 32, color: colorScheme.onSurfaceVariant),
          const SizedBox(height: 8),
          Text(text, style: TextStyle(color: colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
