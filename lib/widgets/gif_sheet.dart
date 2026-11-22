import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../player/gif_export.dart';
import '../theme.dart';
import 'glass_sheet.dart';

String _fmtClip(double seconds) {
  final s = seconds < 0 ? 0 : seconds.floor();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// v2.0.115：GIF 面板次要按钮统一为主题色。
///
/// [FilledButton.tonal] 默认取 `colorScheme.secondary`（App 里是紫色
/// 0xFF7B5CFF），导致"取消导出 / 复制路径"按钮在蓝色主题里格外突兀。
/// 这里显式用主题主色 [AppColors.primary] 做低透明底 + 主色字：既是主题色，
/// 又比实心 [FilledButton]（系统分享）轻一档，保留主次层次。深浅主题自适应。
ButtonStyle _themedTonalButtonStyle() => FilledButton.styleFrom(
      backgroundColor: AppColors.primary.withValues(alpha: 0.16),
      foregroundColor: AppColors.primary,
      disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.08),
      disabledForegroundColor: AppColors.primary.withValues(alpha: 0.4),
    );

/// 单滑块允许的最大起点。
///
/// v2.0.113 修复：8 秒只是**单段最长时长**，不是起点上界。此前把上界写成
/// `maxLen`，导致长片里当前播放进度（例如 01:20）被夹回 8 秒，用户看到的
/// GIF 总像是从片头开始。正确上界只由片长和当前时长决定。
double gifMaxStart({
  required double totalDuration,
  required double clipDuration,
}) {
  final total = totalDuration.isFinite && totalDuration > 0 ? totalDuration : 0.0;
  if (total <= 0) return 0.0;
  final d = clipDuration.isFinite && clipDuration > 0 ? clipDuration : 0.0;
  return (total - d).clamp(0.0, total).toDouble();
}

/// v2.0.117：会话内记住上次选的档位，重新打开面板时默认沿用。
GifQuality _lastGifQuality = GifQuality.high;

/// GIF 选段面板：单滑块选起点 + 时长芯片（2/4/6/8 秒）+ 导出档位，避免双手柄难点。
/// 最长 8 秒，最短 0.5 秒。
class GifClipSheet extends StatefulWidget {
  const GifClipSheet({
    super.key,
    required this.totalDuration,
    required this.initialStart,
    required this.initialEnd,
    required this.onConfirm,
  });

  final double totalDuration;
  final double initialStart;
  final double initialEnd;
  final ValueChanged<GifClipRange> onConfirm;

  @override
  State<GifClipSheet> createState() => _GifClipSheetState();
}

class _GifClipSheetState extends State<GifClipSheet> {
  // 守卫常量：最长 8 秒 / 微调步进（同时作为最短 0.5 秒）。
  static const maxLen = 8.0;
  static const minLen = 0.5;
  static const List<double> _durations = <double>[2, 4, 6, 8];

  late double _start;
  late double _duration;
  late GifQuality _quality;

  double get _total => widget.totalDuration > 0 ? widget.totalDuration : maxLen;
  double get _end => _start + _duration;
  double get _maxStart => gifMaxStart(
        totalDuration: _total,
        clipDuration: _duration,
      );

  @override
  void initState() {
    super.initState();
    final normalized = normalizeClipRange(
      start: widget.initialStart,
      end: widget.initialEnd,
      durationHint: widget.totalDuration,
    );
    // 时长芯片只提供 2/4/6/8 秒，选最接近初始选段、且不超过片长的一档。
    final wanted = normalized.duration;
    double best = _durations.first;
    for (final d in _durations) {
      if (d <= _total && (wanted - d).abs() < (wanted - best).abs()) best = d;
    }
    if (best > _total) {
      // 片长不足 2 秒（极短片）：用规整后的实际时长，芯片区禁用。
      _duration = normalized.duration.clamp(minLen, _total).toDouble();
    } else {
      _duration = best;
    }
    _start = normalized.start.clamp(0.0, _maxStart).toDouble();
    _quality = _lastGifQuality;
  }

  void _setQuality(GifQuality q) {
    setState(() {
      _quality = q;
      _lastGifQuality = q;
    });
  }

  void _setStart(double value) {
    setState(() => _start = value.clamp(0.0, _maxStart).toDouble());
  }

  void _setDuration(double value) {
    setState(() {
      _duration = value;
      _start = _start.clamp(0.0, _maxStart).toDouble();
    });
  }

  Widget _durationChip(double seconds) {
    final enabled = seconds <= _total;
    return ChoiceChip(
      label: Text('${seconds.toInt()}秒'),
      selected: (_duration - seconds).abs() < 0.01,
      onSelected: enabled ? (_) => _setDuration(seconds) : null,
      showCheckmark: false,
      selectedColor: AppColors.accent.withValues(alpha: 0.22),
      backgroundColor: AppColors.w.withValues(alpha: 0.06),
      disabledColor: AppColors.w.withValues(alpha: 0.03),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: enabled ? Colors.white : AppColors.w.withValues(alpha: 0.35),
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: AppColors.w.withValues(alpha: 0.16),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    );
  }

  /// 导出档位芯片（v2.0.120 三档）：480P·192色·18帧 / 540P·256色·18帧 /
  /// 720P·256色·20帧。标签精简为纯参数，色数在芯片组末尾单独标注。
  Widget _qualityChip(GifQuality q) {
    final selected = _quality == q;
    return ChoiceChip(
      label: Text(q.label),
      selected: selected,
      onSelected: (_) => _setQuality(q),
      showCheckmark: false,
      selectedColor: AppColors.accent.withValues(alpha: 0.22),
      backgroundColor: AppColors.w.withValues(alpha: 0.06),
      labelStyle: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: selected ? Colors.white : AppColors.w.withValues(alpha: 0.66),
      ),
      side: BorderSide(
        color: selected
            ? AppColors.accent.withValues(alpha: 0.5)
            : AppColors.w.withValues(alpha: 0.16),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: '截取 GIF',
      compact: true,
      // v2.0.120：收窄宽度 + 限制高度占比，弹窗四周留白、不再铺满屏幕；
      // 内容超高时在内部滚动，底部按钮始终可达。
      maxWidth: 440,
      maxHeightFactor: 0.82,
      children: [
        // v2.0.119：整体收紧竖向间距，横屏矮屏尽量一屏放全，
        // 放不下时由 AppSheet 的可滚动 Column 兜底，底部按钮不再被裁。
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
          child: Text(
            '拖动滑块选起点，再选时长（最长 8 秒）',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.w.withValues(alpha: 0.72),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 0),
          child: SliderTheme(
            data: SliderThemeData(
              activeTrackColor: AppColors.accent,
              inactiveTrackColor: AppColors.w.withValues(alpha: 0.18),
              thumbColor: Colors.white,
              overlayColor: AppColors.accent.withValues(alpha: 0.22),
              valueIndicatorColor: AppColors.accent,
              showValueIndicator: ShowValueIndicator.always,
              trackHeight: 4,
            ),
            child: Slider(
              value: _start.clamp(0.0, _maxStart < 0 ? 0 : _maxStart),
              min: 0,
              max: _maxStart < 0 ? 1 : _maxStart,
              divisions: _maxStart <= 0 ? 1 : (_maxStart * 2).round(),
              label: _fmtClip(_start),
              onChanged: _maxStart <= 0 ? null : _setStart,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 2),
          child: Row(
            children: [
              Text(
                '${_fmtClip(_start)} — ${_fmtClip(_end)}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: '起点后退 0.5 秒',
                onPressed: _start <= 0 ? null : () => _setStart(_start - minLen),
                icon: const Icon(Icons.replay_5, size: 18),
                color: Colors.white,
                disabledColor: AppColors.w.withValues(alpha: 0.25),
                constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                padding: EdgeInsets.zero,
              ),
              IconButton(
                tooltip: '起点前进 0.5 秒',
                onPressed: _start >= _maxStart
                    ? null
                    : () => _setStart(_start + minLen),
                icon: const Icon(Icons.forward_5, size: 18),
                color: Colors.white,
                disabledColor: AppColors.w.withValues(alpha: 0.25),
                constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
          child: Row(
            children: [
              Text(
                '时长',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.w.withValues(alpha: 0.72),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  children: _durations.map(_durationChip).toList(),
                ),
              ),
              Text(
                '${_duration.toStringAsFixed(1)} 秒',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ],
          ),
        ),
        // v2.0.120：三档画质（480P·18帧 / 540P·18帧 / 720P·20帧），
        // 单独占一行 Wrap，避免和「画质」标签挤在一行把弹窗撑满。
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '画质',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.w.withValues(alpha: 0.72),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${_quality.width}P · ${_quality.colorLabel} · ${_quality.fps}帧',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 2,
                children: [
                  _qualityChip(GifQuality.compact),
                  _qualityChip(GifQuality.balanced),
                  _qualityChip(GifQuality.high),
                ],
              ),
            ],
          ),
        ),
      ],
      // v2.0.120：主操作按钮放到不滚动的页脚。此前面包在滚动 Column 里，
      // 横屏 840×390 下内容自然高度超过 maxHeightFactor 限高，底部按钮被挤到
      // 滚动区外只露一条边。固定在页脚后，内容区可滚动、按钮始终完整可见可点。
      footer: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: () => widget.onConfirm(
            GifClipRange(_start, _end, quality: _quality),
          ),
          icon: const Icon(Icons.gif_box_outlined, size: 18),
          label: const Text('开始导出'),
        ),
      ),
    );
  }
}

/// 导出进度：缓存片段 → 调色板 → GIF 编码，三段共用一条总进度。
class GifProgressSheet extends StatelessWidget {
  const GifProgressSheet({
    super.key,
    required this.controller,
    required this.onCancel,
  });

  final GifExportController controller;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: '正在生成 GIF',
      compact: true,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 4),
          child: ValueListenableBuilder<String>(
            valueListenable: controller.stage,
            builder: (_, stage, __) => Text(
              stage,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: ValueListenableBuilder<double>(
            valueListenable: controller.progress,
            builder: (_, value, __) => LinearProgressIndicator(
              value: value.clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: AppColors.w.withValues(alpha: 0.14),
              color: AppColors.accent,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: ValueListenableBuilder<String>(
            valueListenable: controller.detail,
            builder: (_, detail, __) => Text(
              detail.isEmpty ? '准备中…' : detail,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: AppColors.w.withValues(alpha: 0.66),
              ),
            ),
          ),
        ),
        // v2.0.110：失败详情常驻面板，可一键复制发给开发者。
        ValueListenableBuilder<String>(
          valueListenable: controller.lastError,
          builder: (_, error, __) {
            if (error.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Colors.red.withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '导出失败原因',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Colors.redAccent,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      error,
                      maxLines: 6,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.w.withValues(alpha: 0.86),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: error),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('错误详情已复制，可发给开发者'),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.copy, size: 14),
                        label: const Text('复制错误详情'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.tonal(
              // v2.0.115：tonal 默认取 secondary（紫色），与全局主题蓝不一致；
              // 显式覆盖为主题主色的低透明底 + 主色字，保留主次层次又统一配色。
              style: _themedTonalButtonStyle(),
              onPressed: onCancel,
              child: ValueListenableBuilder<String>(
                valueListenable: controller.stage,
                builder: (_, s, __) => Text(
                  s == '失败' ? '关闭' : '取消导出',
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 成功预览：本地文件已保存，可系统分享或复制路径。
class GifResultSheet extends StatelessWidget {
  const GifResultSheet({super.key, required this.result});

  final GifExportResult result;

  @override
  Widget build(BuildContext context) {
    // v2.0.111：预览与分享用 cache 文件（Android 11+ 无法用 File 读公共路径），
    // 展示 / 复制用 result.path（Download/Camby 公共路径或降级路径）。
    final preview = result.previewPath.isNotEmpty ? result.previewPath : result.path;
    final fileName = result.path.split(Platform.pathSeparator).last;
    return AppSheet(
      title: 'GIF 已生成',
      compact: true,
      maxWidth: 420,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 150),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(preview),
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            result.path,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: AppColors.w.withValues(alpha: 0.66),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Text(
            '${result.duration.toStringAsFixed(1)} 秒 · '
            '${(result.bytes / 1024 / 1024).toStringAsFixed(2)} MB · '
            '${result.isPublic ? "已保存到 Download/Camby" : "已保存到手机"}',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.w.withValues(alpha: 0.78),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () async {
                    try {
                      await SharePlus.instance.share(
                        ShareParams(
                          files: [
                            XFile(
                              preview,
                              mimeType: 'image/gif',
                            ),
                          ],
                          subject: fileName,
                        ),
                      );
                    } catch (_) {}
                  },
                  icon: const Icon(Icons.ios_share, size: 17),
                  label: const Text('系统分享'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonal(
                  style: _themedTonalButtonStyle(),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: result.path));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('GIF 路径已复制')),
                      );
                    }
                  },
                  child: const Text('复制路径'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
