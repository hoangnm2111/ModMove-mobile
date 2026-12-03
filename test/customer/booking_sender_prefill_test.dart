import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modmove_mobile/core/network/api_client.dart';
import 'package:modmove_mobile/core/session/session_store.dart';
import 'package:modmove_mobile/features/customer/data/booking_draft_store.dart';
import 'package:modmove_mobile/features/customer/data/customer_api.dart';
import 'package:modmove_mobile/features/customer/presentation/booking/booking_cubit.dart';

const _session = Session(accessToken: 'a', refreshToken: 'r', userId: 3, fullName: 'Khách', role: 'Customer');

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

/// Người gửi mặc định là chủ tài khoản: họ tên, SĐT lấy từ GET account/Profile.
void main() {
  late int profileCalls;

  BookingCubit build({BookingDraftStore? store, bool profileFails = false}) {
    profileCalls = 0;
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/account/Profile')) {
        profileCalls++;
        if (profileFails) return _json({'code': 'UNAUTHORIZED'}, 401);
        return _json({'id': 3, 'fullName': 'Nguyễn Văn A', 'phoneNumber': '0912345678', 'email': 'a@x.vn', 'role': 'Customer'});
      }
      return _json({'code': 'NOT_FOUND'}, 404);
    });
    final api = ApiClient(sessions: MemorySessionStore(_session), baseUrl: 'http://api', client: client);
    return BookingCubit(CustomerApi(api), store: store);
  }

  test('điền họ tên, SĐT người gửi từ hồ sơ; không đụng người nhận', () async {
    final cubit = build();
    addTearDown(cubit.close);
    await cubit.prefillSender();
    final d = cubit.state.draft;
    expect(profileCalls, 1);
    expect(d.senderName, 'Nguyễn Văn A');
    expect(d.senderPhone, '0912345678');
    expect(d.receiverName, '');
    expect(d.receiverPhone, '');
    expect(cubit.state.senderFill, 1);
  });

  test('không ghi đè người gửi khách đã nhập', () async {
    final cubit = build();
    addTearDown(cubit.close);
    cubit.update((d) => d.copyWith(senderName: 'Người khác'));
    await cubit.prefillSender();
    expect(cubit.state.draft.senderName, 'Người khác');
    expect(cubit.state.draft.senderPhone, '0912345678');
  });

  test('không lấy được hồ sơ thì để trống như cũ', () async {
    final cubit = build(profileFails: true);
    addTearDown(cubit.close);
    await cubit.prefillSender();
    expect(cubit.state.draft.senderName, '');
    expect(cubit.state.draft.senderPhone, '');
  });

  test('chỉ có người gửi điền sẵn thì không lưu nháp; bắt đầu lại vẫn điền lại', () async {
    final store = MemoryBookingDraftStore();
    final cubit = build(store: store);
    addTearDown(cubit.close);
    await cubit.prefillSender();
    cubit.update((d) => d.copyWith(receiverName: 'B'));
    cubit.update((d) => d.copyWith(receiverName: ''));
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(await store.load(), isNull);

    cubit.restart();
    expect(cubit.state.draft.senderName, 'Nguyễn Văn A');
    expect(cubit.state.draft.senderPhone, '0912345678');
  });
}
