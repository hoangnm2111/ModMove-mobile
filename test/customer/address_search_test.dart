import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modmove_mobile/core/network/api_client.dart';
import 'package:modmove_mobile/core/network/api_exception.dart';
import 'package:modmove_mobile/core/session/session_store.dart';
import 'package:modmove_mobile/features/customer/data/address_search.dart';
import 'package:modmove_mobile/features/customer/data/customer_api.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

const _photon = {
  'features': [
    {
      'properties': {'name': 'FPT Photon', 'city': 'Hà Nội'},
    },
  ],
};

/// Gợi ý địa chỉ: BE (MapVina) trước, Photon dự phòng để ô địa chỉ không trống khi một nguồn hỏng.
void main() {
  late int photonCalls;
  late DateTime clock;

  AddressSearch build(Future<List<String>> Function(String)? backend, {bool photonFails = false}) {
    photonCalls = 0;
    clock = DateTime(2026, 12, 8, 10);
    final client = MockClient((req) async {
      photonCalls++;
      if (photonFails) throw http.ClientException('offline');
      return _json(_photon);
    });
    return AddressSearch(client: client, backend: backend, now: () => clock);
  }

  test('gõ chưa đủ 3 ký tự thì không hỏi nguồn nào', () async {
    var asked = 0;
    final s = build((q) async {
      asked++;
      return ['x'];
    });
    expect(await s.search(' ab '), isEmpty);
    expect(asked, 0);
    expect(photonCalls, 0);
  });

  test('lấy gợi ý từ BE, không gọi Photon', () async {
    final queries = <String>[];
    final s = build((q) async {
      queries.add(q);
      return ['Đại Học FPT, Thạch Hòa, Hà Nội'];
    });
    expect(await s.search(' Đại học FPT '), ['Đại Học FPT, Thạch Hòa, Hà Nội']);
    expect(queries, ['Đại học FPT']);
    expect(photonCalls, 0);
  });

  test('BE trả rỗng nghĩa là không có nơi nào khớp, không chuyển sang Photon', () async {
    final s = build((q) async => const []);
    expect(await s.search('xyzxyz123'), isEmpty);
    expect(photonCalls, 0);
  });

  test('BE lỗi thì dùng Photon dự phòng', () async {
    final s = build((q) async => throw const ApiException('Dịch vụ lỗi', status: 503));
    expect(await s.search('FPT Hòa Lạc'), ['FPT Photon, Hà Nội']);
    expect(photonCalls, 1);
  });

  test('BE lỗi một lần thì 60 giây sau đi thẳng Photon, rồi hỏi lại BE', () async {
    var asked = 0;
    final s = build((q) async {
      asked++;
      throw StateError('down');
    });
    await s.search('FPT Hòa Lạc');
    await s.search('FPT Hòa Lạc 2');
    expect(asked, 1);
    expect(photonCalls, 2);

    clock = clock.add(AddressSearch.backendRetry + const Duration(seconds: 1));
    await s.search('FPT Hòa Lạc 3');
    expect(asked, 2);
  });

  test('BE phản hồi quá lâu thì bỏ qua và dùng Photon', () async {
    final s = build((q) => Completer<List<String>>().future);
    expect(await s.search('FPT Hòa Lạc'), ['FPT Photon, Hà Nội']);
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('không cấu hình BE thì dùng Photon như trước', () async {
    final s = build(null);
    expect(await s.search('FPT Hòa Lạc'), ['FPT Photon, Hà Nội']);
  });

  test('cả hai nguồn hỏng thì ném lỗi để ô địa chỉ trả danh sách rỗng, khách vẫn gõ tay được', () async {
    final s = build((q) async => throw StateError('down'), photonFails: true);
    await expectLater(s.search('FPT Hòa Lạc'), throwsA(isA<http.ClientException>()));
  });

  group('CustomerApi.searchPlaces', () {
    CustomerApi api(http.Response Function(http.Request) answer, List<Uri> seen) {
      final client = MockClient((req) async {
        seen.add(req.url);
        return answer(req);
      });
      return CustomerApi(
        ApiClient(sessions: MemorySessionStore(), baseUrl: 'http://api', client: client),
      );
    }

    test('gọi GET public/Places/search?q= (không cần đăng nhập) và lấy nhãn địa chỉ', () async {
      final seen = <Uri>[];
      final a = api(
        (_) => _json([
          {'address': 'Đại Học FPT, Thạch Hòa, Hà Nội', 'lat': 21.01, 'lng': 105.52},
          {'address': '', 'lat': 1, 'lng': 2},
          {'address': 'Mỹ Đình, Hà Nội', 'lat': 21.02, 'lng': 105.77},
        ]),
        seen,
      );
      expect(await a.searchPlaces('Đại học FPT'), ['Đại Học FPT, Thạch Hòa, Hà Nội', 'Mỹ Đình, Hà Nội']);
      expect(seen.single.path, '/public/Places/search');
      expect(seen.single.queryParameters, {'q': 'Đại học FPT'});
    });

    test('BE trả lỗi thì ném ApiException để bộ gợi ý chuyển sang Photon', () async {
      final a = api((_) => _json({'code': 'PLACE_SEARCH_UNAVAILABLE'}, 422), []);
      await expectLater(a.searchPlaces('Đại học FPT'), throwsA(isA<ApiException>()));
    });
  });
}
