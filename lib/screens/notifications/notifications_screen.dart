import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/notification_routes.dart';
import '../../models/notification.dart';
import '../../providers/auth_provider.dart';
import '../../providers/notification_provider.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  Future<void> _toggleRead(WidgetRef ref, String id, bool currentRead) async {
    final repo = ref.read(notificationsRepositoryProvider);
    await repo.setRead(id, !currentRead);
    _invalidateNotifications(ref);
    await ref.read(notificationsProvider.future);
  }

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(notificationsProvider);
    ref.invalidate(unreadNotificationsCountStreamProvider);
    await ref.read(notificationsProvider.future);
  }

  void _invalidateNotifications(WidgetRef ref) {
    ref.invalidate(notificationsProvider);
    ref.invalidate(unreadNotificationsCountStreamProvider);
  }

  Future<void> _markAllRead(WidgetRef ref) async {
    final current = await ref.read(notificationsProvider.future);
    if (current.isEmpty) return;
    final repo = ref.read(notificationsRepositoryProvider);
    final ids = current
        .where((n) => !n.read && !n.archived)
        .map((n) => n.id)
        .toList();
    if (ids.isNotEmpty) {
      await repo.bulkSetRead(ids, true);
    }
    _invalidateNotifications(ref);
    await ref.read(notificationsProvider.future);
  }

  Future<void> _deleteNotification(
    WidgetRef ref,
    BuildContext context,
    LocalNotification n,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete notification?'),
        content: const Text(
          'This removes the notification from your inbox. '
          'Other staff may still see it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final repo = ref.read(notificationsRepositoryProvider);
      await repo.dismissFromInbox(n.id);
      _invalidateNotifications(ref);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Notification deleted')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not delete: $e')));
      }
    }
  }

  Future<void> _openNotification(
    WidgetRef ref,
    BuildContext context,
    LocalNotification n,
  ) async {
    if (!n.read) {
      await _toggleRead(ref, n.id, false);
    }
    final role = ref.read(authProvider).user?.role;
    final route = resolveNotificationTapRoute(notification: n, userRole: role);
    if (route != null && context.mounted) {
      context.go(route);
    }
  }

  /// One notification card; shared by the Unread and Read tabs.
  Widget _notificationCard(
    BuildContext context,
    WidgetRef ref,
    LocalNotification n,
    String? userRole,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final title = n.title;
    final body = n.body;
    final read = n.read;
    final createdAt = n.createdAt;
    final tapRoute = resolveNotificationTapRoute(
      notification: n,
      userRole: userRole,
    );
    final canOpen = tapRoute != null;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colorScheme.outline.withValues(alpha: 0.14)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: canOpen ? () => _openNotification(ref, context, n) : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 10,
                height: 10,
                margin: const EdgeInsets.only(top: 6),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: !read
                      ? colorScheme.primary
                      : colorScheme.outline.withValues(alpha: 0.3),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            title.isEmpty ? 'Notification' : title,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: read
                                  ? FontWeight.w600
                                  : FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (body.isNotEmpty)
                      Text(
                        body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurface.withValues(alpha: 0.78),
                        ),
                      ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text(
                          _formatTimestamp(createdAt),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: read ? 'Mark unread' : 'Mark read',
                          icon: Icon(
                            read
                                ? Icons.mark_email_unread_outlined
                                : Icons.mark_email_read_outlined,
                          ),
                          onPressed: () => _toggleRead(ref, n.id, read),
                        ),
                        IconButton(
                          tooltip: 'Delete',
                          icon: Icon(
                            Icons.delete_outline,
                            color: colorScheme.error,
                          ),
                          onPressed: () => _deleteNotification(ref, context, n),
                        ),
                        if (canOpen)
                          Icon(
                            Icons.chevron_right,
                            color: colorScheme.onSurface.withValues(
                              alpha: 0.45,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabList(
    BuildContext context,
    WidgetRef ref,
    List<LocalNotification> items,
    String? userRole, {
    required bool unreadTab,
  }) {
    if (items.isEmpty) {
      return _NotificationsEmptyState(
        onRefresh: () => _refresh(ref),
        title: unreadTab ? "You're all caught up" : 'No read notifications',
        message: unreadTab
            ? 'New alerts for requests and parish activity will appear here.'
            : 'Notifications you have opened or marked as read will appear here.',
        icon: unreadTab
            ? Icons.mark_email_read_outlined
            : Icons.drafts_outlined,
      );
    }
    return RefreshIndicator(
      onRefresh: () => _refresh(ref),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) =>
            _notificationCard(context, ref, items[index], userRole),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final userRole = ref.watch(authProvider).user?.role;
    final notificationsAsync = ref.watch(notificationsProvider);
    final visible = notificationsAsync.maybeWhen(
      data: (rows) => rows.where((n) => !n.archived).toList(),
      orElse: () => const <LocalNotification>[],
    );
    final unread = visible.where((n) => !n.read).toList();
    final read = visible.where((n) => n.read).toList();
    final hasData = notificationsAsync.hasValue;

    Widget tabLabel(String text, int count, bool highlight) => Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text),
          if (hasData) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: highlight && count > 0
                    ? colorScheme.primary
                    : colorScheme.onSurface.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: highlight && count > 0
                      ? colorScheme.onPrimary
                      : colorScheme.onSurface.withValues(alpha: 0.7),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        appBar: AppBar(
          title: const Text('Notifications'),
          actions: [
            if (unread.isNotEmpty)
              TextButton.icon(
                icon: const Icon(Icons.done_all_rounded),
                label: const Text('Mark all read'),
                onPressed: () => _markAllRead(ref),
              ),
            const SizedBox(width: 8),
          ],
          bottom: TabBar(
            tabs: [
              tabLabel('Unread', unread.length, true),
              tabLabel('Read', read.length, false),
            ],
          ),
        ),
        body: notificationsAsync.when(
          // Keep showing the last list while the 10s auto-refresh runs.
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
          loading: () => _buildSkeletonNotifications(colorScheme),
          error: (e, _) =>
              _NotificationsErrorState(onRetry: () => _refresh(ref), error: e),
          data: (_) => TabBarView(
            children: [
              _tabList(context, ref, unread, userRole, unreadTab: true),
              _tabList(context, ref, read, userRole, unreadTab: false),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _buildSkeletonNotifications(ColorScheme colorScheme) {
  final shimmer = colorScheme.onSurface.withValues(alpha: 0.08);
  final shimmerDark = colorScheme.onSurface.withValues(alpha: 0.13);
  return ListView.separated(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
    itemCount: 6,
    separatorBuilder: (_, _a) => const SizedBox(height: 10),
    itemBuilder: (_, _b) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outline.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: colorScheme.shadow.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 10,
            height: 10,
            margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: shimmerDark,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 13,
                  decoration: BoxDecoration(
                    color: shimmerDark,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  height: 11,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: shimmer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  height: 11,
                  width: 180,
                  decoration: BoxDecoration(
                    color: shimmer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  height: 10,
                  width: 90,
                  decoration: BoxDecoration(
                    color: shimmer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _NotificationsEmptyState extends StatelessWidget {
  const _NotificationsEmptyState({
    this.onRefresh,
    this.title = 'No notifications yet',
    this.message =
        'New alerts for requests and parish activity will appear here.',
    this.icon = Icons.notifications_none_rounded,
  });

  final Future<void> Function()? onRefresh;
  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(
          height: MediaQuery.of(context).size.height * 0.55,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: colorScheme.primary.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Icon(icon, size: 44, color: colorScheme.primary),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  if (onRefresh != null) ...[
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: onRefresh,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Refresh'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NotificationsErrorState extends StatelessWidget {
  final VoidCallback onRetry;
  final Object? error;
  const _NotificationsErrorState({required this.onRetry, this.error});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: colorScheme.error.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(
                Icons.error_outline_rounded,
                size: 44,
                color: colorScheme.error,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Failed to load notifications',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Please check your connection and try again.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurface.withValues(alpha: 0.7),
              ),
              textAlign: TextAlign.center,
            ),
            if (error != null) ...[
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Text(
                  'Details: $error',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurface.withValues(alpha: 0.65),
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatTimestamp(DateTime dt) {
  final local = dt.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final y = local.year.toString();
  final m = two(local.month);
  final d = two(local.day);
  final h = two(local.hour);
  final min = two(local.minute);
  return '$y-$m-$d $h:$min';
}
