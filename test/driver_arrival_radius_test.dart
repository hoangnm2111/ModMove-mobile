import 'package:flutter_test/flutter_test.dart';
import 'package:modmove_mobile/core/config/platform_config.dart';
import 'package:modmove_mobile/features/driver_trip/domain/entities/trip_models.dart';
import 'package:modmove_mobile/features/driver_trip/presentation/bloc/active_trip_bloc.dart';

/// GB-52: bán kính xác nhận đến nơi do Admin chỉnh (`ARRIVAL_RADIUS_M`, app đọc qua `public/config`).
/// > 0: phải có GPS mới và ở trong bán kính; 0: tài xế ở đâu cũng bấm được.
PlatformConfig radiusConfig(int meters) => PlatformConfig.fromJson({
  'loadingFee': 100000,
  'requiredDeposit': 200000,
  'matchingRadiusKm': 5,
  'rules': {'arrivalRadiusMeters': meters},
});

void main() {
  final now = DateTime(2026, 11, 13, 10);
  const pickup = GeoPoint(10.7653, 106.6997);
  const dropoff = GeoPoint(10.8015, 106.7105);
  const farFromDropoff = GeoPoint(10.8069, 106.7105); // ~600 m về phía bắc điểm giao
  final job = DeliveryJob(
    id: '7',
    pickup: 'A',
    dropoff: 'B',
    pickupPoint: pickup,
    dropoffPoint: dropoff,
    createdAt: now,
  );

  ActiveTripState stateAt(GeoPoint? point, {DateTime? fixAt, bool gps = true, TripStage stage = TripStage.inTransit}) => ActiveTripState(
    DriverSession(
      gpsEnabled: gps,
      fix: point == null ? null : GpsFix(point, fixAt ?? now),
      trip: ActiveTrip(job: job, stage: stage),
    ),
    now,
  );

  tearDown(AppRules.reset);

  group('bán kính 500 m (mặc định)', () {
    setUp(() => AppRules.apply(radiusConfig(500)));

    test('ở điểm giao thì thu tiền và hoàn tất được', () {
      expect(stateAt(dropoff).atDropoff, isTrue);
    });

    test('cách điểm giao khoảng 600 m thì bị khoá', () {
      expect(stateAt(farFromDropoff).atDropoff, isFalse);
    });

    test('GPS cũ hơn 30 giây, tắt GPS hoặc chưa có vị trí thì bị khoá', () {
      expect(stateAt(dropoff, fixAt: now.subtract(const Duration(seconds: 31))).atDropoff, isFalse);
      expect(stateAt(dropoff, gps: false).atDropoff, isFalse);
      expect(stateAt(null).atDropoff, isFalse);
    });

    test('"Đã đến điểm lấy hàng" chỉ khi ở gần điểm lấy', () {
      expect(stateAt(pickup, stage: TripStage.accepted).canArrive, isTrue);
      expect(stateAt(dropoff, stage: TripStage.accepted).canArrive, isFalse);
    });

    test('thu tiền người gửi chỉ ở gần điểm lấy', () {
      expect(stateAt(pickup, stage: TripStage.arrived).atPickup, isTrue);
      expect(stateAt(dropoff, stage: TripStage.arrived).atPickup, isFalse);
    });
  });

  group('Admin đặt 0: ở đâu cũng xác nhận được', () {
    setUp(() => AppRules.apply(radiusConfig(0)));

    test('xa điểm giao vẫn thu tiền và hoàn tất được', () {
      expect(ActiveTripState.radiusCheckOff, isTrue);
      expect(stateAt(farFromDropoff).atDropoff, isTrue);
    });

    test('GPS cũ, tắt GPS hoặc chưa có vị trí vẫn bấm được', () {
      expect(stateAt(dropoff, fixAt: now.subtract(const Duration(minutes: 10))).atDropoff, isTrue);
      expect(stateAt(dropoff, gps: false).atDropoff, isTrue);
      expect(stateAt(null).atPickup, isTrue);
    });

    test('xa điểm lấy hàng vẫn bấm "Đã đến điểm lấy hàng" được', () {
      expect(stateAt(dropoff, stage: TripStage.accepted).canArrive, isTrue);
      expect(stateAt(null, gps: false, stage: TripStage.accepted).canArrive, isTrue);
    });
  });

  test('vẫn khoá khi chuyến tạm dừng hoặc không đúng bước, kể cả bán kính 0', () {
    AppRules.apply(radiusConfig(0));
    expect(stateAt(pickup, stage: TripStage.arrived).canArrive, isFalse);
  });

  test('Admin đổi bán kính thì lần dựng sau dùng số mới, không cần mở lại app', () {
    AppRules.apply(radiusConfig(500));
    final far = stateAt(farFromDropoff);
    expect(far.atDropoff, isFalse);

    AppRules.apply(radiusConfig(1000)); // cubit tải lại public/config
    expect(far.atDropoff, isTrue);

    AppRules.apply(radiusConfig(0));
    expect(stateAt(null).atDropoff, isTrue);
  });
}
