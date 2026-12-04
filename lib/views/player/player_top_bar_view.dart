import 'dart:async';

import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';

/// 播放器顶部应用与返回栏（符合手机端与桌面端交互规范）
class PlayerTopBarView extends StatelessWidget {
  const PlayerTopBarView({
    super.key,
    required this.title,
    required this.fullscreen,
    required this.compact,
    required this.onBack,
    required this.onFullscreen,
    this.onCast,
    this.casting = false,
    this.episodeBadge,
    this.showClock = true,
    this.buttonsVisible = true,
  });

  final String title;
  final bool fullscreen;
  final bool compact;
  final VoidCallback onBack;
  final VoidCallback onFullscreen;
  final VoidCallback? onCast;
  final bool casting;

  /// 集数徽章文案，例如「第 3 集 / 共 80 集」；为空时不显示。
  final String? episodeBadge;

  /// 是否在右侧显示实时系统时间（HH:mm）。
  final bool showClock;

  /// 返回/投屏等按钮是否可见。桌面端顶栏常显时，仅按钮随控制条淡入淡出，
  /// 文字信息（剧名/集数/时钟）保持常显。
  final bool buttonsVisible;

  Widget _buttonSlot({required Widget child}) => AnimatedOpacity(
    opacity: buttonsVisible ? 1.0 : 0.0,
    duration: const Duration(milliseconds: 200),
    curve: Curves.easeInOut,
    child: IgnorePointer(ignoring: !buttonsVisible, child: child),
  );

  Widget _iconButton({
    Key? key,
    required String tooltip,
    required VoidCallback onPressed,
    required IconData icon,
    bool highlighted = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: highlighted ? AppColors.hongguoRed : AppColors.black35,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: highlighted ? AppColors.hongguoRed : AppColors.white15,
          width: 0.8,
        ),
      ),
      child: IconButton(
        key: key,
        tooltip: tooltip,
        constraints: const BoxConstraints.tightFor(width: 42, height: 42),
        padding: EdgeInsets.zero,
        onPressed: onPressed,
        icon: Icon(icon, color: AppColors.white),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final mediaPadding = fullscreen ? MediaQuery.paddingOf(context) : EdgeInsets.zero;
    final topPadding = mediaPadding.top;
    // 尽量贴近屏幕顶部；全屏时只保留安全区高度，不再额外留白。
    final double extraTop = topPadding > 0 ? topPadding + 2.0 : 2.0;
    final double leftPadding = mediaPadding.left + 6.0;
    final double rightPadding = mediaPadding.right + 6.0;
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(top: extraTop, left: leftPadding, right: rightPadding),
        child: Row(
          children: [
            _buttonSlot(
              child: _iconButton(
                tooltip: fullscreen ? '退出全屏' : '返回',
                onPressed: fullscreen ? onFullscreen : onBack,
                icon: fullscreen
                    ? Icons.arrow_back_rounded
                    : Icons.arrow_back_ios_new_rounded,
              ),
            ),
            const SizedBox(width: 6),
            // 文字信息（剧名/集数/时钟）点击穿透，不拦截视频手势。
            Expanded(
              child: IgnorePointer(
                child: Row(
                  children: [
                    Flexible(
                      fit: FlexFit.loose,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.white,
                          shadows: [
                            Shadow(blurRadius: 4, color: AppColors.black),
                          ],
                        ),
                      ),
                    ),
                    if (episodeBadge != null && episodeBadge!.isNotEmpty) ...[
                      const SizedBox(width: 7),
                      Flexible(
                        fit: FlexFit.loose,
                        child: Text(
                          '· $episodeBadge',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: AppColors.white70,
                            shadows: [
                              Shadow(blurRadius: 3, color: AppColors.black),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (showClock) ...[
              const SizedBox(width: 8),
              const IgnorePointer(child: _SystemClock()),
            ],
            if (onCast != null)
              _buttonSlot(
                child: _iconButton(
                  key: const ValueKey('player-cast-button'),
                  tooltip: casting ? '正在投屏' : '投屏',
                  onPressed: onCast!,
                  highlighted: casting,
                  icon: casting
                      ? Icons.cast_connected_rounded
                      : Icons.cast_rounded,
                ),
              ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

/// 播放器顶栏实时系统时间（HH:mm），每 15 秒刷新一次。
class _SystemClock extends StatefulWidget {
  const _SystemClock();

  @override
  State<_SystemClock> createState() => _SystemClockState();
}

class _SystemClockState extends State<_SystemClock> {
  Timer? _timer;
  String _text = _formatNow();

  static String _formatNow() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(now.hour)}:${two(now.minute)}';
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      final next = _formatNow();
      if (next != _text) {
        setState(() => _text = next);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      _text,
      style: const TextStyle(
        fontSize: 14,
        fontFeatures: [FontFeature.tabularFigures()],
        fontWeight: FontWeight.w500,
        color: AppColors.white70,
        shadows: [
          Shadow(blurRadius: 3, color: AppColors.black),
        ],
      ),
    );
  }
}
