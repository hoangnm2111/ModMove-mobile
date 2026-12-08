import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modmove_mobile/core/network/api_client.dart';
import 'package:modmove_mobile/core/notifications/app_notice.dart';
import 'package:modmove_mobile/core/notifications/notice_catalog.dart';
import 'package:modmove_mobile/core/notifications/notification_cubit.dart';
import 'package:modmove_mobile/core/notifications/notification_inbox.dart';
import 'package:modmove_mobile/core/session/session_store.dart';
import 'package:modmove_mobile/features/notifications/notifications_screen.dart';

/// Server lưu mọi thông báo (B17); chuông đếm theo số chưa đọc server trả về.
class _FakeInbox implements NotificationInbox {
  _FakeInbox(this.items, this.unread);
  List<AppNotice> items;
  int unread;
  int markCalls = 0;
  bool failFetch = false;
  Completer<ServerInbox>? hold;

  @override
  Future<ServerInbox> fetch() {
    if (failFetch) throw StateError('offline');
    return hold?.future ?? Future.value(ServerInbox(items: items, unread: unread));
  }

  @override
  Future<void> markAllRead() async {
    markCalls++;
    unread = 0;
  }
}

AppNotice _server(int id, String type, {bool read = false, DateTime? at}) => noticeFromServer({
  'id': id,
  'type': type,
  'title': 'Tiêu đề $id',
  'body': 'Nội dung $id',
  'data': {'orderId': '$id'},
  'createdAt': (at ?? DateTime.utc(2026, 12, 9, 8, id)).toIso8601String(),
  'isRead': read,
})!;

void main() {
  group('noticeFromServer', () {
    test('đọc một dòng server: id, chữ, data, thời gian và đã đọc', () {
      final n = _server(5, 'ORDER_ACCEPTED', read: true);
      expect((n.serverId, n.title, n.body, n.read, n.persist, n.backend), (5, 'Tiêu đề 5', 'Nội dung 5', true, true, true));
      expect(n.orderId, 5);
      expect(n.target, NoticeTarget.order);
    });

    test('dòng hỏng (thiếu id hoặc type) bị bỏ qua, mã lạ vẫn hiện chữ của server', () {
      expect(noticeFromServer({'type': 'X'}), isNull);
      expect(noticeFromServer({'id': 1, 'type': ''}), isNull);
      expect(noticeFromServer('lạ'), isNull);
      final unknown = noticeFromServer({'id': 2, 'type': 'NEW_KIND', 'title': 'Mới', 'body': 'Có gì đó', 'createdAt': '2026-12-09T08:00:00Z', 'isRead': false})!;
      expect((unknown.title, unknown.kind, unknown.target), ('Mới', NoticeKind.info, NoticeTarget.none));
    });
  });

  group('NotificationCubit với danh sách server', () {
    late _FakeInbox inbox;
    late NotificationCubit c;
    setUp(() {
      inbox = _FakeInbox([_server(3, 'ORDER_DELIVERED'), _server(2, 'ORDER_ACCEPTED', read: true), _server(1, 'ORDER_CREATED', read: true)], 1);
      c = NotificationCubit(inbox: inbox);
    });
    tearDown(() => c.close());

    test('refresh hiện đủ mọi thông báo đã lưu và chuông đếm số chưa đọc của server', () async {
      await c.refresh();
      expect(c.state.inbox.map((n) => n.serverId), [3, 2, 1]);
      expect(c.state.unread, 1);
    });

    test('số chưa đọc là của cả bảng, không chỉ phần đang hiện', () async {
      inbox.unread = 120;
      await c.refresh();
      expect(c.state.unread, 120);
    });

    test('thông báo BE vừa gửi qua SignalR được thay bằng bản server, không bị đếm hai lần', () async {
      c.push(noticeFor('ORDER_DELIVERED', data: {'orderId': '3'}, backend: true));
      expect(c.state.unread, 1); // trước khi tải: bản trong phiên
      await c.refresh();
      expect(c.state.inbox.where((n) => n.type == 'ORDER_DELIVERED'), hasLength(1));
      expect(c.state.unread, 1);
    });

    test('mục chỉ có trong phiên (kết quả thao tác trong app) vẫn giữ sau khi tải', () async {
      c.push(noticeFor('COMPLAINT_SUBMITTED', data: {'orderId': '9'}));
      await c.refresh();
      expect(c.state.inbox.any((n) => n.type == 'COMPLAINT_SUBMITTED'), isTrue);
      expect(c.state.unread, 2); // 1 của server + 1 của phiên
    });

    test('mất mạng thì giữ nguyên những gì đang có', () async {
      await c.refresh();
      inbox.failFetch = true;
      await c.refresh();
      expect(c.state.inbox, hasLength(3));
      expect(c.state.unread, 1);
    });

    test('markAllRead về 0 ngay rồi báo server đúng một lần; không còn chưa đọc thì không gọi server', () async {
      await c.refresh();
      final done = c.markAllRead();
      expect(c.state.unread, 0);
      await done;
      expect(inbox.markCalls, 1);
      await c.markAllRead();
      expect(inbox.markCalls, 1);
    });

    test('openInbox: đánh dấu đã đọc rồi tải lại, chuông về 0', () async {
      await c.refresh();
      await c.openInbox();
      expect(c.state.unread, 0);
      expect(inbox.markCalls, 1);
    });

    test('đăng xuất xoá hộp, và kết quả tải trễ của phiên trước không hiện lại', () async {
      inbox.hold = Completer<ServerInbox>();
      final pending = c.refresh();
      c.clear();
      inbox.hold!.complete(ServerInbox(items: [_server(7, 'ORDER_ACCEPTED')], unread: 1));
      await pending;
      expect(c.state.inbox, isEmpty);
      expect(c.state.unread, 0);
    });

    test('không có nguồn server (test, không có BE) thì refresh không làm gì', () async {
      final bare = NotificationCubit();
      await bare.refresh();
      bare.push(noticeFor('ORDER_ACCEPTED', data: {'orderId': '1'}));
      expect(bare.state.unread, 1);
      await bare.close();
    });
  });

  group('RemoteNotificationInbox', () {
    test('GET /account/notifications và POST /account/notifications/read', () async {
      final seen = <String>[];
      final client = MockClient((req) async {
        seen.add('${req.method} ${req.url.path}');
        if (req.method == 'GET') {
          return http.Response(
            jsonEncode({
              'items': [
                {'id': 2, 'type': 'ORDER_ACCEPTED', 'title': 'A', 'body': 'B', 'data': {'orderId': '4'}, 'createdAt': '2026-12-09T08:00:00Z', 'isRead': false},
                {'id': 'hỏng'},
              ],
              'unreadCount': 7,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('', 204);
      });
      final remote = RemoteNotificationInbox(ApiClient(sessions: MemorySessionStore(), baseUrl: 'http://api', client: client));

      final loaded = await remote.fetch();
      await remote.markAllRead();

      expect(loaded.items.map((n) => n.serverId), [2]);
      expect(loaded.unread, 7);
      expect(seen, ['GET /account/notifications', 'POST /account/notifications/read']);
    });
  });

  testWidgets('chuông hiện số chưa đọc server; mở danh sách thì về 0 và liệt kê đủ', (tester) async {
    final inbox = _FakeInbox([_server(3, 'ORDER_DELIVERED'), _server(2, 'ORDER_ACCEPTED', read: true)], 1);
    final cubit = NotificationCubit(inbox: inbox);
    addTearDown(cubit.close);
    await cubit.refresh();

    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: MaterialApp(
          home: Builder(builder: (context) => NotificationBell(onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => BlocProvider.value(value: cubit, child: NotificationsScreen(onOpen: (_) {})))))),
        ),
      ),
    );
    expect(find.byKey(const Key('bell-badge')), findsOneWidget);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('notice-srv_3')), findsOneWidget);
    expect(find.byKey(const ValueKey('notice-srv_2')), findsOneWidget);
    expect(cubit.state.unread, 0);
    expect(inbox.markCalls, 1);
  });
}
