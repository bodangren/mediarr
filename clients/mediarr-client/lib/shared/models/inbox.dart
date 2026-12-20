/// Owner-facing inbox (owner console #6, 2026-12-20; review #22).
///
/// Items are derived from recent failure activity events (SEARCH_EXECUTED noise excluded) and
/// carry the owner's read state (`GET /api/notifications/inbox`).
class InboxItem {
  const InboxItem({
    required this.id,
    required this.level,
    required this.title,
    required this.message,
    this.eventType = '',
    this.sourceModule = '',
    this.entityRef,
    this.createdAt,
    this.readAt,
  });

  final int id;
  final String level;
  final String title;
  final String message;
  final String eventType;
  final String sourceModule;
  final String? entityRef;
  final DateTime? createdAt;
  final DateTime? readAt;

  bool get isUnread => readAt == null;

  factory InboxItem.fromJson(Map<String, dynamic> json) {
    final created = DateTime.tryParse('${json['createdAt'] ?? ''}');
    final read = DateTime.tryParse('${json['readAt'] ?? ''}');
    return InboxItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      level: json['level'] as String? ?? 'error',
      title: json['title'] as String? ?? 'Notice',
      message: json['message'] as String? ?? '',
      eventType: json['eventType'] as String? ?? '',
      sourceModule: json['sourceModule'] as String? ?? '',
      entityRef: json['entityRef'] as String?,
      createdAt: created,
      readAt: read,
    );
  }
}

class InboxPage {
  const InboxPage({required this.items, required this.unreadCount});

  final List<InboxItem> items;
  final int unreadCount;

  static const empty = InboxPage(items: [], unreadCount: 0);

  factory InboxPage.fromJson(Map<String, dynamic> json) {
    return InboxPage(
      items: (json['items'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(InboxItem.fromJson)
          .toList(),
      unreadCount: (json['unreadCount'] as num?)?.toInt() ?? 0,
    );
  }
}
