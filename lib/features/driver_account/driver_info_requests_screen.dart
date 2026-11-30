import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';
import '../customer/domain/order_rules.dart';
import '../customer/presentation/widgets/customer_widgets.dart'
    show PhotoPicker, runAction, showSnack;
import '../driver_trip/data/driver_api.dart';
import 'driver_account_models.dart';
import 'load_view.dart';

/// Yêu cầu giải trình từ điều phối viên (api/driver/refunds, UC-DIS-14, GB-43): danh sách, chi tiết và trả lời.
class DriverInfoRequestsScreen extends StatelessWidget {
  const DriverInfoRequestsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<DriverApi>();
    return Scaffold(
      appBar: const AppHeader('Yêu cầu giải trình'),
      body: PagedListView<DriverInfoRequest>(
        emptyText: 'Chưa có yêu cầu giải trình nào.',
        fetch: (page) async {
          final j = await api.infoRequests(page: page);
          return PageResult([
            for (final e in (j['items'] as List? ?? const []))
              DriverInfoRequest.fromJson((e as Map).cast<String, dynamic>()),
          ], j['hasNextPage'] == true);
        },
        itemBuilder: (context, r) => AppCard(
          onTap: () => Navigator.pushNamed(
            context,
            '/driver-info-request',
            arguments: r.refundId,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '#${r.orderCode}',
                      style: appText(size: 14, weight: FontWeight.w800),
                    ),
                  ),
                  Text(
                    r.waitingForYourReply ? 'Chờ bạn trả lời' : 'Đã trả lời',
                    key: Key('info-request-state-${r.refundId}'),
                    style: appText(
                      size: 12,
                      weight: FontWeight.w700,
                      color: r.waitingForYourReply
                          ? AppColors.orange
                          : AppColors.green,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                r.sourceLabel,
                style: appText(size: 12.5, color: AppColors.secondary),
              ),
              const SizedBox(height: 4),
              Text(
                r.question,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: appText(size: 13),
              ),
              if (r.createdAt != null) ...[
                const SizedBox(height: 2),
                Text(
                  dateTime(r.createdAt!),
                  style: appText(size: 11, color: AppColors.muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Chi tiết một yêu cầu giải trình, có form trả lời khi điều phối viên còn chờ.
class DriverInfoRequestDetailScreen extends StatelessWidget {
  const DriverInfoRequestDetailScreen({super.key, required this.refundId});
  final int refundId;

  @override
  Widget build(BuildContext context) {
    final api = context.read<DriverApi>();
    return Scaffold(
      appBar: const AppHeader('Yêu cầu giải trình'),
      body: LoadView<DriverInfoRequest>(
        load: () async =>
            DriverInfoRequest.fromJson(await api.infoRequest(refundId)),
        builder: (context, r, reload) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Đơn ${r.orderCode}',
              style: appText(size: 20, weight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              r.sourceLabel,
              style: appText(size: 13, color: AppColors.secondary),
            ),
            const SizedBox(height: 12),
            Notice(
              'Điều phối viên hỏi: ${r.question}',
              icon: 'info',
              peach: true,
            ),
            const SizedBox(height: 12),
            _photos('Ảnh lấy hàng', r.pickupPhotoUrls),
            _photos(
              'Ảnh giao hàng',
              [if (r.deliveryPhotoUrl != null) r.deliveryPhotoUrl!],
            ),
            if (r.driverReply != null) ...[
              const SectionTitle('Giải trình của bạn', size: 15),
              const SizedBox(height: 6),
              Text(r.driverReply!, style: appText(size: 13.5)),
              _photos('Ảnh đối chứng đã gửi', r.driverEvidenceUrls),
            ],
            if (r.canReply)
              _ReplyForm(request: r, api: api, onDone: reload)
            else if (r.driverReply == null)
              Text(
                'Khoản hoàn này đã được xử lý, không cần trả lời nữa.',
                style: appText(size: 12.5, color: AppColors.muted),
              ),
          ],
        ),
      ),
    );
  }

  Widget _photos(String title, List<String> urls) {
    if (urls.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(title, size: 15),
          const SizedBox(height: 6),
          SizedBox(
            height: 84,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final url in urls)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.network(
                        url,
                        width: 84,
                        height: 84,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox(
                          width: 84,
                          height: 84,
                          child: Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReplyForm extends StatefulWidget {
  const _ReplyForm({
    required this.request,
    required this.api,
    required this.onDone,
  });
  final DriverInfoRequest request;
  final DriverApi api;
  final Future<void> Function() onDone;

  @override
  State<_ReplyForm> createState() => _ReplyFormState();
}

class _ReplyFormState extends State<_ReplyForm> {
  final _reply = TextEditingController();
  List<String> _photos = const [];
  bool _sending = false;

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<String> _upload(File file) async => widget.api.upload(
    file.uri.pathSegments.last,
    await file.readAsBytes(),
  );

  Future<void> _submit() async {
    final text = _reply.text.trim();
    if (text.isEmpty) {
      showSnack(context, 'Nhập nội dung giải trình.', error: true);
      return;
    }
    setState(() => _sending = true);
    final ok = await runAction(
      context,
      () => widget.api.replyInfoRequest(widget.request.refundId, text, _photos),
      notice: 'REFUND_INFO_REPLIED',
      data: {'orderId': '${widget.request.orderId}'},
    );
    if (!mounted) return;
    setState(() => _sending = false);
    // Tải lại để hiện câu trả lời đã gửi (hoặc trạng thái mới nếu khoản hoàn đã đóng).
    if (ok) await widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final used = widget.request.driverEvidenceUrls.length;
    final room = (OrderRules.maxEvidencePhotos - used).clamp(
      0,
      OrderRules.maxEvidencePhotos,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Giải trình của bạn', size: 15),
        const SizedBox(height: 8),
        TextField(
          key: const Key('info-reply-field'),
          controller: _reply,
          maxLines: 4,
          maxLength: 1000,
          decoration: const InputDecoration(labelText: 'Nội dung giải trình'),
        ),
        if (room > 0)
          PhotoPicker(
            label: 'Ảnh đối chứng (không bắt buộc)',
            urls: _photos,
            max: room,
            upload: _upload,
            onChanged: (p) => setState(() => _photos = p),
          )
        else
          Text(
            'Đã đủ ${OrderRules.maxEvidencePhotos} ảnh đối chứng.',
            style: appText(size: 12, color: AppColors.muted),
          ),
        const SizedBox(height: 12),
        FilledButton(
          key: const Key('info-reply-submit'),
          onPressed: _sending ? null : _submit,
          child: Text(_sending ? 'Đang gửi...' : 'Gửi giải trình'),
        ),
      ],
    );
  }
}
