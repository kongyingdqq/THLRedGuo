import 'package:window_manager/window_manager.dart';

/// 桌面端“真全屏”控制。
///
/// window_manager 0.5.x 在 Windows 上使用 HWND_TOP 切换到显示器尺寸；当任务栏
/// 开启了“始终位于最前面”时，普通置顶层级仍会被任务栏遮挡。这里在全屏期间
/// 额外把窗口切到 HWND_TOPMOST，退出后恢复用户原来的置顶状态，从而实现真正
/// 覆盖任务栏的无边框全屏。
class DesktopFullscreenController {
  DesktopFullscreenController._();

  static bool? _alwaysOnTopBeforeFullscreen;
  static bool _active = false;

  static bool get isActive => _active;

  static Future<void> enter() async {
    if (_active) return;
    _alwaysOnTopBeforeFullscreen = await windowManager.isAlwaysOnTop();
    _active = true;
    try {
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setFullScreen(true);
      try {
        await windowManager.focus();
      } catch (_) {
        // 某些窗口管理器不支持 focus，忽略即可。
      }
    } catch (error) {
      final previous = _alwaysOnTopBeforeFullscreen ?? false;
      try {
        await windowManager.setAlwaysOnTop(previous);
      } catch (_) {
        // 保底恢复失败不影响异常上抛。
      }
      _alwaysOnTopBeforeFullscreen = null;
      _active = false;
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
      final previous = _alwaysOnTopBeforeFullscreen ?? false;
      try {
        await windowManager.setAlwaysOnTop(previous);
      } catch (_) {
        // 窗口已销毁时忽略置顶恢复失败。
      }
      _alwaysOnTopBeforeFullscreen = null;
      _active = false;
    }
  }
}
