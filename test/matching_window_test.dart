import 'package:flutter_test/flutter_test.dart';
import 'package:modmove_mobile/core/config/platform_config.dart';
import 'package:modmove_mobile/features/driver_trip/domain/entities/trip_models.dart';

// DECISIONS 3.2 (2026-12-05): đơn chờ tài xế tối đa 1 ngày thay vì 10 phút.
void main() {
  test('số dự phòng của hạn ghép đơn là 1 ngày', () {
    expect(PlatformRules.fallback.matchingTimeoutMinutes, 1440);
  });

  test('đồng hồ đếm ngược hiện giờ khi còn từ 1 giờ trở lên', () {
    expect(offerTimeLeft(545), '9:05');
    expect(offerTimeLeft(3599), '59:59');
    expect(offerTimeLeft(3600), '1:00:00');
    expect(offerTimeLeft(86399), '23:59:59');
  });

  test('đơn tạo 11 phút trước vẫn còn hạn ghép', () {
    final createdAt = DateTime(2026, 12, 5, 8);
    final job = DeliveryJob(
      id: '1',
      pickup: 'A',
      dropoff: 'B',
      pickupPoint: const GeoPoint(10, 106),
      dropoffPoint: const GeoPoint(10.1, 106.1),
      createdAt: createdAt,
    );

    expect(job.expiredAt(createdAt.add(const Duration(minutes: 11))), isFalse);
    expect(job.expiredAt(createdAt.add(const Duration(days: 1))), isTrue);
  });
}
