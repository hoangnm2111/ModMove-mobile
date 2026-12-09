import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modmove_mobile/core/network/api_client.dart';
import 'package:modmove_mobile/core/session/session_store.dart';
import 'package:modmove_mobile/features/customer/data/customer_api.dart';
import 'package:modmove_mobile/features/customer/presentation/orders/orders_screen.dart';
import 'package:modmove_mobile/core/widgets/rating_overview_card.dart';
import 'package:modmove_mobile/core/format/formatters.dart';
import 'package:modmove_mobile/features/customer/domain/entities/customer_models.dart';
import 'package:modmove_mobile/features/customer/domain/order_rules.dart';

import 'fixtures.dart';

void main() {
  group('format', () {
    test('money dùng dấu chấm phân cách và hậu tố đ', () {
      expect(money(181400), '181.400đ');
      expect(money(0), '0đ');
      expect(money(1000000.4), '1.000.000đ');
      expect(money(-50000), '-50.000đ');
    });
    test('timeLeft', () {
      expect(timeLeft(const Duration(hours: 3, minutes: 12)), '3 giờ 12 phút');
      expect(timeLeft(const Duration(minutes: 8)), '8 phút');
      expect(timeLeft(const Duration(hours: 24)), '24 giờ'); // DECISIONS 3.2: hạn ghép 1 ngày
      expect(timeLeft(const Duration(minutes: 90)), '1 giờ 30 phút');
      expect(timeLeft(const Duration(seconds: -1)), 'đã hết hạn');
    });
  });

  group('models', () {
    test('OrderDetail đọc đúng DTO backend', () {
      final o = OrderDetail.fromJson(orderDetailJson(deliveredAt: '2026-11-04T17:00:00Z'));
      expect(o.code, 'MMDEMO008');
      expect(o.driver?.fullName, 'Tài xế Demo');
      expect(o.driver?.licensePlate, '51C-123.45');
      expect(o.cargo.cargoTypeName, 'Đồ gia dụng');
      expect(o.proof?.deliveredAt, DateTime.utc(2026, 11, 4, 17).toLocal());
      expect(o.history.length, 2);
      expect(o.payment, isNull);
    });
    test('Paged.hasMore', () {
      final p = Paged.fromJson({'items': [orderSummaryJson()], 'pageNumber': 1, 'pageSize': 1, 'totalCount': 3}, OrderSummary.fromJson);
      expect(p.items.single.status, 'Delivered');
      expect(p.hasMore, isTrue);
    });
    test('FareEstimate giữ đúng thứ tự trường', () {
      final e = FareEstimate.fromJson({'distanceKm': 13.14, 'durationMinutes': 21, 'distanceFee': 181400, 'serviceFee': 100000, 'discountAmount': 0, 'totalFee': 281400});
      expect(e.distanceKm, 13.14);
      expect(e.durationMinutes, 21);
      expect(e.serviceFee, 100000);
      expect(e.totalFee, 281400);
    });
  });

  group('OrderRules', () {
    test('GB-31: PayOS chưa trả là "chờ thanh toán", tiền mặt thì không', () {
      expect(OrderRules.awaitingPayment('Pending', 'PayOS', 'Unpaid'), isTrue);
      expect(OrderRules.awaitingPayment('Pending', 'Cash', 'Unpaid'), isFalse);
      expect(OrderRules.awaitingPayment('Pending', 'PayOS', 'Paid'), isFalse);
      expect(OrderRules.awaitingPayment('Cancelled', 'PayOS', 'Unpaid'), isFalse);
    });
    test('GB-22: chỉ huỷ khi Pending/Accepted', () {
      expect(OrderRules.canCancel(OrderDetail.fromJson(orderDetailJson(status: 'Pending', driver: false))), isTrue);
      expect(OrderRules.canCancel(OrderDetail.fromJson(orderDetailJson(status: 'Accepted'))), isTrue);
      expect(OrderRules.canCancel(OrderDetail.fromJson(orderDetailJson(status: 'Arrived'))), isFalse);
    });
    test('GB-18: hạn khiếu nại = lúc giao + 24 giờ', () {
      final o = OrderDetail.fromJson(orderDetailJson(deliveredAt: '2026-11-04T17:00:00Z'));
      expect(OrderRules.complaintDeadline(o), DateTime.utc(2026, 11, 5, 17).toLocal());
    });
    test('GB-26: duyệt ảnh khi PickedUp + Pending', () {
      expect(OrderRules.pickupReviewPending(OrderDetail.fromJson(orderDetailJson(status: 'PickedUp', proofStatus: 'Pending'))), isTrue);
      expect(OrderRules.pickupReviewPending(OrderDetail.fromJson(orderDetailJson(status: 'PickedUp', proofStatus: 'Rejected'))), isFalse);
    });
    test('khiếu nại đã đóng: không tính khiếu nại mở, có tính đã đóng', () {
      MyRefund r(String source, String status) => MyRefund(id: 1, orderId: 8, sourceType: source, status: status, requestedAmount: 1, approvedAmount: null, decisionReason: null, waitingForYourReply: false, createdAt: DateTime(2026));
      expect(OrderRules.hasClosedComplaint([r('Complaint', 'Rejected')]), isTrue);
      expect(OrderRules.hasClosedComplaint([r('Complaint', 'Withdrawn')]), isTrue);
      expect(OrderRules.hasClosedComplaint([r('Complaint', 'Requested')]), isFalse);
      expect(OrderRules.hasClosedComplaint([r('Complaint', 'Approved')]), isFalse);
      expect(OrderRules.hasClosedComplaint([r('Incident', 'Processed')]), isFalse);
    });
    test('khiếu nại mở và rút yêu cầu', () {
      MyRefund r(String source, String status) => MyRefund(
        id: 1,
        orderId: 8,
        sourceType: source,
        status: status,
        requestedAmount: 1,
        approvedAmount: null,
        decisionReason: null,
        waitingForYourReply: false,
        createdAt: DateTime(2026),
      );
      expect(OrderRules.hasOpenComplaint([r('Complaint', 'Requested')]), isTrue);
      expect(OrderRules.hasOpenComplaint([r('Complaint', 'Processed'), r('Incident', 'Requested')]), isFalse);
      expect(OrderRules.canWithdrawRefund(r('Cancellation', 'Requested')), isFalse);
      expect(OrderRules.canWithdrawRefund(r('Complaint', 'Requested')), isTrue);
    });
  });

  group('GB-10 VehicleType.canCarry', () {
    const van = VehicleType(id: 1, name: 'Xe van', maxLoadWeightKg: 500, bedLengthCm: 170, bedWidthCm: 120, bedHeightCm: 120, baseFare: 50000, pricePerKm: 10000, minimumFare: 80000);
    test('vượt tải trọng thì không chở', () => expect(van.canCarry(600, 50, 50, 50), isFalse));
    test('món lớn nhất được xoay để lọt thùng', () {
      expect(van.canCarry(100, 120, 165, 60), isTrue);
      expect(van.canCarry(100, 180, 60, 50), isFalse);
    });
  });

  group('InputRules', () {
    test('số điện thoại và mật khẩu', () {
      expect(InputRules.phone('0911222333'), isTrue);
      expect(InputRules.phone('+84911222333'), isTrue);
      expect(InputRules.phone('123'), isFalse);
      expect(InputRules.password('1234567'), isFalse);
      expect(InputRules.password('ModMove@123'), isTrue);
    });
  });

  // DECISIONS 7.2: tài xế mới tới chỗ xe cũ khi đơn đổi tài xế sau lúc hàng đã lên xe (cùng điều kiện BE HandoverPoint).
  group('reassignedAfterPickup', () {
    const proof = {'pickupPhotoUrls': <String>[], 'proofStatus': 'Pending', 'pickupSubmissionCount': 0, 'rejectionReason': null, 'deliveryPhotoUrl': null, 'deliveredAt': null};
    Map<String, dynamic> step(String? from, String to, String by) =>
        {'fromStatus': from, 'toStatus': to, 'changedByRole': by, 'note': null, 'changedAt': '2026-11-30T08:00:00Z'};
    OrderDetail order({String status = 'Accepted', Object? withProof = proof, List<Map<String, dynamic>>? history}) => OrderDetail.fromJson({
          ...orderDetailJson(status: status),
          'proof': withProof,
          'history': history ?? [step('Pending', 'Accepted', 'Driver'), step('InTransit', 'Accepted', 'Dispatcher')],
        });

    test('Dispatcher đưa đơn đang chạy về Accepted và đã có ảnh lấy hàng → bàn giao', () {
      expect(order().reassignedAfterPickup, isTrue);
      expect(order(status: 'Arrived').reassignedAfterPickup, isTrue);
    });
    test('chưa có ảnh lấy hàng → về điểm lấy ban đầu', () {
      expect(order(withProof: null).reassignedAfterPickup, isFalse);
    });
    test('Dispatcher gán đơn Pending không phải đổi tài xế', () {
      expect(order(history: [step('Pending', 'Accepted', 'Dispatcher')]).reassignedAfterPickup, isFalse);
    });
    test('đơn đã đi tiếp sang PickedUp thì hết bàn giao', () {
      expect(order(status: 'PickedUp').reassignedAfterPickup, isFalse);
    });
  });

  group('tổng quan đánh giá của khách (SRS 1.11)', () {
    test('tính từ danh sách', () {
      final o = ratingOverview([5, 4, 5, 1]);
      expect(o.total, 4);
      expect(o.average, 3.75);
      expect(o.distribution, [2, 1, 0, 0, 1]);
      final empty = ratingOverview(const []);
      expect((empty.total, empty.average), (0, null));
      expect(empty.distribution, [0, 0, 0, 0, 0]);
    });

    testWidgets('chưa đánh giá lần nào: hiện — và 0 đánh giá', (tester) async {
      final o = ratingOverview(const []);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: RatingOverviewCard(average: o.average, total: o.total, distribution: o.distribution)),
        ),
      );
      expect(find.text('—'), findsOneWidget);
      expect(find.text('0 đánh giá'), findsOneWidget);
    });
  });

  group('bộ lọc "Đơn hàng của tôi" (SRS 1.7)', () {
    late Map<String, String> last;
    late OrdersCubit cubit;
    setUp(() {
      last = {};
      final client = MockClient((req) async {
        last = req.url.queryParameters;
        return http.Response(jsonEncode(paged([])), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      });
      final api = ApiClient(
        sessions: MemorySessionStore(
          const Session(accessToken: 'a', refreshToken: 'r', userId: 3, fullName: 'Khách', role: 'Customer'),
        ),
        baseUrl: 'http://api',
        client: client,
      );
      cubit = OrdersCubit(CustomerApi(api));
    });
    tearDown(() => cubit.close());

    test('lọc đơn gửi đúng tham số cho BE, xoá lọc thì bỏ hết', () async {
      await cubit.load(
        filters: OrderFilters(status: 'InTransit', from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 9), receiverPhone: '090 123 4567'),
      );
      expect(last, containsPair('status', 'InTransit'));
      expect(last, containsPair('fromDate', '2026-12-01'));
      expect(last, containsPair('toDate', '2026-12-09'));
      expect(last, containsPair('receiverPhone', '0901234567'));
      expect(cubit.state.filters.count, 3);
      await cubit.load(view: 'History');
      expect(last, containsPair('view', 'History'));
      expect(last, containsPair('status', 'InTransit')); // đổi tab vẫn giữ bộ lọc
      await cubit.clearFilters();
      for (final k in ['status', 'fromDate', 'toDate', 'receiverPhone']) {
        expect(last.containsKey(k), isFalse, reason: k);
      }
      expect(cubit.state.filters.isEmpty, isTrue);
    });
  });
}
