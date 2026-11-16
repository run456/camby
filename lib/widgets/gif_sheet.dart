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

/// 双手柄 GIF 选段时间轴。最长 8 秒，最短 0.5 秒。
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
  late RangeValues _values;

  @override
  void initState() {
    super.initState();
    final normalized = normalizeClipRange(
      start: widget.initialStart,
      end: widget.initialEnd,
      durationHint: widget.totalDuration,
    );
    _values = RangeValues(normalized.start, normalized.end);
  }

  void _onChanged(RangeValues next) {
    const maxLen = 8.0;
    const minLen = 0.5;
    var start = next.start;
    var end = next.end;
    if (end - start > maxLen) {
      final movedStart = (start - _values.start).abs();
      final movedEnd = (end - _values.end).abs();
      if (movedStart >= movedEnd) {
        start = end - maxLen;
      } else {
        end = start + maxLen;
      }
    }
    if (end - start < minLen) {
      if (start < _values.start) {
        end = start + minLen;
      } else {
        start = end - minLen;
      }
    }
    setState(() => _values = RangeValues(start, end));
  }

  @override
  Widget build(BuildContext context) {
    final duration = _values.end - _values.start;
    return AppSheet(
      title: '截取 GIF',
      compact: true,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 2),
          child: Text(
            '拖动双手柄选择片段，最长 8 秒',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.w.withValues(alpha: 0.72),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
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
            child: RangeSlider(
              values: _values,
              min: 0,
              max: widget.totalDuration <= 0 ? 1 : widget.totalDuration,
              divisions: widget.totalDuration <= 0
                  ? 1
                  : (widget.totalDuration * 10).round(),
              labels: RangeLabels(_fmtClip(_values.start), _fmtClip(_values.end)),
              onChanged: _onChanged,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Row(
            children: [
              Text(
                '${_fmtClip(_values.start)} — ${_fmtClip(_values.end)}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const Spacer(),
              Text(
                '时长 ${duration.toStringAsFixed(1)} 秒',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.w.withValues(alpha: 0.72),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => widget.onConfirm(
                GifClipRange(_values.start, _values.end),
              ),
              icon: const Icon(Icons.gif_box_outlined, size: 18),
              label: const Text('开始导出'),
            ),
          ),
        ),
      ],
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
    return AppSheet(
      title: 'GIF 已生成',
      compact: true,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.file(
                File(result.path),
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            result.path,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: AppColors.w.withValues(alpha: 0.66),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
          child: Text(
            '${result.duration.toStringAsFixed(1)} 秒 · '
            '${(result.bytes / 1024 / 1024).toStringAsFixed(2)} MB · 已保存到手机',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.w.withValues(alpha: 0.78),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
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
                              result.path,
                              mimeType: 'image/gif',
                            ),
                          ],
                          subject: result.path.split(Platform.pathSeparator).last,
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
