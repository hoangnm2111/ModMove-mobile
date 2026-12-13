import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modmove_mobile/core/network/api_client.dart';
import 'package:modmove_mobile/core/network/api_exception.dart';
import 'package:modmove_mobile/core/session/session_store.dart';
import 'package:modmove_mobile/features/driver_trip/data/driver_api.dart';
import 'package:modmove_mobile/features/driver_trip/data/driver_location_source.dart';
import 'package:modmove_mobile/features/driver_trip/data/repositories/api_driver_trip_repository.dart';
import 'package:modmove_mobile/features/driver_trip/domain/entities/trip_models.dart';
import 'package:modmove_mobile/features/driver_trip/domain/repositories/driver_trip_repository.dart';
import 'package:modmove_mobile/features/onboarding/data/repositories/backend_driver_repository.dart';
import 'package:modmove_mobile/features/onboarding/domain/entities/driver_application.dart';
import 'package:modmove_mobile/features/onboarding/domain/repositories/driver_repository.dart';
import 'package:modmove_mobile/features/onboarding/domain/usecases/driver_usecases.dart';
import 'package:modmove_mobile/features/onboarding/presentation/controllers/driver_controller.dart';
import 'package:modmove_mobile/features/onboarding/presentation/screens/verification_screen.dart';

/// Máy chủ giả trả đúng hình dạng JSON của ModMove.WebApi (docs/api/README.md),
/// để kiểm tra phần ánh xạ + quy trình mà không cần BE chạy.
class FakeBackend {
  FakeBackend({this.profileApproval = 'Approved'});
  final String profileApproval;
  final requests = <String>[];
  final bodies = <String, Object?>{};
  String orderStatus = 'Pending';
  String proofStatus = 'Pending';
  bool online = true;
  bool gpsStale = false; // BE: không có điểm GPS hơn 5 phút (GB-39)
  bool paid = false;
  bool activeGone = false;
  final incidents = <Map<String, Object?>>[];

  /// URL mà POST /driver/uploads trả về lần tới (mặc định: ảnh POD cố định).
  String Function()? nextUploadUrl;

  /// BE từ chối mọi lần tải ảnh lên.
  bool uploadFails = false;

  /// Số ảnh giấy tờ trong hồ sơ: 5 = hồ sơ cũ chưa có ảnh CCCD, 7 = đủ.
  int documentCount = 5;

  /// Trường thêm vào chi tiết chuyến (ví dụ người gửi, ghi chú); mặc định trống như đơn đặt trước khi có người gửi.
  Map<String, Object?> tripExtra = {};
  Map<String, Object?> matchingExtra = {}; // ghi đè lên chi tiết đơn gần bạn (vd canAccept/ineligibleReason)

  /// Kết quả POST /driver/wallet/withdrawals (WithdrawalCreatedResponse).
  Map<String, Object?> withdrawResult = {
    'transactionId': 1,
    'amount': 1000,
    'depositBelowRequired': false,
    'depositBalanceAfter': 500000,
    'transactionStatus': 'Pending',
  };

  /// Danh sách chuyến của kỳ trong GET /driver/wallet/earnings (DriverOrderEarningItem).
  List<Map<String, Object?>> earningItems = [
    {
      'orderId': 10,
      'orderCode': 'MMDEMO010',
      'pickupAddress': '12 Nguyễn Huệ',
      'dropoffAddress': '45 Lê Văn Việt',
      'paymentMethod': 'PayOS',
      'distanceFee': 180000,
      'serviceFee': 50000,
      'discountAmount': 20000,
      'totalFee': 210000,
      'commissionRate': 0.1,
      'commissionAmount': 21000,
      'driverEarning': 189000,
      'completedAt': '2026-11-04T15:05:39+00:00',
    },
  ];

  static const _trip = {
    'id': 7,
    'orderCode': 'MM20261110007',
    'pickupAddress': '12 Nguyễn Huệ, Quận 1',
    'pickupLatitude': 10.7769,
    'pickupLongitude': 106.7009,
    'dropoffAddress': '45 Lê Văn Việt, Thủ Đức',
    'dropoffLatitude': 10.8473,
    'dropoffLongitude': 106.7819,
    'vehicleTypeName': 'Xe van 500kg',
    'estimatedDistanceKm': 12.4,
    'estimatedDurationMin': 35,
    'customerName': 'Khách hàng Demo',
    'customerPhone': '0900000003',
    'totalFee': 195000.0,
    'commissionAmount': 19500,
    'paymentMethod': 'Cash',
    'payerRole': 'Sender',
    'createdAt': '2026-11-10T13:00:00+00:00',
    'cargo': {'quantity': 3, 'weightKg': 120.0},
  };

  Map<String, Object?> get tripJson => {
    ..._trip,
    ...tripExtra,
    'orderStatus': orderStatus,
    'incidents': incidents,
    'paymentStatus': paid ? 'Paid' : 'Pending',
    'proof': orderStatus == 'Pending' || orderStatus == 'Accepted' || orderStatus == 'Arrived'
        ? null
        : {
            'pickupPhotoUrls': ['https://x/1.jpg', 'https://x/2.jpg'],
            'proofStatus': proofStatus,
          },
    'statusHistories': [
      {'fromStatus': 'Pending', 'toStatus': 'Accepted', 'changedAt': '2026-11-10T13:05:00+00:00'},
    ],
  };

  Future<http.Response> handle(http.Request request) async {
    final key = '${request.method} ${request.url.path.replaceFirst('/api', '')}'.toLowerCase();
    requests.add(key);
    if ((request.headers['content-type'] ?? '').contains('json') && request.body.isNotEmpty) bodies[key] = jsonDecode(request.body);
    http.Response json(Object body, [int code = 200]) =>
        http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json; charset=utf-8'});
    switch (key) {
      case 'get /driver/status':
        return json({
          'hasProfile': true,
          'approvalStatus': profileApproval,
          'isOnline': online,
          'vehicleTypeId': 1,
          'licensePlate': '51C-222.22',
          'depositBalance': 500000.0,
          'earningsBalance': 120000.0,
          'activeOrderId': orderStatus == 'Pending' ? null : 7,
          'isGpsStale': gpsStale,
        });
      case 'get /driver/profile':
        return json({
          'fullName': 'Tài xế Thay thế',
          'phoneNumber': '0900000005',
          'hasProfile': true,
          'vehicle': {
            'vehicleTypeName': 'Xe van 500kg',
            'licensePlate': '51C-222.22',
            'maxLoadWeightKg': 500.0,
            'cargoBedLengthCm': 170,
            'cargoBedWidthCm': 120,
            'cargoBedHeightCm': 120,
          },
        });
      case 'get /driver/onboarding/status':
        return json({
          'hasApplication': true,
          'canSubmit': false,
          'profileApprovalStatus': 'Approved',
          'latestVersionNumber': 1,
          'submittedAt': '2026-11-04T16:05:39+07:00',
          'reviewedAt': '2026-11-09T15:45:32+07:00',
          'vehicleTypeId': 1,
          'vehicleTypeName': 'Xe van 500kg',
          'licensePlate': '51C-222.22',
          'maxLoadWeightKg': 500.0,
          'documentUrls': [for (var i = 1; i <= documentCount; i++) 'https://res.cloudinary.com/demo/image/upload/$i.jpg'],
          'rejectionReasons': null,
          'rejectedItems': profileApproval == 'Rejected'
              ? [
                  {'key': 'LicenseFront', 'reason': 'Ảnh mờ'},
                  {'key': 'VehicleInfo', 'reason': 'Biển số sai'},
                ]
              : null,
        });
      case 'post /driver/onboarding/resubmit':
        return json({'id': 100}, 201);
      case 'patch /driver/online-status':
        online = (bodies[key] as Map)['isOnline'] == true;
        return http.Response('', 204);
      case 'post /driver/onboarding':
        return json({'id': 99}, 201);
      case 'delete /driver/account':
        return http.Response('', 204);
      case 'post /driver/location':
        return http.Response('', 204);
      case 'get /driver/wallet/earnings':
        return json({
          'completedTrips': 2,
          'grossFares': 390000,
          'totalCommission': 39000,
          'netEarnings': 351000,
          'orders': {'items': earningItems, 'pageNumber': 1, 'hasNextPage': false},
        });
      case 'post /driver/wallet/withdrawals':
        return json(withdrawResult, 201);
      case 'get /driver/matching/orders':
        return json(
          orderStatus != 'Pending'
              ? []
              : [
                  {
                    'orderId': 7,
                    'orderCode': 'MM20261110007',
                    'pickupAddress': '12 Nguyễn Huệ, Quận 1',
                    'pickupLatitude': 10.7769,
                    'pickupLongitude': 106.7009,
                    'dropoffAddress': '45 Lê Văn Việt, Thủ Đức',
                    'dropoffLatitude': 10.8473,
                    'dropoffLongitude': 106.7819,
                    'distanceToPickupKm': 0.4,
                    'estimatedDistanceKm': 12.4,
                    'estimatedDurationMin': 35,
                    'totalFee': 195000.0,
                    'commissionAmount': 19500,
                    'driverEarning': 175500.0,
                    'paymentMethod': 'Cash',
                    'payerRole': 'Sender',
                    'cargoQuantity': 3,
                    'cargoWeightKg': 120.0,
                    'createdAt': '2026-11-10T13:00:00+00:00',
                  },
                ],
        );
      case 'get /driver/matching/orders/7':
        return json({
          'orderId': 7,
          'orderCode': 'MM20261110007',
          'pickupAddress': '12 Nguyễn Huệ, Quận 1',
          'pickupLatitude': 10.7769,
          'pickupLongitude': 106.7009,
          'dropoffAddress': '45 Lê Văn Việt, Thủ Đức',
          'dropoffLatitude': 10.8473,
          'dropoffLongitude': 106.7819,
          'totalFee': 195000.0,
          'commissionAmount': 19500,
          'paymentMethod': 'Cash',
          'payerRole': 'Sender',
          'cargo': {'quantity': 3, 'weightKg': 120.0},
          'canAccept': true,
          'ineligibleReason': null,
          'matchingExpiresAt': DateTime.now().add(const Duration(minutes: 9)).toUtc().toIso8601String(),
          ...matchingExtra,
        });
      case 'post /driver/matching/orders/7/accept':
        orderStatus = 'Accepted';
        return http.Response('', 204);
      case 'get /driver/trips/active':
        return orderStatus == 'Pending' || activeGone ? http.Response('', 204) : json(tripJson);
      case 'get /driver/trips/7':
        return json(tripJson);
      case 'post /driver/incidents':
        final body = bodies[key] as Map;
        incidents.add({
          'id': 21,
          'incidentType': body['incidentType'],
          'description': body['description'],
          'photoUrls': body['photoUrls'] ?? [],
          'reportedByYou': true,
          'resolutionStatus': 'Open',
          'resolutionDecision': null,
          'resolutionNote': null,
          'createdAt': '2026-11-11T14:00:00+00:00',
          'resolvedAt': null,
        });
        return json({'incidentId': 21}, 201);
      case 'get /driver/incidents':
        return json({
          'items': [for (final i in incidents) {...i, 'orderId': 7, 'orderCode': 'MM20261110007'}],
          'pageNumber': 1,
          'hasNextPage': false,
        });
      case 'post /driver/trips/7/arrive':
        if (incidents.any((i) => i['reportedByYou'] == true && (i['resolutionStatus'] == 'Open' || i['resolutionStatus'] == 'InProgress'))) {
          return json({'status': 422, 'title': 'Unprocessable', 'code': 'INCIDENT_PENDING'}, 422);
        }
        orderStatus = 'Arrived';
        return http.Response('', 204);
      case 'post /driver/trips/7/collect-cash':
        paid = true;
        return http.Response('', 204);
      case 'post /driver/trips/7/arrive-dropoff':
        return http.Response('', 204);
      case 'post /driver/trips/7/deliver':
        orderStatus = 'Delivered';
        return http.Response('', 204);
      case 'post /driver/uploads':
        if (uploadFails) return _problem(422, 'UPLOAD_FAILED');
        return json({'url': nextUploadUrl?.call() ?? 'https://res.cloudinary.com/demo/image/upload/pod.jpg'});
      case 'get /driver/wallet':
        return json({
          'walletStatus': 'Active',
          'depositBalance': 500000.0,
          'earningsBalance': 120000.0,
          'walletTotal': 620000.0,
          'missingDepositAmount': 0,
          'maxWithdrawableAmount': 620000.0,
          'requiredDeposit': 200000,
          'canReceiveOrders': true,
          'hasActiveOrder': false,
          'hasPendingWithdrawal': false,
          'pendingWithdrawalAmount': 0.0,
          'bankAccount': {'bankName': 'Vietcombank', 'bankAccountNumber': '0900000005', 'bankAccountHolder': 'TÀI XẾ THAY THẾ'},
        });
      case 'get /driver/wallet/transactions':
        return json({
          'items': [
            {'id': 9, 'transactionType': 'TripEarning', 'amount': 252000.0, 'balanceAfter': 845000.0, 'transactionStatus': 'Completed', 'orderCode': 'MMDEMO008', 'createdAt': '2026-11-09T15:55:48+00:00'},
            {'id': 8, 'transactionType': 'CommissionDeduction', 'amount': 20000.0, 'earningsAmount': 0, 'depositAmount': 20000, 'balanceAfter': 480000.0, 'transactionStatus': 'Completed', 'orderCode': 'MMDEMO007', 'createdAt': '2026-11-09T15:39:27+00:00'},
            {'id': 7, 'transactionType': 'DepositRefill', 'amount': 30000.0, 'earningsAmount': 30000, 'depositAmount': 30000, 'balanceAfter': 500000.0, 'transactionStatus': 'Completed', 'orderCode': null, 'createdAt': '2026-11-09T15:30:00+00:00'},
          ],
          'pageNumber': 1,
          'hasNextPage': false,
        });
      case 'get /driver/wallet/withdrawals':
        return json({'items': [], 'pageNumber': 1, 'hasNextPage': false});
      case 'get /driver/trips':
        return json({
          'items': [
            {'id': 10, 'orderCode': 'MMDEMO010', 'orderStatus': 'Completed', 'pickupAddress': '12 Nguyễn Huệ', 'dropoffAddress': '45 Lê Văn Việt', 'totalFee': 210000.0, 'commissionAmount': 21000.0, 'driverEarning': 189000.0, 'paymentMethod': 'PayOS', 'customerName': 'Khách hàng Demo', 'completedAt': '2026-11-04T15:05:39+00:00'},
          ],
          'pageNumber': 1,
          'hasNextPage': false,
        });
      case 'get /driver/ratings':
        return json({
          'averageStars': 3.5,
          'totalRatings': 2,
          'fiveStarCount': 1,
          'fourStarCount': 0,
          'threeStarCount': 0,
          'twoStarCount': 1,
          'oneStarCount': 0,
          'reviews': {
            'items': [
              {'id': 2, 'orderId': 7, 'orderCode': 'MMDEMO007', 'ratingStars': 5, 'reviewComment': 'Giao nhanh, thân thiện', 'customerName': 'Khách hàng Demo', 'createdAt': '2026-11-09T15:39:43+00:00'},
            ],
            'pageNumber': 1,
            'hasNextPage': false,
          },
        });
      case 'post /driver/trips/7/pickup':
        // DECISIONS 6.3: BE cho chạy luôn, khách không duyệt ảnh.
        orderStatus = 'InTransit';
        proofStatus = 'Verified';
        return http.Response('', 204);
    }
    return json({'status': 404, 'title': 'Not found', 'code': 'NOT_FOUND'}, 404);
  }
}

final _png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 0, 0]);

/// Nguồn ảnh giả: luôn trả đúng một ảnh, như khi tài xế chọn ảnh từ thư viện.
class _OnePhoto implements DocumentPhotoRepository {
  const _OnePhoto(this.photo);
  final SelectedPhoto photo;
  @override
  Future<SelectedPhoto?> pick(PhotoSource source) async => photo;
}

class _FixedLocation implements DriverLocationSource {
  const _FixedLocation([this.point = const GeoPoint(10.7769, 106.7009)]);
  final GeoPoint point;
  GpsSample get _sample => GpsSample(point, at: DateTime.now());
  @override
  Future<GpsSample?> current() async => _sample;
  @override
  Stream<GpsSample> watch() => Stream.value(_sample);
}

/// Nguồn GPS có điều khiển: `emit` phát một điểm như `Geolocator.getPositionStream`.
class _Gps implements DriverLocationSource {
  final _stream = StreamController<GpsSample>.broadcast(sync: true);
  bool get watching => _stream.hasListener;
  void emit(GeoPoint point, {required DateTime at, double? accuracy, bool mocked = false}) =>
      _stream.add(GpsSample(point, accuracy: accuracy, isMocked: mocked, at: at));
  @override
  Future<GpsSample?> current() async => GpsSample(const GeoPoint(10.7769, 106.7009), at: DateTime.now());
  @override
  Stream<GpsSample> watch() => _stream.stream;
}

http.Response _problem(int status, String code) =>
    http.Response(jsonEncode({'status': status, 'title': 'x', 'code': code}), status, headers: {'content-type': 'application/json'});

/// Tài xế Online trên BE giả, nguồn GPS điều khiển được; `location` ghi đè phản hồi của POST /driver/location.
class _Lab {
  _Lab({DateTime Function()? clock}) {
    final client = MockClient((r) async {
      if (r.method == 'POST' && r.url.path.endsWith('/driver/location')) {
        calls++;
        final reply = location;
        if (reply != null) return reply(r);
        delivered.add((jsonDecode(r.body) as Map).cast<String, Object?>());
      }
      return backend.handle(r);
    });
    final sessions = MemorySessionStore(
      const Session(accessToken: 'a', refreshToken: 'r', userId: 5, fullName: 'Tài xế', role: 'Driver'),
    );
    repo = ApiDriverTripRepository(
      api: DriverApi(ApiClient(sessions: sessions, client: client, baseUrl: 'http://test/api')),
      location: gps,
      access: const DriverAccess(approved: true, active: true),
      pollInterval: const Duration(hours: 1),
      clock: clock,
    );
  }
  final backend = FakeBackend();
  final gps = _Gps();
  final delivered = <Map<String, Object?>>[];
  Future<http.Response> Function(http.Request)? location;
  int calls = 0;
  late final ApiDriverTripRepository repo;

  /// Đăng nhập + một vòng đồng bộ đầu: BE báo Online nên app bắt đầu nghe GPS.
  static Future<_Lab> start({DateTime Function()? clock}) async {
    final lab = _Lab(clock: clock);
    lab.repo.onSessionChanged(isDriver: true);
    await lab.repo.refresh();
    addTearDown(lab.repo.close);
    return lab;
  }
}

({DriverApi api, FakeBackend backend}) _setup({String profileApproval = 'Approved'}) {
  final backend = FakeBackend(profileApproval: profileApproval);
  final client = MockClient(backend.handle);
  final sessions = MemorySessionStore(
    const Session(accessToken: 'a', refreshToken: 'r', userId: 5, fullName: 'Tài xế', role: 'Driver'),
  );
  return (api: DriverApi(ApiClient(sessions: sessions, client: client, baseUrl: 'http://test/api')), backend: backend);
}

void main() {
  test('hồ sơ tài xế được đọc từ BE: duyệt, xe, 7 loại ảnh (hồ sơ cũ 5 ảnh thì thiếu CCCD), kích thước thùng', () async {
    final env = _setup();
    final repository = BackendDriverRepository(api: env.api);
    final app = await repository.refresh();
    expect(app.status, ApprovalStatus.approved);
    expect(app.canGoOnline, isTrue);
    expect(app.online, isTrue);
    expect(app.fields['plate'], '51C-222.22');
    expect(app.fields['payload'], '500');
    expect(app.fields['length'], '1,7');
    expect(app.fields['vehicleTypeId'], '1');
    expect(app.documents.length, 7);
    expect(app.documents[DocumentKind.vehicle]!.remoteReference, startsWith('https://'));
    expect(app.documents[DocumentKind.citizenIdFront]!.hasImage, isFalse);
    expect(app.documents[DocumentKind.licenseFront]!.remoteReference, startsWith('https://'));
    expect(app.version, 1);
  });

  test('hồ sơ tài xế bị từ chối ở BE thì app không cho online', () async {
    final env = _setup(profileApproval: 'Rejected');
    final app = await BackendDriverRepository(api: env.api).refresh();
    expect(app.status, ApprovalStatus.rejected);
    expect(app.canGoOnline, isFalse);
  });

  test('hồ sơ bị từ chối: đọc mục bị từ chối theo khoá của BE và chỉ nộp lại các mục đó', () async {
    final env = _setup(profileApproval: 'Rejected');
    final repository = BackendDriverRepository(api: env.api);
    final app = await repository.refresh();
    expect(app.documents[DocumentKind.licenseFront]!.rejectionReason, 'Ảnh mờ');
    expect(app.documents[DocumentKind.licenseBack]!.rejectionReason, isNull);
    expect(app.vehicleRejected, isTrue);

    final fixed = DriverApplication(
      status: app.status,
      fields: {...app.fields, 'vehicleTypeId': '1', 'plate': '51C-333.33', 'payload': '500'},
      documents: {
        ...app.documents,
        DocumentKind.licenseFront: const VerificationDocument(remoteReference: 'https://res.cloudinary.com/demo/new-front.jpg', rejectionReason: 'Ảnh mờ', replaced: true),
      },
      vehicleRejected: app.vehicleRejected,
    );
    await repository.submit(fixed);
    expect(env.backend.requests, contains('post /driver/onboarding/resubmit'));
    expect(env.backend.requests, isNot(contains('post /driver/onboarding')));
    final body = env.backend.bodies['post /driver/onboarding/resubmit'] as Map;
    expect(body['items'], [
      {'key': 'LicenseFront', 'url': 'https://res.cloudinary.com/demo/new-front.jpg'},
    ]);
    expect((body['vehicle'] as Map)['licensePlate'], '51C-333.33');
  });

  group('nộp lại hồ sơ bị từ chối qua controller (đúng cách app dùng: chọn ảnh → tải lên → gửi)', () {
    final png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);

    Future<(DriverController, FakeBackend)> start({String plate = '51C-333.33'}) async {
      final env = _setup(profileApproval: 'Rejected');
      env.backend.documentCount = 7;
      var n = 0;
      env.backend.nextUploadUrl = () => 'https://res.cloudinary.com/demo/image/authenticated/new-${++n}.jpg';
      final repository = BackendDriverRepository(api: env.api);
      await repository.refresh(); // nạp hồ sơ bị từ chối: GPLX mặt trước + thông tin xe
      final photos = _OnePhoto(SelectedPhoto('gplx-moi.png', png));
      final controller = DriverController(
        loadApplication: GetDriverApplication(repository),
        submitApplication: SubmitDriverApplication(repository, requireUploadedDocuments: true),
        pickPhoto: PickDocumentPhoto(photos),
        profile: ManageDriverProfile(repository),
      );
      addTearDown(controller.close);
      controller.fields['plate'] = plate;
      return (controller, env.backend);
    }

    test('thay ảnh bị từ chối rồi nộp lại: gửi đúng ảnh mới của mục đó và thông tin xe', () async {
      final (controller, backend) = await start();

      expect(await controller.pickDocument(DocumentKind.licenseFront, PhotoSource.gallery), isNull);
      final front = controller.documents[DocumentKind.licenseFront]!;
      expect(front.rejectionReason, 'Ảnh mờ', reason: 'lý do từ chối không được mất sau khi tải ảnh mới lên');
      expect(front.replaced, isTrue);
      expect(controller.missingDocuments(), isNot(contains(DocumentKind.licenseFront)));

      expect(await controller.submit(), isNull);

      expect(backend.requests.where((r) => r.contains('onboarding')), contains('post /driver/onboarding/resubmit'));
      final body = backend.bodies['post /driver/onboarding/resubmit'] as Map;
      expect(body['items'], [
        {'key': 'LicenseFront', 'url': front.remoteReference},
      ]);
      expect((body['vehicle'] as Map)['licensePlate'], '51C-333.33');
    });

    test('chưa thay ảnh bị từ chối thì bị chặn trước khi gửi, không gọi BE', () async {
      final (controller, backend) = await start();

      expect(controller.missingDocuments(), contains(DocumentKind.licenseFront));
      await controller.submit();

      expect(backend.requests, isNot(contains('post /driver/onboarding/resubmit')));
    });

    test('tải ảnh lên lỗi thì ảnh chưa được coi là đã thay: vẫn bị chặn', () async {
      final (controller, backend) = await start();
      backend.uploadFails = true;

      expect(await controller.pickDocument(DocumentKind.licenseFront, PhotoSource.gallery), isNotNull);

      expect(controller.documents[DocumentKind.licenseFront]!.replaced, isFalse);
      expect(controller.missingDocuments(), contains(DocumentKind.licenseFront));
    });
  });

  test('nộp hồ sơ lần đầu không gửi số CCCD và số giấy phép', () async {
    final env = _setup();
    final docs = {for (final kind in DocumentKind.values) kind: VerificationDocument(remoteReference: 'https://res.cloudinary.com/demo/${kind.name}.jpg')};
    final draft = DriverApplication(status: ApprovalStatus.draft, fields: const {'vehicleTypeId': '1', 'plate': '51c-222.22', 'payload': '500'}, documents: docs);
    await BackendDriverRepository(api: env.api, cached: draft).submit(draft);
    final body = env.backend.bodies['post /driver/onboarding'] as Map;
    expect(body.containsKey('citizenIdNumber'), isFalse);
    expect(body.containsKey('driverLicenseNumber'), isFalse);
  });

  test('ghép đơn → nhận đơn → đến nơi → gửi ảnh lấy hàng qua đúng endpoint BE', () async {
    final env = _setup();
    final repository = ApiDriverTripRepository(
      api: env.api,
      location: _FixedLocation(),
      access: const DriverAccess(approved: true, active: true),
      pollInterval: const Duration(hours: 1),
    );
    addTearDown(repository.close);

    repository.onSessionChanged(isDriver: true);
    await repository.refresh();
    var session = repository.current;
    expect(session.online, isTrue);
    expect(session.deposit, 500000);
    expect(session.earnings, 120000);
    expect(session.shift.completed, 2);
    expect(session.jobs, hasLength(1));
    final job = session.jobs.single;
    expect(job.id, '7');
    expect(job.label, 'MM20261110007');
    expect(job.payment, PaymentMethod.cashSender);
    expect(job.weightKg, 120);
    expect(job.net, 175500);
    expect(env.backend.requests, contains('post /driver/location'));

    await repository.openOffer('7');
    // K-02: không còn cửa sổ 30 giây; hạn là hạn ghép đơn của BE (tối đa 10 phút)
    expect(repository.current.offer!.remainingAt(repository.now), greaterThan(30));
    await repository.acceptOffer('7');
    session = repository.current;
    expect(session.trip!.stage, TripStage.accepted);
    expect(session.jobs, isEmpty);

    await repository.arrive();
    expect(repository.current.trip!.stage, TripStage.arrived);
    expect(repository.current.trip!.editable, isTrue);

    await repository.submitInspection(
      evidence: const [
        UploadedEvidence(CargoPhotoKind.overall, 'https://x/1.jpg'),
        UploadedEvidence(CargoPhotoKind.secured, 'https://x/2.jpg'),
      ],
      checklist: const [true, true, true, true],
      note: '',
      cashCollected: true,
    );
    // Đơn tiền mặt do người gửi trả: thu tiền trước khi gửi ảnh.
    expect(env.backend.requests, containsAllInOrder(['post /driver/trips/7/collect-cash', 'post /driver/trips/7/pickup']));
    expect((env.backend.bodies['post /driver/trips/7/pickup'] as Map)['photoUrls'], ['https://x/1.jpg', 'https://x/2.jpg']);
    final trip = repository.current.trip!;
    // DECISIONS 6.3: gửi ảnh xong là chạy luôn, khách không duyệt.
    expect(trip.stage, TripStage.inTransit);
    expect(trip.editable, isFalse);

    // Giai đoạn giao hàng: báo đến điểm giao -> ảnh POD -> hoàn tất (tiền mặt đã thu lúc lấy hàng).
    await repository.arriveDropoff();
    expect(env.backend.requests, contains('post /driver/trips/7/arrive-dropoff'));
    await repository.deliver(CargoPhoto(kind: CargoPhotoKind.overall, name: 'pod.png', bytes: _png));
    expect(env.backend.requests, containsAllInOrder(['post /driver/uploads', 'post /driver/trips/7/deliver']));
    expect((env.backend.bodies['post /driver/trips/7/deliver'] as Map)['deliveryPhotoUrl'], contains('pod.jpg'));
    expect(repository.current.trip, isNull);
    expect(repository.current.notice, contains('MM20261110007'));
  });

  test('thiếu ảnh lấy hàng thì báo lỗi, không gọi BE (GB-11, DECISIONS 6.3)', () async {
    final env = _setup();
    final repository = ApiDriverTripRepository(
      api: env.api,
      location: _FixedLocation(),
      access: const DriverAccess(approved: true, active: true),
      pollInterval: const Duration(hours: 1),
    );
    addTearDown(repository.close);
    repository.onSessionChanged(isDriver: true);
    await repository.refresh();
    await repository.openOffer('7');
    await repository.acceptOffer('7');
    await repository.arrive();
    expect(repository.current.trip!.job.requiredPickupPhotos, 2);

    for (final evidence in [const <UploadedEvidence>[], const [UploadedEvidence(CargoPhotoKind.overall, 'https://x/1.jpg')]]) {
      await expectLater(
        repository.submitInspection(evidence: evidence, checklist: const [true, true, true, true], note: '', cashCollected: true),
        throwsA(isA<TripFailure>().having((e) => e.message, 'message', contains('hụp ít nhất 2 ảnh'))),
      );
    }
    expect(env.backend.requests, isNot(contains('post /driver/trips/7/pickup')));
  });

  test('chi tiết chuyến có loại hàng và kích thước khách khai', () async {
    final env = _setup();
    env.backend.tripExtra = {
      'cargo': {'quantity': 2, 'weightKg': 500.0, 'cargoTypeName': 'Đồ nội thất', 'lengthCm': 100, 'widthCm': 130, 'heightCm': 100},
    };
    final repository = ApiDriverTripRepository(
      api: env.api,
      location: _FixedLocation(),
      access: const DriverAccess(approved: true, active: true),
      pollInterval: const Duration(hours: 1),
    );
    addTearDown(repository.close);
    repository.onSessionChanged(isDriver: true);
    await repository.refresh();
    await repository.openOffer('7');
    await repository.acceptOffer('7');

    final job = repository.current.trip!.job;
    expect(job.cargoName, 'Đồ nội thất');
    expect(job.cargoSize, 'Dài 100 × Rộng 130 × Cao 100 cm');
    expect((job.boxes, job.weightKg), (2, 500));
    expect(job.requiredPickupPhotos, 2);
  });

  Future<ApiDriverTripRepository> acceptedTrip(({DriverApi api, FakeBackend backend}) env) async {
    final repository = ApiDriverTripRepository(
      api: env.api,
      location: _FixedLocation(),
      access: const DriverAccess(approved: true, active: true),
      pollInterval: const Duration(hours: 1),
    );
    addTearDown(repository.close);
    repository.onSessionChanged(isDriver: true);
    await repository.refresh();
    await repository.openOffer('7');
    return repository;
  }

  for (final online in [true, false]) {
    test('server báo mất GPS hơn 5 phút: ${online ? 'đang online thì cảnh báo' : 'đang offline thì không'} (GB-39)', () async {
      final env = _setup();
      env.backend.gpsStale = true;
      env.backend.online = online;
      final repository = ApiDriverTripRepository(
        api: env.api,
        location: _FixedLocation(),
        access: const DriverAccess(approved: true, active: true),
        pollInterval: const Duration(hours: 1),
      );
      addTearDown(repository.close);
      repository.onSessionChanged(isDriver: true);
      await repository.refresh();
      expect(repository.current.gpsStale, online);
    });
  }

  test('tài xế thấy ghi chú hàng của khách ở đơn gần và trong chuyến (UC-DRV-09)', () async {
    final env = _setup();
    env.backend.matchingExtra = {'specialNotes': 'Tủ gỗ • Dễ vỡ, xếp nhẹ'};
    env.backend.tripExtra = {'cargo': {'quantity': 1, 'weightKg': 80.0, 'specialNotes': 'Tủ gỗ • Dễ vỡ, xếp nhẹ'}};
    final repository = await acceptedTrip(env);
    expect(repository.current.offer!.job.cargoNotes, 'Tủ gỗ • Dễ vỡ, xếp nhẹ');
    await repository.acceptOffer('7');
    expect(repository.current.trip!.job.cargoNotes, 'Tủ gỗ • Dễ vỡ, xếp nhẹ');
  });

  test('đơn không có ghi chú hàng: cargoNotes null', () async {
    final env = _setup();
    env.backend.matchingExtra = {'specialNotes': '  '};
    final repository = await acceptedTrip(env);
    expect(repository.current.offer!.job.cargoNotes, isNull);
    await repository.acceptOffer('7');
    expect(repository.current.trip!.job.cargoNotes, isNull);
  });

  test('tài xế thấy ảnh hàng khách chụp lúc đặt đơn (GB-06)', () async {
    final env = _setup();
    env.backend.matchingExtra = {'cargoPhotoUrls': ['https://x/c1.jpg', 'https://x/c2.jpg']};
    env.backend.tripExtra = {'cargo': {'quantity': 1, 'weightKg': 80.0, 'photoUrls': ['https://x/c1.jpg']}};
    final repository = await acceptedTrip(env);
    expect(repository.current.offer!.job.cargoPhotoUrls, ['https://x/c1.jpg', 'https://x/c2.jpg']);
    await repository.acceptOffer('7');
    expect(repository.current.trip!.job.cargoPhotoUrls, ['https://x/c1.jpg']);
  });

  test('đơn không có ảnh hàng: cargoPhotoUrls rỗng', () async {
    final env = _setup();
    final repository = await acceptedTrip(env);
    expect(repository.current.offer!.job.cargoPhotoUrls, isEmpty);
    await repository.acceptOffer('7');
    expect(repository.current.trip!.job.cargoPhotoUrls, isEmpty);
  });

  test('liên hệ ở điểm lấy là người gửi; đơn cũ chưa có người gửi thì là khách đặt', () async {
    for (final withSender in [true, false]) {
      final env = _setup();
      if (withSender) env.backend.tripExtra = {'senderName': 'Chị Hoa', 'senderPhone': '0987654321', 'pickupNote': 'Cửa hầm B1', 'dropoffNote': 'Gọi trước 15 phút'};
      final repository = ApiDriverTripRepository(
        api: env.api,
        location: _FixedLocation(),
        access: const DriverAccess(approved: true, active: true),
        pollInterval: const Duration(hours: 1),
      );
      addTearDown(repository.close);
      repository.onSessionChanged(isDriver: true);
      await repository.refresh();
      await repository.openOffer('7');
      await repository.acceptOffer('7');

      final job = repository.current.trip!.job;
      expect(job.customerName, withSender ? 'Chị Hoa' : 'Khách hàng Demo');
      expect(job.customerPhone, withSender ? '0987654321' : '0900000003');
      expect(job.pickupNote, withSender ? 'Cửa hầm B1' : isNull);
      expect(job.dropoffNote, withSender ? 'Gọi trước 15 phút' : isNull);
    }
  });

  test('đổi tài xế giữa đường: điểm lấy là handoverPoint; đơn thường vẫn là điểm lấy gốc', () async {
    for (final handover in [true, false]) {
      final env = _setup();
      if (handover) env.backend.tripExtra = {'handoverPoint': {'latitude': 10.8012, 'longitude': 106.7415}};
      final repository = ApiDriverTripRepository(
        api: env.api,
        location: _FixedLocation(),
        access: const DriverAccess(approved: true, active: true),
        pollInterval: const Duration(hours: 1),
      );
      addTearDown(repository.close);
      repository.onSessionChanged(isDriver: true);
      await repository.refresh();
      await repository.openOffer('7');
      await repository.acceptOffer('7');

      final job = repository.current.trip!.job;
      final point = job.pickupPoint;
      expect((point.latitude, point.longitude), handover ? (10.8012, 106.7415) : (10.7769, 106.7009));
      // 7.2: cờ bàn giao để UI đổi nhãn; địa chỉ chữ vẫn là điểm lấy gốc để đối chiếu.
      expect(job.handover, handover);
      expect(job.pickup, isNotEmpty);
    }
  });

  test('lý do không nhận được đơn được dịch sang tiếng Việt, mã lạ giữ nguyên', () async {
    for (final (code, expected) in [
      ('OFFLINE', errorMessages['OFFLINE']!),
      ('VEHICLE_MISMATCH', errorMessages['VEHICLE_MISMATCH']!),
      ('ACTIVE_TRIP', errorMessages['ACTIVE_TRIP']!),
      ('GPS_STALE', errorMessages['GPS_STALE']!),
      ('OUT_OF_RADIUS', errorMessages['OUT_OF_RADIUS']!),
      ('INSUFFICIENT_DEPOSIT', errorMessages['INSUFFICIENT_DEPOSIT']!),
      ('MA_LA', 'MA_LA'),
    ]) {
      final env = _setup();
      env.backend.matchingExtra = {'canAccept': false, 'ineligibleReason': code};
      final repository = ApiDriverTripRepository(
        api: env.api,
        location: _FixedLocation(),
        access: const DriverAccess(approved: true, active: true),
        pollInterval: const Duration(hours: 1),
      );
      addTearDown(repository.close);
      repository.onSessionChanged(isDriver: true);
      await repository.refresh();

      await expectLater(
        repository.openOffer('7'),
        throwsA(isA<TripFailure>().having((e) => e.message, 'message', expected)),
      );
      if (code != 'MA_LA') expect(expected, isNot(matches(RegExp(r'^[A-Z_]+$'))));
    }
  });

  test('thu tiền gửi toạ độ thật của nguồn GPS cho BE kiểm tra bán kính', () async {
    final env = _setup();
    const home = GeoPoint(10.9000, 106.8000);
    final repository = ApiDriverTripRepository(
      api: env.api,
      location: const _FixedLocation(home),
      access: const DriverAccess(approved: true, active: true),
      pollInterval: const Duration(hours: 1),
    );
    addTearDown(repository.close);
    repository.onSessionChanged(isDriver: true);
    await repository.refresh();
    await repository.setOnline(true);
    await repository.openOffer('7');
    await repository.acceptOffer('7');
    env.backend.orderStatus = 'InTransit';
    await repository.refresh();
    await repository.collectCash();
    final collect = env.backend.bodies['post /driver/trips/7/collect-cash'] as Map;
    expect(collect['latitude'], home.latitude);
    expect(collect['longitude'], home.longitude);
  });

  test('đơn bị tài xế khác nhận trước (409) được bỏ khỏi danh sách và báo lỗi tiếng Việt', () async {
    final backend = FakeBackend();
    final client = MockClient((request) async {
      if (request.method == 'POST' && request.url.path.endsWith('/accept')) {
        return http.Response(
          jsonEncode({'status': 409, 'title': 'Conflict', 'code': 'CONFLICT'}),
          409,
          headers: {'content-type': 'application/json'},
        );
      }
      return backend.handle(request);
    });
    final sessions = MemorySessionStore(
      const Session(accessToken: 'a', refreshToken: 'r', userId: 5, fullName: 'T', role: 'Driver'),
    );
    final repository = ApiDriverTripRepository(
      api: DriverApi(ApiClient(sessions: sessions, client: client, baseUrl: 'http://test/api')),
      location: _FixedLocation(),
      access: const DriverAccess(approved: true, active: true),
      pollInterval: const Duration(hours: 1),
    );
    addTearDown(repository.close);
    repository.onSessionChanged(isDriver: true);
    await repository.refresh();
    await repository.openOffer('7');
    await expectLater(
      repository.acceptOffer('7'),
      throwsA(isA<TripFailure>().having((e) => e.message, 'message', 'Đơn đã có tài xế khác nhận trước.')),
    );
    expect(repository.current.jobs, isEmpty);
  });

  group('GPS tài xế', () {
    const here = GeoPoint(10.7769, 106.7009);
    final t0 = DateTime.utc(2026, 11, 18, 3);
    DateTime clock() => t0.add(const Duration(seconds: 30));
    GeoPoint at(int i) => GeoPoint(10.70 + i * 0.001, 106.70);

    test('repository thật không còn mô phỏng GPS', () async {
      final lab = await _Lab.start();
      expect(lab.repo.supported, isEmpty);
      await expectLater(lab.repo.simulate(TripSimulation.nearPickup), throwsA(isA<TripFailure>()));
    });

    test('gửi GPS lỗi không làm hỏng vòng đồng bộ: vẫn tải chuyến và đơn (MB-1)', () async {
      final lab = await _Lab.start();
      lab.location = (_) async => _problem(500, 'INTERNAL');
      lab.gps.emit(here, at: DateTime.now());
      lab.backend.requests.clear();
      await lab.repo.refresh(); // không ném lỗi
      expect(lab.backend.requests, containsAll(['get /driver/trips/active', 'get /driver/matching/orders']));
      lab.location = (_) => throw http.ClientException('mất mạng');
      lab.gps.emit(here, at: DateTime.now());
      await lab.repo.refresh();
    });

    test('ACCOUNT_INACTIVE khi gửi GPS vẫn tắt Online như cũ', () async {
      final lab = await _Lab.start();
      lab.location = (_) async => _problem(422, 'ACCOUNT_INACTIVE');
      lab.gps.emit(here, at: DateTime.now());
      await expectLater(lab.repo.refresh(), throwsA(isA<TripFailure>()));
      expect(lab.repo.current.online, isFalse);
      expect(lab.gps.watching, isFalse);
    });

    test('Online nghe luồng vị trí, điểm cuối thành _fix; Offline thì hủy nghe (MB-2)', () async {
      final lab = await _Lab.start();
      expect(lab.gps.watching, isTrue);
      for (var i = 1; i <= 3; i++) {
        lab.gps.emit(at(i), at: t0.add(Duration(seconds: i * 5)));
      }
      expect(lab.repo.current.fix!.point.latitude, at(3).latitude);
      expect(lab.repo.current.fix!.at, t0.add(const Duration(seconds: 15)));
      await lab.repo.setOnline(false);
      expect(lab.gps.watching, isFalse);
    });

    test('gửi kèm accuracy, isMocked và recordedAt UTC (MB-4, MB-5)', () async {
      final lab = await _Lab.start(clock: clock);
      lab.gps.emit(at(1), at: t0, accuracy: 12.5);
      await lab.repo.refresh();
      expect(lab.delivered.single, {
        'latitude': at(1).latitude,
        'longitude': at(1).longitude,
        'accuracy': 12.5,
        'isMocked': false,
        'recordedAt': '2026-11-18T03:00:00.000Z',
      });
    });

    test('mất mạng 3 vòng rồi có lại: gửi bù 4 điểm đúng thứ tự (MB-4)', () async {
      final lab = await _Lab.start(clock: () => t0.add(const Duration(minutes: 5)));
      lab.location = (_) => throw http.ClientException('mất mạng');
      for (var i = 1; i <= 3; i++) {
        lab.gps.emit(at(i), at: t0.add(Duration(minutes: i)));
        await lab.repo.refresh();
      }
      expect(lab.delivered, isEmpty);
      lab.location = null;
      lab.gps.emit(at(4), at: t0.add(const Duration(minutes: 4)));
      await lab.repo.refresh();
      expect([for (final d in lab.delivered) d['latitude']], [for (var i = 1; i <= 4; i++) at(i).latitude]);
      expect(lab.delivered.first['recordedAt'], '2026-11-18T03:01:00.000Z');
    });

    test('gửi bù dày chỉ giữ 1 điểm mỗi phút + điểm mới nhất (B21)', () async {
      final lab = await _Lab.start(clock: () => t0.add(const Duration(minutes: 4)));
      for (var i = 0; i <= 37; i++) {
        lab.gps.emit(at(i), at: t0.add(Duration(seconds: i * 5)));
      }
      await lab.repo.refresh();
      expect([for (final d in lab.delivered) d['latitude']], [at(0).latitude, at(12).latitude, at(24).latitude, at(36).latitude, at(37).latitude]);
    });

    test('điểm đến trong lúc đang gửi chờ vòng sau: vòng đồng bộ vẫn tải chuyến và đơn', () async {
      final lab = await _Lab.start();
      lab.location = (r) async {
        if (lab.calls < 50) lab.gps.emit(at(lab.calls), at: DateTime.now()); // mạng chậm: mỗi lần gửi lại có điểm mới
        return http.Response('', 204);
      };
      lab.gps.emit(at(0), at: DateTime.now());
      lab.backend.requests.clear();
      await lab.repo.refresh();
      expect(lab.calls, 1);
      expect(lab.backend.requests, containsAll(['get /driver/trips/active', 'get /driver/matching/orders']));
    });

    test('điểm cũ hơn 10 phút bị bỏ, không gửi bù (MB-4)', () async {
      var now = t0;
      final lab = await _Lab.start(clock: () => now);
      lab.location = (_) => throw http.ClientException('mất mạng');
      lab.gps.emit(at(1), at: now);
      await lab.repo.refresh();
      now = t0.add(const Duration(minutes: 11));
      lab.location = null;
      lab.gps.emit(at(2), at: now);
      await lab.repo.refresh();
      expect([for (final d in lab.delivered) d['latitude']], [at(2).latitude]);
    });

    test('hàng đợi giữ tối đa 120 điểm mới nhất (MB-4)', () async {
      final lab = await _Lab.start(clock: () => t0);
      lab.location = (_) => throw http.ClientException('mất mạng');
      for (var i = 1; i <= 125; i++) {
        lab.gps.emit(at(i), at: t0);
      }
      lab.location = null;
      await lab.repo.refresh();
      // 120 điểm mới nhất (at(6)…at(125)), cùng một lúc nên gửi bù chỉ còn điểm cũ nhất và mới nhất.
      expect([for (final d in lab.delivered) d['latitude']], [at(6).latitude, at(125).latitude]);
    });

    test('BE trả 400: gửi lại 1 lần không kèm recordedAt, vẫn lỗi thì bỏ điểm (MB-4)', () async {
      final lab = await _Lab.start();
      lab.location = (_) async => _problem(400, 'VALIDATION');
      lab.gps.emit(at(1), at: DateTime.now());
      await lab.repo.refresh();
      expect(lab.calls, 2);
      await lab.repo.refresh();
      expect(lab.calls, 2); // không thử lại ở vòng sau
      lab.location = null;
      lab.gps.emit(at(2), at: DateTime.now());
      await lab.repo.refresh();
      expect([for (final d in lab.delivered) d['latitude']], [at(2).latitude]);
    });

    test('đồng hồ máy chạy nhanh (BE từ chối recordedAt): điểm mới nhất vẫn tới BE theo giờ server', () async {
      final lab = await _Lab.start();
      lab.location = (r) async {
        final body = (jsonDecode(r.body) as Map).cast<String, Object?>();
        if (body.containsKey('recordedAt')) return _problem(400, 'VALIDATION');
        lab.delivered.add(body);
        return http.Response('', 204);
      };
      lab.gps.emit(at(1), at: DateTime.now().add(const Duration(minutes: 1)));
      await lab.repo.refresh();
      expect(lab.delivered.single['latitude'], at(1).latitude);
      expect(lab.delivered.single.containsKey('recordedAt'), isFalse);
    });

    test('422 MOCK_LOCATION tắt Online và báo tắt ứng dụng giả lập (MB-5)', () async {
      final lab = await _Lab.start();
      lab.location = (_) async => _problem(422, 'MOCK_LOCATION');
      lab.gps.emit(here, at: DateTime.now(), mocked: true);
      await lab.repo.refresh();
      expect(lab.repo.current.online, isFalse);
      expect(lab.repo.current.notice, 'Tắt ứng dụng giả lập vị trí để nhận đơn');
      expect(lab.backend.online, isFalse);
      expect(lab.gps.watching, isFalse);
    });
  });

  test('nộp hồ sơ gửi đúng 7 ảnh theo thứ tự BE (D2): GPLX, đăng ký, đăng kiểm, ảnh xe, CCCD trước, CCCD sau', () async {
    final env = _setup();
    final docs = {for (final kind in DocumentKind.values) kind: VerificationDocument(remoteReference: 'https://res.cloudinary.com/demo/${kind.name}.jpg')};
    final draft = DriverApplication(
      status: ApprovalStatus.draft,
      fields: const {'vehicleTypeId': '1', 'plate': '51c-222.22', 'payload': '500'},
      documents: docs,
    );
    await BackendDriverRepository(api: env.api, cached: draft).submit(draft);
    final body = env.backend.bodies['post /driver/onboarding'] as Map;
    expect(body['documentUrls'], [
      for (final name in ['licenseFront', 'licenseBack', 'registration', 'inspection', 'vehicle', 'citizenIdFront', 'citizenIdBack']) 'https://res.cloudinary.com/demo/$name.jpg',
    ]);
    expect(body['licensePlate'], '51C-222.22');
    // Admin đọc số CCCD/GPLX trên ảnh: app không nhập và không gửi (2026-11-18).
    expect(body.containsKey('citizenIdNumber'), isFalse);
    expect(body.containsKey('driverLicenseNumber'), isFalse);
  });

  test('thiếu ảnh CCCD thì không gửi hồ sơ lên BE', () async {
    final env = _setup();
    final docs = {for (final kind in DocumentKind.values) kind: VerificationDocument(remoteReference: kind.isPersonal && kind.name.startsWith('citizen') ? null : 'https://res.cloudinary.com/demo/${kind.name}.jpg')};
    final draft = DriverApplication(status: ApprovalStatus.draft, fields: const {'vehicleTypeId': '1', 'payload': '500'}, documents: docs);
    await expectLater(BackendDriverRepository(api: env.api, cached: draft).submit(draft), throwsA(isA<ApplicationFailure>()));
    expect(env.backend.requests, isNot(contains('post /driver/onboarding')));
  });

  test('xoá tài khoản tài xế gọi DELETE /driver/account (Q12)', () async {
    final env = _setup();
    await env.api.deleteAccount();
    expect(env.backend.requests, contains('delete /driver/account'));
  });

  group('nộp lại hồ sơ bị từ chối khi chưa có bản ghi vehicle (profile.vehicle == null)', () {
    final png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);

    DriverApi makeOnboardingApi({
      required List<Map<String, Object?>> rejectedItems,
      required List<String> requests,
      required Map<String, Object?> bodies,
    }) {
      Future<http.Response> handler(http.Request request) async {
        final key = '${request.method.toLowerCase()} ${request.url.path.replaceFirst('/api', '')}';
        requests.add(key);
        if ((request.headers['content-type'] ?? '').contains('json') && request.body.isNotEmpty) {
          bodies[key] = jsonDecode(request.body);
        }
        http.Response json(Object body, [int code = 200]) =>
            http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json; charset=utf-8'});
        switch (key) {
          case 'get /public/VehicleTypes':
            return json([
              {
                'id': 1,
                'name': 'Xe van 500kg',
                'maxLoadWeightKg': 500.0,
                'cargoBedLengthCm': 170,
                'cargoBedWidthCm': 120,
                'cargoBedHeightCm': 120,
              },
              {
                'id': 2,
                'name': 'Xe tải 1 tấn',
                'maxLoadWeightKg': 1000.0,
                'cargoBedLengthCm': 310,
                'cargoBedWidthCm': 160,
                'cargoBedHeightCm': 160,
              },
            ]);
          case 'get /driver/status':
            return json({
              'hasProfile': true,
              'approvalStatus': 'Rejected',
              'isOnline': false,
              'vehicleTypeId': 1,
              'licensePlate': '37B-123.45',
            });
          case 'get /driver/profile':
            return json({
              'fullName': 'Nguyễn Văn Huy',
              'phoneNumber': '0900000005',
              'hasProfile': true,
              'vehicle': null,
            });
          case 'get /driver/onboarding/status':
            return json({
              'hasApplication': true,
              'canSubmit': true,
              'profileApprovalStatus': 'Rejected',
              'latestVersionNumber': 1,
              'submittedAt': '2026-12-13T08:00:00+00:00',
              'reviewedAt': '2026-12-13T08:30:00+00:00',
              'vehicleTypeId': 1,
              'vehicleTypeName': 'Xe van 500kg',
              'cargoBedLengthCm': 170,
              'cargoBedWidthCm': 120,
              'cargoBedHeightCm': 120,
              'licensePlate': '37B-123.45',
              'maxLoadWeightKg': 500.0,
              'documentUrls': [for (var i = 1; i <= 7; i++) 'https://res.cloudinary.com/demo/image/upload/$i.jpg'],
              'rejectionReasons': null,
              'rejectedItems': rejectedItems,
            });
          case 'post /driver/Uploads':
            return json({'url': 'https://res.cloudinary.com/demo/image/authenticated/new-doc.jpg'});
          case 'post /driver/onboarding/resubmit':
            return json({'id': 101}, 201);
          default:
            return http.Response('', 404);
        }
      }

      return DriverApi(
        ApiClient(
          sessions: MemorySessionStore(const Session(accessToken: 'a', refreshToken: 'r', userId: 5, fullName: 'T', role: 'Driver')),
          client: MockClient(handler),
          baseUrl: 'http://test/api',
        ),
      );
    }

    testWidgets('chỉ bị từ chối giấy tờ: Dài/Rộng/Cao tự điền từ loại xe và gửi lại không báo đỏ', (tester) async {
      final requests = <String>[];
      final bodies = <String, Object?>{};
      final api = makeOnboardingApi(
        rejectedItems: [
          {'key': 'CitizenIdFront', 'reason': 'mờ'},
          {'key': 'CitizenIdBack', 'reason': 'mờ'},
        ],
        requests: requests,
        bodies: bodies,
      );
      final repository = BackendDriverRepository(api: api);
      final controller = DriverController(
        loadApplication: GetDriverApplication(repository),
        submitApplication: SubmitDriverApplication(repository, requireUploadedDocuments: true),
        pickPhoto: PickDocumentPhoto(_OnePhoto(SelectedPhoto('cccd.png', png))),
        profile: ManageDriverProfile(repository),
      );
      addTearDown(controller.close);
      await controller.syncAccount();

      expect(controller.fields['length'], '1,7');
      expect(controller.fields['width'], '1,2');
      expect(controller.fields['height'], '1,2');
      expect(controller.vehicleErrors(), isEmpty);

      // Thay 2 ảnh CCCD bị từ chối rồi mở thẳng Bước 2 trên VerificationScreen để gửi hồ sơ.
      expect(await controller.pickDocument(DocumentKind.citizenIdFront, PhotoSource.gallery), isNull);
      expect(await controller.pickDocument(DocumentKind.citizenIdBack, PhotoSource.gallery), isNull);

      var submitted = false;
      await tester.pumpWidget(
        BlocProvider.value(
          value: controller,
          child: MaterialApp(
            home: VerificationScreen(initialStep: 1, onSubmitted: () => submitted = true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Gửi hồ sơ xét duyệt'));
      await tester.pumpAndSettle();

      expect(find.text('Nhập số lớn hơn 0.'), findsNothing);
      expect(submitted, isTrue);
      expect(requests, contains('post /driver/onboarding/resubmit'));
      expect((bodies['post /driver/onboarding/resubmit'] as Map)['vehicle'], isNull);
    });

    testWidgets('bị từ chối VehicleInfo: chọn lại loại xe, sửa biển số/tải trọng và gửi thành công', (tester) async {
      final requests = <String>[];
      final bodies = <String, Object?>{};
      final api = makeOnboardingApi(
        rejectedItems: [
          {'key': 'VehicleInfo', 'reason': 'Sai loại xe và biển số'},
        ],
        requests: requests,
        bodies: bodies,
      );
      final repository = BackendDriverRepository(api: api);
      final controller = DriverController(
        loadApplication: GetDriverApplication(repository),
        submitApplication: SubmitDriverApplication(repository, requireUploadedDocuments: true),
        pickPhoto: PickDocumentPhoto(_OnePhoto(SelectedPhoto('x.png', png))),
        profile: ManageDriverProfile(repository),
      );
      addTearDown(controller.close);
      await controller.syncAccount();

      var submitted = false;
      await tester.pumpWidget(
        BlocProvider.value(
          value: controller,
          child: MaterialApp(
            home: VerificationScreen(initialStep: 1, onSubmitted: () => submitted = true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Mở dropdown Loại xe và đổi sang Xe tải 1 tấn.
      await tester.tap(find.text('Xe van 500kg'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xe tải 1 tấn').last);
      await tester.pumpAndSettle();

      expect(controller.fields['vehicleTypeId'], '2');
      expect(controller.fields['length'], '3,1');
      expect(controller.fields['width'], '1,6');
      expect(controller.fields['height'], '1,6');

      await tester.enterText(find.byKey(const ValueKey('field-plate')), '51C-999.99');
      await tester.enterText(find.byKey(const ValueKey('field-payload')), '950');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Gửi hồ sơ xét duyệt'));
      await tester.pumpAndSettle();

      expect(submitted, isTrue);
      final body = bodies['post /driver/onboarding/resubmit'] as Map;
      expect(body['vehicle'], {
        'vehicleTypeId': 2,
        'licensePlate': '51C-999.99',
        'maxLoadWeightKg': 950,
      });
    });
  });
}
