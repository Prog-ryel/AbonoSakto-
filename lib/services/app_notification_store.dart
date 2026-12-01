import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

enum AppNotificationType { activity, premium, security }

class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.message,
    required this.createdAt,
    this.isRead = false,
  });

  final String id;
  final AppNotificationType type;
  final String title;
  final String message;
  final DateTime createdAt;
  final bool isRead;

  AppNotification copyWith({bool? isRead}) => AppNotification(
    id: id,
    type: type,
    title: title,
    message: message,
    createdAt: createdAt,
    isRead: isRead ?? this.isRead,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'type': type.name,
    'title': title,
    'message': message,
    'created_at': createdAt.toUtc().toIso8601String(),
    'is_read': isRead,
  };

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final typeName = json['type'];
    final type = AppNotificationType.values.where(
      (value) => value.name == typeName,
    );
    if (typeName is! String || type.isEmpty) {
      throw const FormatException('Notification has an invalid type.');
    }
    final id = json['id'];
    final title = json['title'];
    final message = json['message'];
    final createdAt = json['created_at'];
    final isRead = json['is_read'];
    if (id is! String ||
        title is! String ||
        message is! String ||
        createdAt is! String ||
        isRead is! bool) {
      throw const FormatException('Notification data is incomplete.');
    }
    return AppNotification(
      id: id,
      type: type.first,
      title: title,
      message: message,
      createdAt: DateTime.parse(createdAt),
      isRead: isRead,
    );
  }
}

class AppNotificationStore {
  const AppNotificationStore({this.preferences});

  final SharedPreferences? preferences;

  static const _notificationsKeyPrefix = 'app_notifications_';
  static const _premiumExpiryKeyPrefix = 'app_premium_expiry_';

  Future<SharedPreferences> get _store async =>
      preferences ?? await SharedPreferences.getInstance();

  String _notificationsKey(String userId) => '$_notificationsKeyPrefix$userId';
  String _premiumExpiryKey(String userId) => '$_premiumExpiryKeyPrefix$userId';

  Future<List<AppNotification>> getNotifications(String userId) async {
    final preferences = await _store;
    final raw = preferences.getString(_notificationsKey(userId));
    if (raw == null) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw const FormatException('Saved notifications are not a list.');
    }
    final notifications = decoded.map((item) {
      if (item is! Map) {
        throw const FormatException('Saved notification is not an object.');
      }
      return AppNotification.fromJson(Map<String, dynamic>.from(item));
    }).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return notifications;
  }

  Future<int> unreadCount(String userId) async {
    final notifications = await getNotifications(userId);
    return notifications.where((notification) => !notification.isRead).length;
  }

  Future<bool> addNotification(
    String userId,
    AppNotification notification,
  ) async {
    final notifications = await getNotifications(userId);
    if (notifications.any((existing) => existing.id == notification.id)) {
      return false;
    }
    notifications.insert(0, notification);
    final limited = notifications.take(100).toList();
    final preferences = await _store;
    final saved = await preferences.setString(
      _notificationsKey(userId),
      jsonEncode(limited.map((item) => item.toJson()).toList()),
    );
    if (!saved) {
      throw StateError('Could not save the notification.');
    }
    return true;
  }

  Future<void> markRead(String userId, String notificationId) async {
    final notifications = await getNotifications(userId);
    final index = notifications.indexWhere(
      (notification) => notification.id == notificationId,
    );
    if (index < 0 || notifications[index].isRead) return;
    notifications[index] = notifications[index].copyWith(isRead: true);
    await _saveNotifications(userId, notifications);
  }

  Future<void> markAllRead(String userId) async {
    final notifications = await getNotifications(userId);
    final updated = notifications
        .map((notification) => notification.copyWith(isRead: true))
        .toList();
    await _saveNotifications(userId, updated);
  }

  Future<void> recordPremiumPayment({
    required String userId,
    required String referenceNumber,
    required DateTime renewalDate,
    DateTime? now,
  }) async {
    final preferences = await _store;
    final saved = await preferences.setString(
      _premiumExpiryKey(userId),
      renewalDate.toUtc().toIso8601String(),
    );
    if (!saved) {
      throw StateError('Could not save the Premium renewal date.');
    }
    await addNotification(
      userId,
      AppNotification(
        id: 'premium-payment-$referenceNumber',
        type: AppNotificationType.premium,
        title: 'Premium payment verified',
        message: 'Your Premium membership is active.',
        createdAt: now ?? DateTime.now(),
      ),
    );
    await addPremiumExpiryReminder(userId, now: now);
  }

  Future<void> addPremiumExpiryReminder(String userId, {DateTime? now}) async {
    final preferences = await _store;
    final rawExpiry = preferences.getString(_premiumExpiryKey(userId));
    if (rawExpiry == null) return;
    final expiry = DateTime.parse(rawExpiry).toLocal();
    final currentTime = now ?? DateTime.now();
    final remaining = expiry.difference(currentTime);
    if (remaining <= Duration.zero || remaining > const Duration(days: 3)) {
      return;
    }
    await addNotification(
      userId,
      AppNotification(
        id: 'premium-ending-${expiry.toUtc().toIso8601String()}',
        type: AppNotificationType.premium,
        title: 'Premium ending soon',
        message: 'Your Premium membership ends in 3 days or less. Renew to keep Premium benefits.',
        createdAt: currentTime,
      ),
    );
  }

  Future<void> _saveNotifications(
    String userId,
    List<AppNotification> notifications,
  ) async {
    final preferences = await _store;
    final saved = await preferences.setString(
      _notificationsKey(userId),
      jsonEncode(notifications.map((item) => item.toJson()).toList()),
    );
    if (!saved) {
      throw StateError('Could not update saved notifications.');
    }
  }
}
