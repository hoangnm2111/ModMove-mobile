import 'dart:convert';

import 'package:http/http.dart' as http;

/// Gợi ý địa chỉ khi gõ – giống web.
///
/// Nguồn chính là BE (`backend`: MapVina, key ở server, cùng nguồn với bước BE tìm toạ độ khi báo giá nên nhãn khách chọn và điểm
/// BE dùng khớp nhau). BE không trả được thì dùng Photon (OpenStreetMap, miễn phí, không cần key) làm dự phòng, để ô địa chỉ không
/// trống vì một nguồn hỏng. Nhãn Photon không gồm `locality` (đã đo: làm MapVina khớp lệch).
class AddressSearch {
  AddressSearch({http.Client? client, this.backend, DateTime Function()? now})
    : _http = client ?? http.Client(),
      _now = now ?? DateTime.now;
  final http.Client _http;
  final DateTime Function() _now;

  /// Hỏi BE; trả `[]` nghĩa là MapVina không có nơi nào khớp (không chuyển sang Photon), ném lỗi nghĩa là BE không trả được.
  final Future<List<String>> Function(String query)? backend;

  static const _bbox = '102.1,8.2,109.5,23.4'; // lãnh thổ Việt Nam
  static const backendTimeout = Duration(seconds: 5);
  static const photonTimeout = Duration(seconds: 4);

  /// BE hỏng thì thôi hỏi BE trong khoảng này, đi thẳng Photon: không bắt khách chờ timeout ở mỗi lần gõ.
  static const backendRetry = Duration(seconds: 60);
  DateTime _backendDownUntil = DateTime.fromMillisecondsSinceEpoch(0);

  Future<List<String>> search(String query) async {
    final q = query.trim();
    if (q.length < 3) return const [];
    final ask = backend;
    if (ask != null && !_now().isBefore(_backendDownUntil)) {
      try {
        return await ask(q).timeout(backendTimeout);
      } catch (_) {
        _backendDownUntil = _now().add(backendRetry);
      }
    }
    return _photon(q);
  }

  Future<List<String>> _photon(String q) async {
    final uri = Uri.https('photon.komoot.io', '/api/', {'q': q, 'limit': '6', 'bbox': _bbox, 'lang': 'default'});
    final res = await _http.get(uri, headers: {'User-Agent': 'ModMove-mobile'}).timeout(photonTimeout);
    if (res.statusCode != 200) return const [];
    final features = (jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>)['features'] as List? ?? const [];
    final seen = <String>{};
    final out = <String>[];
    for (final f in features) {
      final label = labelOf((f as Map<String, dynamic>)['properties'] as Map<String, dynamic>);
      if (label.isNotEmpty && seen.add(label)) out.add(label);
    }
    return out;
  }

  static String labelOf(Map<String, dynamic> p) {
    String? s(String k) => p[k] as String?;
    final street = s('housenumber') != null && s('street') != null ? '${s('housenumber')} ${s('street')}' : s('street');
    final parts = <String?>[s('name') != s('street') ? s('name') : null, street, s('district'), s('city') ?? s('county'), s('state')];
    final out = <String>[];
    for (final x in parts) {
      if (x != null && x.isNotEmpty && !out.contains(x)) out.add(x);
    }
    return out.join(', ');
  }
}
