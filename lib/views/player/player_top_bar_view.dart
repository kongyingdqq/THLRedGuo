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
    final double extraTop = topPadding > 0
        ? (topPadding + (compact ? 4.0 : 8.0))
        : (compact ? 8.0 : 8.0);
    final double leftPadding = mediaPadding.left + 8.0;
    final double rightPadding = mediaPadding.right + 8.0;
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(top: extraTop, left: leftPadding, right: rightPadding),
        child: Row(
          children: [
            _iconButton(
              tooltip: fullscreen ? '退出全屏' : '返回',
              onPressed: fullscreen ? onFullscreen : onBack,
              icon: fullscreen
                  ? Icons.arrow_back_rounded
                  : Icons.arrow_back_ios_new_rounded,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.white,
                  shadows: [
                    Shadow(
                      blurRadius: 6,
                      color: AppColors.black,
                    ),
                  ],
                ),
              ),
            ),
            if (episodeBadge != null && episodeBadge!.isNotEmpty) ...[
              const SizedBox(width: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.black35,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.white15, width: 0.8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: Text(
                    episodeBadge!,
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.white,
                      shadows: [
                        Shadow(blurRadius: 4, color: AppColors.black),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            if (showClock) ...[
              const SizedBox(width: 10),
              const _SystemClock(),
            ],
            if (onCast != null)
              _iconButton(
                key: const ValueKey('player-cast-button'),
                tooltip: casting ? '正在投屏' : '投屏',
                onPressed: onCast!,
                highlighted: casting,
                icon: casting
                    ? Icons.cast_connected_rounded
                    : Icons.cast_rounded,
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
        fontSize: 13.5,
        fontFeatures: [FontFeature.tabularFigures()],
        fontWeight: FontWeight.w500,
        color: AppColors.white70,
        shadows: [
          Shadow(blurRadius: 4, color: AppColors.black),
        ],
      ),
    );
  }
}
