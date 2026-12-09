import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/format/formatters.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../data/customer_api.dart';
import '../../domain/entities/customer_models.dart';
import '../../domain/order_rules.dart';
import '../labels.dart';
import '../widgets/customer_widgets.dart';

/// SRS 1.7: bộ lọc danh sách đơn (trạng thái, khoảng ngày tạo, SĐT người nhận).
class OrderFilters {
  const OrderFilters({this.status, this.from, this.to, this.receiverPhone});
  final String? status;
  final DateTime? from, to;
  final String? receiverPhone;
  bool get isEmpty => count == 0;

  /// Số bộ lọc đang bật (khoảng ngày tính là một).
  int get count => [
    status != null,
    from != null || to != null,
    receiverPhone != null && receiverPhone!.trim().isNotEmpty,
  ].where((on) => on).length;
}

String _day(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class OrdersState {
  const OrdersState({
    this.view = 'All',
    this.search = '',
    this.filters = const OrderFilters(),
    this.items = const [],
    this.page = 0,
    this.total = 0,
    this.loading = false,
    this.error,
  });
  final String view, search;
  final OrderFilters filters;
  final List<OrderSummary> items;
  final int page, total;
  final bool loading;
  final String? error;
  bool get hasMore => items.length < total;
}

/// UC-CUS-08/09/20 – GET /customer/Orders (lọc ở server, phân trang).
class OrdersCubit extends Cubit<OrdersState> {
  OrdersCubit(this.api) : super(const OrdersState());
  final CustomerApi api;
  static const pageSize = 15;

  Future<void> load({String? view, String? search, OrderFilters? filters, bool more = false}) async {
    if (state.loading) return;
    final v = view ?? state.view, q = search ?? state.search, f = filters ?? state.filters;
    final page = more ? state.page + 1 : 1;
    emit(OrdersState(view: v, search: q, filters: f, items: more ? state.items : const [], page: state.page, total: state.total, loading: true));
    try {
      final phone = f.receiverPhone?.trim();
      final r = await api.orders(
        page: page,
        pageSize: pageSize,
        view: v,
        search: q.trim(),
        status: f.status,
        fromDate: f.from == null ? null : _day(f.from!),
        toDate: f.to == null ? null : _day(f.to!),
        receiverPhone: phone == null || phone.isEmpty ? null : InputRules.normalizePhone(phone),
      );
      emit(OrdersState(view: v, search: q, filters: f, items: [...(more ? state.items : const <OrderSummary>[]), ...r.items], page: page, total: r.totalCount));
    } catch (e) {
      emit(OrdersState(view: v, search: q, filters: f, items: state.items, page: state.page, total: state.total, error: e is ApiException ? e.message : '$e'));
    }
  }

  Future<void> clearFilters() => load(filters: const OrderFilters());
}

const _views = {'All': 'Tất cả', 'Active': 'Đang thực hiện', 'Completed': 'Hoàn thành', 'Cancelled': 'Đã huỷ', 'History': 'Lịch sử'};

/// Danh sách đơn của khách. [onOpen] mở chi tiết đơn.
class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key, required this.onOpen, required this.onBook});
  final ValueChanged<int> onOpen;
  final VoidCallback onBook;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => OrdersCubit(context.read<CustomerApi>())..load(),
    child: _OrdersView(onOpen: onOpen, onBook: onBook),
  );
}

class _OrdersView extends StatefulWidget {
  const _OrdersView({required this.onOpen, required this.onBook});
  final ValueChanged<int> onOpen;
  final VoidCallback onBook;
  @override
  State<_OrdersView> createState() => _OrdersViewState();
}

class _OrdersViewState extends State<_OrdersView> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<OrdersCubit>();
    return Scaffold(
      appBar: AppBar(title: const Text('Đơn hàng của tôi'), automaticallyImplyLeading: false),
      body: BlocBuilder<OrdersCubit, OrdersState>(
        builder: (context, s) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onSubmitted: (v) => cubit.load(search: v),
                decoration: InputDecoration(
                  hintText: 'Mã đơn, địa chỉ, tên người nhận…',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: s.search.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Xoá tìm kiếm',
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _search.clear();
                            cubit.load(search: '');
                          },
                        ),
                ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    key: const Key('orders-filter'),
                    tooltip: 'Bộ lọc',
                    onPressed: () => _openFilters(context, cubit, s.filters),
                    icon: Badge(
                      isLabelVisible: !s.filters.isEmpty,
                      label: Text('${s.filters.count}'),
                      child: const Icon(Icons.tune),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  for (final e in _views.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(e.value),
                        selected: s.view == e.key,
                        onSelected: (_) => cubit.load(view: e.key),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => cubit.load(),
                child: s.error != null && s.items.isEmpty
                    ? ListView(children: [ErrorView(s.error!, onRetry: () => cubit.load())])
                    : s.loading && s.items.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : s.items.isEmpty
                    ? ListView(
                        children: [
                          EmptyView(
                            'Chưa có đơn hàng phù hợp.',
                            action: SizedBox(width: 180, child: PrimaryButton('Đặt xe ngay', onPressed: widget.onBook)),
                          ),
                        ],
                      )
                    : NotificationListener<ScrollNotification>(
                        onNotification: (n) {
                          if (n.metrics.extentAfter < 300 && s.hasMore && !s.loading) cubit.load(more: true);
                          return false;
                        },
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
                          itemCount: s.items.length + (s.hasMore ? 1 : 0),
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (_, i) => i >= s.items.length
                              ? const Center(
                                  child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()),
                                )
                              : OrderCard(order: s.items[i], onTap: () => widget.onOpen(s.items[i].id)),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _openFilters(BuildContext context, OrdersCubit cubit, OrderFilters current) async {
  final picked = await showModalBottomSheet<OrderFilters>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _FilterSheet(initial: current),
  );
  if (picked != null) await cubit.load(filters: picked);
}

/// SRS 1.7: lọc theo trạng thái, khoảng ngày tạo đơn, SĐT người nhận; "Xoá lọc" bỏ hết.
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.initial});
  final OrderFilters initial;
  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late String? _status = widget.initial.status;
  late DateTime? _from = widget.initial.from, _to = widget.initial.to;
  late final _phone = TextEditingController(text: widget.initial.receiverPhone ?? '');

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
      initialDateRange: _from != null && _to != null ? DateTimeRange(start: _from!, end: _to!) : null,
    );
    if (range == null) return;
    setState(() {
      _from = range.start;
      _to = range.end;
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Lọc đơn hàng', style: appText(size: 16, weight: FontWeight.w800)),
        const SizedBox(height: 12),
        DropdownButtonFormField<String?>(
          key: const Key('filter-status'),
          initialValue: _status,
          decoration: const InputDecoration(labelText: 'Trạng thái'),
          items: [
            const DropdownMenuItem(value: null, child: Text('Tất cả trạng thái')),
            for (final e in orderStatusTone.entries) DropdownMenuItem(value: e.key, child: Text(e.value.label)),
          ],
          onChanged: (v) => setState(() => _status = v),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const Key('filter-dates'),
          onPressed: _pickRange,
          icon: const Icon(Icons.date_range),
          label: Text(_from == null || _to == null ? 'Chọn khoảng ngày' : '${date(_from!)} – ${date(_to!)}'),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('filter-receiver-phone'),
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'SĐT người nhận'),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const Key('filter-clear'),
                onPressed: () => Navigator.pop(context, const OrderFilters()),
                child: const Text('Xoá lọc'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PrimaryButton(
                'Áp dụng',
                key: const Key('filter-apply'),
                onPressed: () => Navigator.pop(
                  context,
                  OrderFilters(
                    status: _status,
                    from: _from,
                    to: _to,
                    receiverPhone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class OrderCard extends StatelessWidget {
  const OrderCard({super.key, required this.order, required this.onTap});
  final OrderSummary order;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final o = order;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(o.code, style: appText(size: 14.5, weight: FontWeight.w800)),
              const SizedBox(width: 8),
              StatusPill(o.status, paymentMethod: o.paymentMethod, paymentStatus: o.paymentStatus),
              const Spacer(),
              Text(money(o.totalFee), style: appText(size: 14.5, weight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 8),
          _addr('map-pin', AppColors.orange, o.pickupAddress),
          const SizedBox(height: 4),
          _addr('target', AppColors.green, o.dropoffAddress),
          const SizedBox(height: 6),
          Text('${dateTime(o.createdAt)} • ${o.vehicleTypeName} • ${o.paymentMethod == 'PayOS' ? 'PayOS' : 'Tiền mặt'}', style: appText(size: 11.5, color: AppColors.muted)),
        ],
      ),
    );
  }

  Widget _addr(String icon, Color color, String text) => Row(
    children: [
      AppIcon(icon, size: 15, color: color),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: appText(size: 12.5, color: AppColors.secondary),
        ),
      ),
    ],
  );
}
