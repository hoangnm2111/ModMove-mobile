import '../network/api_client.dart';
import 'app_notice.dart';
import 'notice_catalog.dart';

/// Danh sách thông báo server đã lưu (BE B17): [items] mới nhất trước, [unread] đếm cả bảng.
class ServerInbox {
  const ServerInbox({required this.items, required this.unread});
  final List<AppNotice> items;
  final int unread;
}

/// Nguồn thông báo đã lưu trên server. Tách khỏi mạng để test bằng nguồn giả.
abstract class NotificationInbox {
  Future<ServerInbox> fetch();

  /// Đánh dấu mọi thông báo của mình là đã đọc.
  Future<void> markAllRead();
}

/// `GET api/account/notifications` và `POST api/account/notifications/read`.
class RemoteNotificationInbox implements NotificationInbox {
  const RemoteNotificationInbox(this._api);
  final ApiClient _api;

  @override
  Future<ServerInbox> fetch() async {
    final json = await _api.get('/account/notifications');
    if (json is! Map) return const ServerInbox(items: [], unread: 0);
    final rows = json['items'];
    final items = rows is List
        ? rows.map(noticeFromServer).whereType<AppNotice>().toList()
        : <AppNotice>[];
    final unread = json['unreadCount'];
    return ServerInbox(
      items: items,
      unread: unread is num
          ? unread.toInt()
          : items.where((n) => !n.read).length,
    );
  }

  @override
  Future<void> markAllRead() async {
    await _api.post('/account/notifications/read');
  }
}
