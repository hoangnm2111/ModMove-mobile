import 'package:flutter_test/flutter_test.dart';
import 'package:modmove_mobile/features/driver_trip/domain/entities/trip_models.dart';
import 'package:modmove_mobile/features/driver_trip/presentation/bloc/active_trip_bloc.dart';

// Không còn kiểm tra khoảng cách hay GPS: tài xế ở đâu cũng đến điểm lấy, thu tiền, hoàn tất giao hàng được.
void main() {
  final now = DateTime(2026, 11, 13, 10);
  const dropoff = GeoPoint(10.8015, 106.7105);
  final job = DeliveryJob(
    id: '7',
    pickup: 'A',
    dropoff: 'B',
    pickupPoint: const GeoPoint(10.7653, 106.6997),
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

  test('cách điểm giao khoảng 600 m vẫn thu tiền và hoàn tất được', () {
    final far = stateAt(const GeoPoint(10.8069, 106.7105));
    expect(far.atDropoff, isTrue);
    expect(far.atPickup, isTrue);
  });

  test('GPS cũ, tắt GPS hoặc chưa có vị trí vẫn bấm được', () {
    expect(stateAt(dropoff, fixAt: now.subtract(const Duration(minutes: 10))).atDropoff, isTrue);
    expect(stateAt(dropoff, gps: false).atDropoff, isTrue);
    expect(stateAt(null).atDropoff, isTrue);
  });

  test('còn xa điểm lấy hàng vẫn bấm "Đã đến điểm lấy hàng" được', () {
    expect(stateAt(dropoff, stage: TripStage.accepted).canArrive, isTrue);
    expect(stateAt(null, gps: false, stage: TripStage.accepted).canArrive, isTrue);
  });
}
