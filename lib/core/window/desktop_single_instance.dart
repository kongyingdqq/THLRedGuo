import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:window_manager/window_manager.dart';

/// 桌面端单实例检测（Windows / macOS）。
///
/// 使用本地回环 TCP 端口作为互斥锁：第一个实例绑定端口后驻留监听；
/// 后续实例绑定失败时连接该端口，先用魔数握手确认对端确实是同类应用，
/// 再请求主实例把已有窗口置前，然后本实例自行退出。
///
/// 之所以用纯 Dart 而不是改 C++ runner：本机透明加密使 runner 源码不可读，
/// 且构建脚本只提交 Dart 文件，runner 改动无法进入最终产物。
class DesktopSingleInstance {
  DesktopSingleInstance._();

  static final DesktopSingleInstance instance = DesktopSingleInstance._();

  // 高位固定端口，配合魔数握手，避免把无关程序的端口占用误判为已有实例。
  static const int _port = 47321;
  static const String _magic = 'THLRedLook.SingleInstance.v1';
  static const String _focusCommand = 'FOCUS';
  static const Duration _timeout = Duration(seconds: 2);

  ServerSocket? _server;

  /// 尝试成为主实例。
  /// true  = 本实例为主实例，继续正常启动；
  /// false = 已有同类实例在运行（已请求其置前），本实例应退出。
  Future<bool> acquire({
    required Future<void> Function() onFocusRequest,
  }) async {
    try {
      _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, _port);
      unawaited(_serve(onFocusRequest));
      return true;
    } on SocketException {
      // 端口被占用：连接对端并握手确认是不是同类实例。
      final existing = await _requestFocusFromExisting();
      return !existing;
    } catch (_) {
      // 任何异常都降级为允许启动，绝不因单实例检测阻塞应用。
      return true;
    }
  }

  Future<void> _serve(Future<void> Function() onFocusRequest) async {
    try {
      // ServerSocket 本身即 Stream<Socket>，直接监听即可。
      await for (final client in _server!) {
        unawaited(_handle(client, onFocusRequest));
      }
    } catch (_) {
      // 端口关闭时循环自然结束。
    }
  }

  Future<void> _handle(
    Socket client,
    Future<void> Function() onFocusRequest,
  ) async {
    try {
      // 先发魔数，证明自己是同类应用；再等待聚焦指令。
      client.add(utf8.encode(_magic));
      final command = await _readUntil(client, _focusCommand, _timeout);
      if (command.contains(_focusCommand)) {
        await onFocusRequest();
      }
    } catch (_) {
    } finally {
      client.destroy();
    }
  }

  /// 探测端口占用者是否为同类实例，是则请求其把窗口置前。
  Future<bool> _requestFocusFromExisting() async {
    Socket? client;
    try {
      client = await Socket.connect(
        InternetAddress.loopbackIPv4,
        _port,
        timeout: _timeout,
      );
      final greeting = await _readUntil(client, _magic, _timeout);
      if (!greeting.contains(_magic)) {
        // 占用端口的是无关程序，不把它当成已有实例。
        return false;
      }
      client.add(utf8.encode(_focusCommand));
      await client.flush();
      return true;
    } catch (_) {
      return false;
    } finally {
      client?.destroy();
    }
  }

  /// 读取 socket 数据直到出现 [sentinel] 或超时，返回累积文本。
  Future<String> _readUntil(
    Socket socket,
    String sentinel,
    Duration timeout,
  ) {
    final completer = Completer<String>();
    final buffer = StringBuffer();
    late StreamSubscription<List<int>> sub;
    late Timer timer;

    void finish() {
      if (completer.isCompleted) return;
      timer.cancel();
      unawaited(sub.cancel());
      completer.complete(buffer.toString());
    }

    timer = Timer(timeout, finish);
    sub = socket.listen(
      (data) {
        buffer.write(utf8.decode(data, allowMalformed: true));
        if (buffer.toString().contains(sentinel)) finish();
      },
      onError: (_) => finish(),
      onDone: finish,
      cancelOnError: false,
    );
    return completer.future;
  }

  void dispose() {
    _server?.close();
    _server = null;
  }
}
