import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import 'app_notice.dart';
import 'notification_inbox.dart';

class NotificationState {
  const NotificationState({this.showing, this.queue = const [], this.inbox = const [], this.serverUnread = 0});

  /// Banner đang hiện (null khi không có).
  final AppNotice? showing;

  /// Banner chờ tới lượt: hiện lần lượt, không đè lên nhau.
  final List<AppNotice> queue;

  /// Hộp thông báo, mới nhất trước: danh sách server đã lưu (B17) cùng các mục chỉ có trong phiên (tối đa 50).
  final List<AppNotice> inbox;

  /// Số chưa đọc server đếm (cả bảng, không chỉ phần đang hiện).
  final int serverUnread;

  /// Số trên chuông: chưa đọc ở server + mục chỉ có trong phiên chưa đọc.
  int get unread => serverUnread + inbox.where((n) => n.serverId == null && !n.read).length;

  NotificationState copyWith({AppNotice? showing, bool clearShowing = false, List<AppNotice>? queue, List<AppNotice>? inbox, int? serverUnread}) => NotificationState(
    showing: clearShowing ? null : (showing ?? this.showing),
    queue: queue ?? this.queue,
    inbox: inbox ?? this.inbox,
    serverUnread: serverUnread ?? this.serverUnread,
  );
}

/// Hàng đợi banner + hộp thông báo + chống trùng. Mọi nguồn (SignalR, kết quả thao tác, luồng tài xế) đều đẩy vào đây.
class NotificationCubit extends Cubit<NotificationState> {
  NotificationCubit({DateTime Function()? clock, NotificationInbox? inbox}) : _clock = clock ?? DateTime.now, _server = inbox, super(const NotificationState());

  static const inboxLimit = 50;
  static const dedupeWindow = Duration(seconds: 10);

  final DateTime Function() _clock;
  final NotificationInbox? _server;
  int _generation = 0; // đổi mỗi lần đăng xuất: kết quả tải trễ của phiên trước bị bỏ
  final _recent = <String, DateTime>{};
  final _pushed = StreamController<AppNotice>.broadcast();

  /// Phát mọi thông báo đã qua chống trùng: màn khác nghe để tải lại dữ liệu.
  Stream<AppNotice> get pushed => _pushed.stream;

  /// Cùng `type` và `orderId` trong 10 giây chỉ đẩy một lần (server dội lại, khách vừa tự thao tác xong...).
  ///
  /// Câu ngắn của thao tác (không lưu hộp thư: lỗi nhập liệu, "đã lưu"...) thì khác: mỗi lần bấm phải có phản hồi,
  /// nên không chống trùng theo thời gian. Câu mới thay ngay câu thao tác đang hiện (như SnackBar), chỉ bỏ qua
  /// khi đúng câu đó đang hiện.
  void push(AppNotice notice) {
    if (isClosed) return;
    if (!notice.persist) {
      _pushTransient(notice);
      return;
    }
    final key = '${notice.type}|${notice.orderId ?? ''}';
    final now = _clock();
    _recent.removeWhere((_, at) => now.difference(at) > dedupeWindow);
    final last = _recent[key];
    if (last != null && now.difference(last) <= dedupeWindow) return;
    _recent[key] = now;

    final inbox = notice.persist ? _withLocal(notice) : state.inbox;
    if (state.showing == null) {
      emit(state.copyWith(showing: notice, inbox: inbox));
    } else {
      emit(state.copyWith(queue: [...state.queue, notice], inbox: inbox));
    }
    if (!_pushed.isClosed) _pushed.add(notice);
  }

  void _pushTransient(AppNotice notice) {
    bool same(AppNotice n) => !n.persist && n.type == notice.type && n.title == notice.title && n.body == notice.body;
    final showing = state.showing;
    if (showing != null && same(showing)) return;
    final queue = state.queue.where((n) => n.persist).toList();
    if (showing == null || !showing.persist) {
      emit(state.copyWith(showing: notice, queue: queue));
    } else {
      // Đang hiện thông báo từ server: câu thao tác chờ ngay sau nó, trước các thông báo server khác.
      emit(state.copyWith(queue: [notice, ...queue]));
    }
    if (!_pushed.isClosed) _pushed.add(notice);
  }

  void dismissCurrent() {
    if (isClosed || state.showing == null) return;
    final queue = state.queue;
    emit(state.copyWith(showing: queue.firstOrNull, clearShowing: queue.isEmpty, queue: queue.isEmpty ? const [] : queue.sublist(1)));
  }

  /// Thêm một mục chỉ có trong phiên lên đầu hộp; các mục đã lưu ở server không bị cắt bởi giới hạn 50.
  List<AppNotice> _withLocal(AppNotice notice) {
    final saved = state.inbox.where((n) => n.serverId != null);
    final local = [notice, ...state.inbox.where((n) => n.serverId == null)].take(inboxLimit);
    return _sorted([...saved, ...local]);
  }

  static List<AppNotice> _sorted(Iterable<AppNotice> items) => items.toList()..sort((a, b) => b.at.compareTo(a.at));

  /// Mở hộp thông báo: đánh dấu đã đọc hết rồi tải lại danh sách từ server.
  Future<void> openInbox() async {
    await markAllRead();
    await refresh();
  }

  /// Tải danh sách đã lưu từ server (B17): thay các mục server cùng bản sao BE gửi trong phiên, giữ mục chỉ có trong phiên.
  /// Lỗi mạng thì giữ nguyên những gì đang có.
  Future<void> refresh() async {
    final server = _server;
    if (server == null || isClosed) return;
    final generation = _generation;
    final ServerInbox loaded;
    try {
      loaded = await server.fetch();
    } catch (_) {
      return;
    }
    if (isClosed || generation != _generation) return;
    final local = state.inbox.where((n) => n.serverId == null && !n.backend);
    emit(state.copyWith(inbox: _sorted([...loaded.items, ...local]), serverUnread: loaded.unread));
  }

  /// Mọi thông báo thành đã đọc ngay trong app, rồi báo server. Server lỗi thì lần mở sau sẽ thử lại.
  Future<void> markAllRead() async {
    if (isClosed || state.unread == 0) return;
    final hadServerUnread = state.serverUnread > 0;
    emit(state.copyWith(inbox: [for (final n in state.inbox) n.copyWith(read: true)], serverUnread: 0));
    if (!hadServerUnread) return;
    try {
      await _server?.markAllRead();
    } catch (_) {
      /* chưa báo được server */
    }
  }

  /// Đăng xuất: xoá banner, hàng đợi, hộp thư và bộ nhớ chống trùng.
  void clear() {
    _recent.clear();
    _generation++;
    if (!isClosed) emit(const NotificationState());
  }

  @override
  Future<void> close() async {
    await _pushed.close();
    return super.close();
  }
}
