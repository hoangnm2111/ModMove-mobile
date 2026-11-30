import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modmove_mobile/core/network/api_client.dart';
import 'package:modmove_mobile/core/network/api_exception.dart';
import 'package:modmove_mobile/core/session/session_store.dart';
import 'package:modmove_mobile/features/driver_account/driver_account_models.dart';
import 'package:modmove_mobile/features/driver_account/driver_info_requests_screen.dart';
import 'package:modmove_mobile/features/driver_trip/data/driver_api.dart';
import 'package:modmove_mobile/features/notifications/domain/push_message.dart';

/// BE giả cho api/driver/refunds (UC-DIS-14, GB-43).
class _Backend {
  final calls = <String>[];
  Object? replyBody;
  bool replied = false;
  int? replyFails; // mã HTTP trả về cho POST reply
  String replyErrorCode = 'NO_INFO_REQUEST';

  Map<String, Object?> item(int id, {required bool waiting, String? reply}) => {
    'refundId': id,
    'orderId': 40 + id,
    'orderCode': 'MM2026112900$id',
    'sourceType': id == 2 ? 'Incident' : 'Complaint',
    'refundStatus': 'Requested',
    'question': 'Anh/chị giải thích vì sao hàng bị trầy?',
    'waitingForYourReply': waiting,
    'driverReply': reply,
    'createdAt': '2026-11-29T08:00:00+00:00',
  };

  Future<http.Response> handle(http.Request r) async {
    final key = '${r.method} ${r.url.path.replaceFirst('/api', '')}'.toLowerCase();
    calls.add(key);
    http.Response json(Object body, [int code = 200]) =>
        http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json; charset=utf-8'});
    switch (key) {
      case 'get /driver/refunds':
        return json({
          'items': [item(1, waiting: !replied, reply: replied ? 'Đã giải thích' : null), item(2, waiting: false, reply: 'Hàng đã bị trầy từ trước')],
          'pageNumber': 1,
          'hasNextPage': false,
        });
      case 'get /driver/refunds/1':
        return json({
          ...item(1, waiting: !replied, reply: replied ? 'Đã giải thích' : null),
          'orderStatus': 'Delivered',
          'driverEvidenceUrls': <String>[],
          'pickupPhotoUrls': ['https://x/p1.jpg'],
          'deliveryPhotoUrl': 'https://x/d.jpg',
        });
      case 'get /driver/refunds/2':
        return json({
          ...item(2, waiting: false, reply: 'Hàng đã bị trầy từ trước'),
          'orderStatus': 'Delivered',
          'driverEvidenceUrls': ['https://x/e1.jpg'],
          'pickupPhotoUrls': <String>[],
          'deliveryPhotoUrl': null,
        });
      case 'get /driver/refunds/9':
        return json({'code': 'NOT_FOUND', 'detail': 'Không tìm thấy.'}, 404);
      case 'post /driver/refunds/1/reply':
        replyBody = jsonDecode(r.body);
        if (replyFails != null) return json({'code': replyErrorCode, 'detail': 'x'}, replyFails!);
        replied = true;
        return http.Response('', 204);
    }
    return json({'code': 'NOT_FOUND', 'detail': key}, 404);
  }
}

Widget _host(_Backend backend, Widget screen, {Map<String, WidgetBuilder>? routes}) {
  final api = DriverApi(
    ApiClient(
      sessions: MemorySessionStore(
        const Session(accessToken: 'a', refreshToken: 'r', userId: 5, fullName: 'T', role: 'Driver'),
      ),
      client: MockClient(backend.handle),
      baseUrl: 'http://test/api',
    ),
  );
  return RepositoryProvider<DriverApi>.value(
    value: api,
    child: MaterialApp(
      home: screen,
      routes: routes ?? const {},
      onGenerateRoute: (s) => s.name == '/driver-info-request'
          ? MaterialPageRoute<void>(builder: (_) => DriverInfoRequestDetailScreen(refundId: s.arguments! as int))
          : null,
    ),
  );
}

/// Màn đủ cao để thấy form trả lời mà không cần cuộn.
void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  group('DriverInfoRequest', () {
    test('đọc danh sách và chi tiết từ DTO của BE', () {
      final b = _Backend();
      final list = DriverInfoRequest.fromJson(b.item(1, waiting: true));
      expect(list.refundId, 1);
      expect(list.orderCode, 'MM20261129001');
      expect(list.waitingForYourReply, isTrue);
      expect(list.canReply, isTrue);
      expect(list.driverEvidenceUrls, isEmpty);
      expect(list.createdAt, isNotNull);

      final detail = DriverInfoRequest.fromJson({
        ...b.item(2, waiting: false, reply: 'ok'),
        'orderStatus': 'Delivered',
        'driverEvidenceUrls': ['a', 'b'],
        'pickupPhotoUrls': ['c'],
        'deliveryPhotoUrl': 'd',
      });
      expect(detail.canReply, isFalse);
      expect(detail.driverEvidenceUrls, ['a', 'b']);
      expect(detail.deliveryPhotoUrl, 'd');
      expect(detail.sourceLabel, 'Hoàn tiền do sự cố');
    });

    test('nhãn nguồn: khiếu nại, sự cố, loại lạ không làm app lỗi', () {
      String label(String t) => DriverInfoRequest.fromJson({'sourceType': t}).sourceLabel;
      expect(label('Complaint'), 'Khiếu nại của khách');
      expect(label('Incident'), 'Hoàn tiền do sự cố');
      expect(label('Whatever'), 'Yêu cầu hoàn tiền');
    });
  });

  group('DriverApi', () {
    test('gọi đúng đường dẫn và body, bỏ photoUrls khi trống', () async {
      final b = _Backend();
      final api = DriverApi(
        ApiClient(
          sessions: MemorySessionStore(
            const Session(accessToken: 'a', refreshToken: 'r', userId: 5, fullName: 'T', role: 'Driver'),
          ),
          client: MockClient(b.handle),
          baseUrl: 'http://test/api',
        ),
      );
      expect(((await api.infoRequests())['items'] as List).length, 2);
      expect((await api.infoRequest(1))['refundId'], 1);
      await api.replyInfoRequest(1, 'Giải trình', const []);
      expect(b.replyBody, {'reply': 'Giải trình'});
      await api.replyInfoRequest(1, 'Giải trình', const ['https://x/a.jpg']);
      expect(b.replyBody, {'reply': 'Giải trình', 'photoUrls': ['https://x/a.jpg']});
      expect(b.calls, containsAll(['get /driver/refunds', 'get /driver/refunds/1', 'post /driver/refunds/1/reply']));
    });

    test('lỗi 422 NO_INFO_REQUEST thành ApiException có mã', () async {
      final b = _Backend()
        ..replyFails = 422
        ..replyErrorCode = 'NO_INFO_REQUEST';
      final api = DriverApi(
        ApiClient(
          sessions: MemorySessionStore(
            const Session(accessToken: 'a', refreshToken: 'r', userId: 5, fullName: 'T', role: 'Driver'),
          ),
          client: MockClient(b.handle),
          baseUrl: 'http://test/api',
        ),
      );
      await expectLater(
        api.replyInfoRequest(1, 'x', const []),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'NO_INFO_REQUEST')),
      );
    });
  });

  group('PushMessage', () {
    test('refundId chỉ nhận số nguyên dương', () {
      expect(const PushMessage(data: {'refundId': '12'}).refundId, '12');
      expect(const PushMessage(data: {'refundId': '0'}).refundId, isNull);
      expect(const PushMessage(data: {'refundId': '../x'}).refundId, isNull);
      expect(const PushMessage(data: {}).refundId, isNull);
    });
  });

  group('màn hình', () {
    testWidgets('danh sách: hiện trạng thái chờ trả lời / đã trả lời và mở chi tiết', (tester) async {
      final b = _Backend();
      await tester.pumpWidget(_host(b, const DriverInfoRequestsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('#MM20261129001'), findsOneWidget);
      expect(find.text('Khiếu nại của khách'), findsOneWidget);
      expect(find.text('Hoàn tiền do sự cố'), findsOneWidget);
      expect(find.text('Chờ bạn trả lời'), findsOneWidget);
      expect(find.text('Đã trả lời'), findsOneWidget);
      await tester.tap(find.text('#MM20261129001'));
      await tester.pumpAndSettle();
      expect(find.text('Đơn MM20261129001'), findsOneWidget);
      expect(b.calls, contains('get /driver/refunds/1'));
    });

    testWidgets('danh sách trống có câu báo', (tester) async {
      final backend = _Backend();
      final api = DriverApi(
        ApiClient(
          sessions: MemorySessionStore(
            const Session(accessToken: 'a', refreshToken: 'r', userId: 5, fullName: 'T', role: 'Driver'),
          ),
          client: MockClient((r) async => http.Response(jsonEncode({'items': [], 'pageNumber': 1, 'hasNextPage': false}), 200, headers: {'content-type': 'application/json'})),
          baseUrl: 'http://test/api',
        ),
      );
      expect(backend.calls, isEmpty);
      await tester.pumpWidget(RepositoryProvider<DriverApi>.value(value: api, child: const MaterialApp(home: DriverInfoRequestsScreen())));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có yêu cầu giải trình nào.'), findsOneWidget);
    });

    testWidgets('chi tiết đang chờ: không gửi khi để trống, gửi đúng body rồi hiện câu đã trả lời', (tester) async {
      _tall(tester);
      final b = _Backend();
      await tester.pumpWidget(_host(b, const DriverInfoRequestDetailScreen(refundId: 1)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Điều phối viên hỏi:'), findsOneWidget);
      expect(find.byKey(const Key('info-reply-field')), findsOneWidget);

      await tester.tap(find.byKey(const Key('info-reply-submit')));
      await tester.pump();
      expect(b.replyBody, isNull, reason: 'để trống thì không gọi BE');
      expect(find.text('Nhập nội dung giải trình.'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));

      await tester.enterText(find.byKey(const Key('info-reply-field')), '  Hàng đã trầy lúc bốc  ');
      await tester.tap(find.byKey(const Key('info-reply-submit')));
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect(b.replyBody, {'reply': 'Hàng đã trầy lúc bốc'});
      // Sau khi gửi màn tải lại: câu trả lời hiện ra và form biến mất.
      expect(find.text('Đã giải thích'), findsOneWidget);
      expect(find.byKey(const Key('info-reply-field')), findsNothing);
    });

    testWidgets('BE từ chối khi gửi: form còn nguyên, không báo đã gửi', (tester) async {
      _tall(tester);
      final b = _Backend()
        ..replyFails = 422
        ..replyErrorCode = 'NO_INFO_REQUEST';
      await tester.pumpWidget(_host(b, const DriverInfoRequestDetailScreen(refundId: 1)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('info-reply-field')), 'Giải trình');
      await tester.tap(find.byKey(const Key('info-reply-submit')));
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect(b.replyBody, {'reply': 'Giải trình'});
      expect(find.byKey(const Key('info-reply-field')), findsOneWidget);
      expect(find.text('Chưa có yêu cầu bổ sung thông tin nào để trả lời.'), findsOneWidget);
    });

    testWidgets('đã trả lời: chỉ xem, hiện ảnh đối chứng, không có form', (tester) async {
      final b = _Backend();
      await tester.pumpWidget(_host(b, const DriverInfoRequestDetailScreen(refundId: 2)));
      await tester.pumpAndSettle();
      expect(find.text('Hàng đã bị trầy từ trước'), findsOneWidget);
      expect(find.text('Ảnh đối chứng đã gửi'), findsOneWidget);
      expect(find.byKey(const Key('info-reply-field')), findsNothing);
      expect(find.byKey(const Key('info-reply-submit')), findsNothing);
    });

    testWidgets('yêu cầu của tài xế khác (404) hiện lỗi có nút thử lại', (tester) async {
      final b = _Backend();
      await tester.pumpWidget(_host(b, const DriverInfoRequestDetailScreen(refundId: 9)));
      await tester.pumpAndSettle();
      expect(find.text('Thử lại'), findsOneWidget);
      expect(find.byKey(const Key('info-reply-field')), findsNothing);
    });
  });
}
