import 'package:window_manager/window_manager.dart';

/// 桌面端“真全屏”控制。
///
/// window_manager 0.5.x 的 Windows 实现有两个坑，这里统一规避：
/// 1. 窗口处于最大化时 SetFullScreen 会跳过 SetAsFrameless，导致撑满屏幕后
///    仍残留系统标题栏；因此进入前先 restore()，退出后按需重新 maximize()。
/// 2. SetFullScreen 内部使用 HWND_TOP，会把先设置的 TOPMOST 降级回普通层，
///    任务栏“始终置顶”时就会盖住窗口；因此置顶放在 setFullScreen 之后。
class DesktopFullscreenController {
  DesktopFullscreenController._();

  static bool? _alwaysOnTopBeforeFullscreen;
  static bool _wasMaximized = false;
  static bool _active = false;

  static bool get isActive => _active;

  static Future<void> enter() async {
    if (_active) return;
    try {
      _wasMaximized = await windowManager.isMaximized();
    } catch (_) {
      _wasMaximized = false;
    }
    try {
      _alwaysOnTopBeforeFullscreen = await windowManager.isAlwaysOnTop();
    } catch (_) {
      _alwaysOnTopBeforeFullscreen = null;
    }
    _active = true;
    try {
      if (_wasMaximized) {
        try {
          await windowManager.restore();
        } catch (_) {
          // 还原失败不影响继续全屏。
        }
      }
      await windowManager.setFullScreen(true);
      try {
        await windowManager.setAlwaysOnTop(true);
        await windowManager.focus();
      } catch (_) {
        // 某些窗口管理器不支持置顶/聚焦，忽略即可。
      }
    } catch (error) {
      await _restoreAfterError();
      rethrow;
    }
  }

  static Future<void> exit() async {
    if (!_active && _alwaysOnTopBeforeFullscreen == null) {
      if (await windowManager.isFullScreen()) {
        await windowManager.setFullScreen(false);
      }
      return;
    }
    try {
      await windowManager.setFullScreen(false);
    } finally {
      await _restoreAfterError();
    }
  }

  static Future<void> _restoreAfterError() async {
    final previous = _alwaysOnTopBeforeFullscreen ?? false;
    try {
      await windowManager.setAlwaysOnTop(previous);
    } catch (_) {
      // 窗口已销毁时忽略置顶恢复失败。
    }
    if (_wasMaximized) {
      try {
        await windowManager.maximize();
      } catch (_) {
        // 重新最大化失败时保持普通窗口即可。
      }
    }
    _wasMaximized = false;
    _alwaysOnTopBeforeFullscreen = null;
    _active = false;
  }
}
