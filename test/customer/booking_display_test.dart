import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modmove_mobile/core/format/formatters.dart';
import 'package:modmove_mobile/core/network/api_client.dart';
import 'package:modmove_mobile/core/session/session_store.dart';
import 'package:modmove_mobile/features/customer/data/customer_api.dart';
import 'package:modmove_mobile/features/customer/domain/entities/customer_models.dart';
import 'package:modmove_mobile/features/customer/presentation/booking/booking_cubit.dart';
import 'package:modmove_mobile/features/customer/presentation/booking/booking_screen.dart';
import 'package:modmove_mobile/features/customer/presentation/labels.dart';

void main() {
  group('hiển thị số khách nhập', () {
    test('khối lượng số nguyên không có ".0"; số lẻ thì giữ', () {
      expect(plainNumber(500.0), '500');
      expect(plainNumber(500.5), '500.5');
      expect(plainNumber(0.25), '0.25');
      expect(plainNumber(12), '12');
    });

    test('kích thước ghi rõ dài, rộng, cao theo đúng thứ tự khách nhập', () {
      expect(dimensions(100, 130, 100), 'Dài 100 × Rộng 130 × Cao 100 cm');
    });
  });

  group('mã giảm giá', () {
    test('thông tin dưới mã giống web: đơn tối thiểu, hạn, số lượt còn', () {
      final c = AvailableCoupon('MODMOVE30', 30000, 100000, DateTime.utc(2026, 12, 31, 10), 3);
      expect(couponInfo(c), 'Đơn từ 100.000đ • Hạn 31/12/2026 • còn 3 lượt');
    });

    test('mã không giới hạn lượt thì không ghi số lượt', () {
      final c = AvailableCoupon('FREE', 10000, 0, DateTime.utc(2026, 12, 31, 10), null);
      expect(couponInfo(c), 'Đơn từ 0đ • Hạn 31/12/2026');
    });
  });

  group('nháp đặt xe: lựa chọn ảnh lấy hàng (DECISIONS 6.5)', () {
    test('mặc định Có; lưu và đọc lại nháp giữ lựa chọn; nháp cũ chưa có ô này là Có', () {
      expect(const BookingDraft().requirePickupPhotos, isTrue);
      final no = const BookingDraft().copyWith(requirePickupPhotos: false);
      expect(BookingDraft.fromJson(no.toJson()).requirePickupPhotos, isFalse);
      expect(BookingDraft.fromJson(const {}).requirePickupPhotos, isTrue);
    });

    testWidgets('hỏi khách Có/Không; bấm Không thì nháp đổi theo', (tester) async {
      final cubit = BookingCubit(
        CustomerApi(ApiClient(sessions: MemorySessionStore(), baseUrl: 'http://api')),
      );
      addTearDown(cubit.close);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider.value(value: cubit, child: const SingleChildScrollView(child: PickupPhotoChoice())),
          ),
        ),
      );

      expect(find.text(PickupPhotoChoice.question), findsOneWidget);
      expect(find.text('Có'), findsOneWidget);
      expect(find.text('Không'), findsOneWidget);
      await tester.tap(find.byKey(const Key('pickup-photos-no')));
      await tester.pump();
      expect(cubit.state.draft.requirePickupPhotos, isFalse);
      await tester.tap(find.byKey(const Key('pickup-photos-yes')));
      await tester.pump();
      expect(cubit.state.draft.requirePickupPhotos, isTrue);
    });
  });
}
