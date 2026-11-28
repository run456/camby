import 'dart:io';

import 'package:camby/models.dart';
import 'package:camby/pages/library_page.dart';
import 'package:flutter_test/flutter_test.dart';

/// v2.0.140 回归测试：首页「查看全部」跨入口切库，媒体库页必须强制重载。
///
/// 历史 bug：LibraryPage 保活不重建，首页入口只改 selectedViewId，
/// _onStateChanged 走 _loadView(reset:false) 命中旧 _viewItems 直接返回，
/// 显示上一个库的媒体，直到手动下拉刷新。
void main() {
  String src(String path) => File(path).readAsStringSync();

  group('needsViewReload（切库判定，纯逻辑）', () {
    test('首页「查看全部」从库A换到库B → 需要重载', () {
      expect(LibraryPage.needsViewReload('libA', 'libB'), isTrue);
    });

    test('库内 chip 切到虚拟库（最近添加）→ 需要重载', () {
      expect(LibraryPage.needsViewReload('libA', kRecentViewId), isTrue);
      expect(LibraryPage.needsViewReload('libA', kContinueViewId), isTrue);
    });

    test('首次进入（applied 为 null）→ 需要重载', () {
      expect(LibraryPage.needsViewReload(null, 'libA'), isTrue);
    });

    test('退出到「全部」（current 为 null）→ 需要重载', () {
      expect(LibraryPage.needsViewReload('libA', null), isTrue);
    });

    test('viewId 没变（播放进度等其它 notify）→ 不重载', () {
      expect(LibraryPage.needsViewReload('libA', 'libA'), isFalse);
      expect(LibraryPage.needsViewReload(null, null), isFalse);
    });
  });

  group('源码守卫', () {
    String page() => src('lib/pages/library_page.dart');

    test('_onStateChanged 用 needsViewReload 检测变化并 reset:true 强制重载', () {
      final s = page();
      expect(s.contains('LibraryPage.needsViewReload(_appliedViewId, vid)'),
          isTrue);
      expect(
        s.contains("_viewItems = null;\n      _cacheKey = '';\n      _loadView(reset: true);"),
        isTrue,
      );
    });

    test('_loadView 有 await 期间 viewId 变化的竞态防护', () {
      final s = page();
      expect(s.contains('state.selectedViewId != vid'), isTrue);
      // 过期结果要复位 _viewLoading，避免转圈残留
      expect(s.contains('setState(() => _viewLoading = false);\n        return;'),
          isTrue);
    });

    test('_selectView 不再自己重复清空重载（交给 _onStateChanged 统一处理）', () {
      final s = page();
      final sel = s.substring(
        s.indexOf('void _selectView(String? id)'),
        s.indexOf('Future<void> _onRefresh'),
      );
      expect(sel.contains('_viewItems = null'), isFalse);
      expect(sel.contains('_loadView(reset: true)'), isFalse);
      expect(sel.contains('state.selectedViewId = id'), isTrue);
    });

    test('版本号升到 2.0.140 (340)', () {
      expect(src('pubspec.yaml').contains('version: 2.0.144+344'), isTrue);
    });
  });
}
