import '../../../../core/network/api_exception.dart';
import '../../../driver_trip/data/driver_api.dart';
import '../../domain/entities/driver_application.dart';
import '../../domain/rejection_mapper.dart';
import '../../domain/repositories/driver_repository.dart';

/// Hồ sơ tài xế chạy trên BE thật (api/driver/*), dữ liệu lấy từ DB.
///
/// BE khác bản mô phỏng cũ ở các điểm sau (BE là chuẩn):
/// - không có bản nháp trên server: nháp chỉ giữ trong máy, "Gửi hồ sơ" mới tạo version mới;
/// - 7 ảnh theo thứ tự của [DocumentKind] (GPLX 2 mặt, đăng ký, đăng kiểm, ảnh xe, CCCD 2 mặt);
/// - kích thước thùng xe do loại xe quyết định, không nhập tay;
/// - BE chỉ trả version hồ sơ mới nhất (không có lịch sử các version).
class BackendDriverRepository implements DriverProfileRepository, VehicleTypeCatalog, ProfileLocalCache {
  BackendDriverRepository({required this.api, DriverApplication? cached}) : _cached = cached ?? empty();

  final DriverApi api;
  DriverApplication _cached;
  List<VehicleTypeOption> _types = const [];

  /// Hồ sơ trống (chưa đăng nhập hoặc chưa nộp).
  static DriverApplication empty({String fullName = '', String phone = ''}) => DriverApplication(
    status: ApprovalStatus.draft,
    fields: {
      'fullName': fullName,
      'phone': phone,
      'vehicleType': '',
      'vehicleTypeId': '',
      'plate': '',
      'payload': '',
      'length': '',
      'width': '',
      'height': '',
    },
    documents: {for (final kind in DocumentKind.values) kind: const VerificationDocument()},
  );

  ApplicationFailure _failure(Object error) {
    if (error is ApplicationFailure) return error;
    if (error is ApiException) return ApplicationFailure(error.message);
    return const ApplicationFailure('Không kết nối được. Vui lòng thử lại; dữ liệu đã nhập vẫn được giữ.');
  }

  Future<T> _call<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (error) {
      throw _failure(error);
    }
  }

  @override
  DriverApplication loadCachedApplication() => _cached;

  /// Quên hồ sơ của tài khoản trước (đăng xuất / đổi tài khoản).
  @override
  void clear() => _cached = empty();

  @override
  Future<List<VehicleTypeOption>> vehicleTypes() async {
    if (_types.isNotEmpty) return _types;
    final rows = await _call(api.vehicleTypes);
    return _types = [
      for (final r in rows)
        VehicleTypeOption(
          id: (r['id'] as num).toInt(),
          name: r['name'] as String,
          maxLoadKg: (r['maxLoadWeightKg'] as num).toDouble(),
          lengthM: (r['cargoBedLengthCm'] as num).toDouble() / 100,
          widthM: (r['cargoBedWidthCm'] as num).toDouble() / 100,
          heightM: (r['cargoBedHeightCm'] as num).toDouble() / 100,
        ),
    ];
  }

  static String _plain(num? value) {
    if (value == null) return '';
    final text = value.toString();
    return text.contains('.') ? text.replaceFirst(RegExp(r'\.?0+$'), '') : text;
  }

  static String _meters(num? cm) => cm == null ? '' : _plain(cm / 100).replaceAll('.', ',');

  static DateTime? _date(Object? value) => value == null ? null : DateTime.tryParse('$value')?.toLocal();

  @override
  Future<DriverApplication> refresh() async {
    final results = await _call(
      () => Future.wait([api.status(), api.profile(), api.onboardingStatus()]),
    );
    final status = results[0];
    final profile = results[1];
    final onboarding = results[2];
    final vehicle = (profile['vehicle'] as Map?)?.cast<String, dynamic>();
    final hasApplication = onboarding['hasApplication'] == true;
    final hasProfile = status['hasProfile'] == true;

    // Quyền nhận đơn do `driver/status.approvalStatus` (hồ sơ tài xế) quyết định;
    // chưa có hồ sơ thì theo phiên bản đơn mới nhất.
    final raw = hasProfile ? status['approvalStatus'] : onboarding['profileApprovalStatus'];
    final approval = !hasApplication && !hasProfile
        ? ApprovalStatus.draft
        : switch (raw) {
            'Approved' => ApprovalStatus.approved,
            'Rejected' => ApprovalStatus.rejected,
            _ => ApprovalStatus.pending,
          };

    final urls = ((onboarding['documentUrls'] as List?) ?? const []).cast<String>();
    final rejected = approval == ApprovalStatus.rejected;
    final reasons = rejected ? ((onboarding['rejectionReasons'] as List?) ?? const []).cast<String>() : const <String>[];
    final items = rejected ? ((onboarding['rejectedItems'] as List?) ?? const []).cast<Map<String, dynamic>>() : const <Map<String, dynamic>>[];
    // Chỉ mục Admin chọn từ chối mới bị đánh dấu phải làm lại; các mục còn lại giữ nguyên ảnh đã nộp.
    final rejection = items.isNotEmpty ? summarizeRejectedItems(items) : summarizeRejection(reasons);
    final kinds = DocumentKind.values;
    final documents = {
      for (var i = 0; i < kinds.length; i++)
        kinds[i]: i < urls.length
            ? VerificationDocument(
                remoteReference: urls[i],
                accepted: approval == ApprovalStatus.approved,
                rejectionReason: rejection.documents[kinds[i]],
              )
            : const VerificationDocument(),
    };

    String pick(Object? a, Object? b) => ('${a ?? ''}'.isNotEmpty ? '$a' : '${b ?? ''}');
    final typeId = int.tryParse(pick(onboarding['vehicleTypeId'], status['vehicleTypeId']));
    final catalogMatch = typeId == null ? null : _types.where((t) => t.id == typeId).firstOrNull;
    String dimensionMeters(Object? fromVehicle, Object? fromOnboarding, double? fromCatalogM) {
      final cm = (fromVehicle ?? fromOnboarding) as num?;
      if (cm != null) return _meters(cm);
      return fromCatalogM == null ? '' : _plain(fromCatalogM).replaceAll('.', ',');
    }

    final fields = {
      'fullName': '${profile['fullName'] ?? ''}',
      'phone': '${profile['phoneNumber'] ?? ''}',
      'vehicleType': pick(onboarding['vehicleTypeName'], vehicle?['vehicleTypeName']),
      'vehicleTypeId': pick(onboarding['vehicleTypeId'], status['vehicleTypeId']),
      'plate': pick(onboarding['licensePlate'], vehicle?['licensePlate']),
      'payload': _plain((onboarding['maxLoadWeightKg'] ?? vehicle?['maxLoadWeightKg']) as num?),
      'length': dimensionMeters(vehicle?['cargoBedLengthCm'], onboarding['cargoBedLengthCm'], catalogMatch?.lengthM),
      'width': dimensionMeters(vehicle?['cargoBedWidthCm'], onboarding['cargoBedWidthCm'], catalogMatch?.widthM),
      'height': dimensionMeters(vehicle?['cargoBedHeightCm'], onboarding['cargoBedHeightCm'], catalogMatch?.heightM),
    };
    // Chưa có hồ sơ: giữ phần người dùng đã nhập dở trong máy.
    if (!hasApplication && !hasProfile) {
      final local = _cached.fields;
      for (final key in const [
        'vehicleType',
        'vehicleTypeId',
        'plate',
        'payload',
        'length',
        'width',
        'height',
      ]) {
        if ((local[key] ?? '').isNotEmpty) fields[key] = local[key]!;
      }
      for (final kind in kinds) {
        if (_cached.documents[kind]?.hasImage ?? false) documents[kind] = _cached.documents[kind]!;
      }
    }
    return _cached = DriverApplication(
      status: approval,
      fields: fields,
      documents: documents,
      version: (onboarding['latestVersionNumber'] as num?)?.toInt() ?? 0,
      accountActive: true,
      online: status['isOnline'] == true && approval == ApprovalStatus.approved,
      submittedAt: _date(onboarding['submittedAt']),
      reviewedAt: _date(onboarding['reviewedAt']),
      rejectionReasons: items.isNotEmpty ? [?rejection.vehicleInfo, ...rejection.others] : reasons,
      vehicleRejected: rejection.vehicleInfo != null,
    );
  }

  /// BE không có bản nháp: chỉ giữ trong máy để không mất dữ liệu đã nhập.
  @override
  Future<DriverApplication> saveDraft(DriverApplication application) async => _cached = application;

  @override
  Future<VerificationDocument> upload(DocumentKind kind, SelectedPhoto photo) async {
    // K-33: giấy tờ hồ sơ là ảnh riêng tư; ảnh xem lại lấy từ link 10 phút trong trạng thái hồ sơ.
    final url = await _call(() => api.upload(photo.name, photo.bytes, document: true));
    return VerificationDocument(bytes: photo.bytes, fileName: photo.name, remoteReference: url);
  }

  @override
  Future<ApplicationReceipt> submit(DriverApplication application) async {
    final fields = application.fields;
    final typeId = int.tryParse(fields['vehicleTypeId'] ?? '');
    if (typeId == null) throw const ApplicationFailure('Vui lòng chọn loại xe.');
    final urls = [
      for (final kind in DocumentKind.values) application.documents[kind]?.remoteReference ?? '',
    ];
    final plate = (fields['plate'] ?? '').trim().toUpperCase();
    final payload = num.parse((fields['payload'] ?? '0').replaceAll(',', '.'));
    const notUploaded = ApplicationFailure('Một số ảnh chưa tải lên thành công. Vui lòng thử tải lại.');
    if (application.status == ApprovalStatus.rejected) {
      // Nộp lại chỉ phần bị từ chối; BE giữ nguyên các ảnh đã đạt.
      final resubmitted = [
        for (final kind in DocumentKind.values)
          if (application.documents[kind]?.rejectionReason != null) application.documents[kind]!.remoteReference ?? '',
      ];
      if (resubmitted.any((u) => !u.startsWith('http'))) throw notUploaded;
      await _call(
        () => api.resubmitOnboarding(
          items: [
            for (final kind in DocumentKind.values)
              if (application.documents[kind]?.rejectionReason != null)
                {'key': itemKeyOf(kind), 'url': application.documents[kind]!.remoteReference!},
          ],
          vehicle: application.vehicleRejected
              ? {'vehicleTypeId': typeId, 'licensePlate': plate, 'maxLoadWeightKg': payload}
              : null,
        ),
      );
    } else {
      if (urls.any((u) => !u.startsWith('http'))) throw notUploaded;
      await _call(
        () => api.submitOnboarding(
          vehicleTypeId: typeId,
          licensePlate: plate,
          maxLoadWeightKg: payload,
          documentUrls: urls,
        ),
      );
    }
    final latest = await refresh();
    return ApplicationReceipt(latest.version, latest.submittedAt ?? DateTime.now());
  }

  @override
  Future<DriverApplication> setAvailability(bool online) async {
    await _call(() => api.setOnline(online));
    return refresh();
  }

  @override
  Future<List<DriverApplication>> history() async => _cached.version > 0 ? [_cached] : const [];
}
