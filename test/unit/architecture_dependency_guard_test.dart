import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Paths are relative to lib/. Delete entries as dependencies are removed.
// Keep individual cycle edges frozen so a new shortcut inside an SCC fails too.
const _coreFeatures = {
  'core/cache/course_catalog_store.dart -> features/rollcall/session_block.dart',
  'core/cache/course_rollcalls_store.dart -> features/rollcall/rollcall_models.dart',
  'core/cache/course_schedule_store.dart -> features/rollcall/session_block.dart',
  'core/cache/feature_session_cache.dart -> features/browser/browser_session.dart',
  'core/cache/history_candidates.dart -> features/rollcall/session_block.dart',
  'core/cache/history_candidates.dart -> features/schedule/course_period_clock.dart',
  'core/cache/scoped_swr_notifier.dart -> features/browser/browser_session.dart',
  'core/logging/http_log_summary.dart -> features/rollcall/rollcall_models.dart',
  'core/network/campus_cas_client.dart -> features/auth/ids_auth.dart',
  'core/session/assist_service.dart -> features/academic/academic_session.dart',
  'core/session/assist_service.dart -> features/auth/auth_models.dart',
  'core/session/assist_service.dart -> features/auth/auth_repository.dart',
};

const _platformFeatures = {
  'platform/android_monitor_shell.dart -> features/monitor/monitor_models.dart',
  'platform/android_monitor_store.dart -> features/monitor/monitor_models.dart',
  'platform/android_monitor_task.dart -> features/location/course_radar_store.dart',
  'platform/android_monitor_task.dart -> features/location/location_validation_store.dart',
  'platform/android_monitor_task.dart -> features/monitor/automatic_rollcall_answer.dart',
  'platform/android_monitor_task.dart -> features/monitor/monitor_engine.dart',
  'platform/android_monitor_task.dart -> features/rollcall/rollcall_models.dart',
  'platform/android_monitor_task.dart -> features/rollcall/rollcall_repository.dart',
  'platform/android_monitor_task.dart -> features/schedule/schedule_detection.dart',
  'platform/app_update_installer.dart -> features/update/app_release.dart',
  'platform/desktop_notification_content.dart -> features/rollcall/rollcall_models.dart',
  'platform/desktop_notifications.dart -> features/rollcall/rollcall_models.dart',
  'platform/desktop_shell.dart -> features/monitor/monitor_controller.dart',
  'platform/desktop_shell.dart -> features/rollcall/rollcall_models.dart',
  'platform/desktop_shell.dart -> features/settings/close_prefs_controller.dart',
  'platform/desktop_tray_status.dart -> features/monitor/monitor_controller.dart',
  'platform/platform_hooks.dart -> features/rollcall/rollcall_models.dart',
  'platform/shell_debug_preview.dart -> features/monitor/monitor_controller.dart',
};

const _platformApp = {
  'platform/android_monitor_notifications.dart -> app/app_brand.dart',
  'platform/android_monitor_shell.dart -> app/shell_navigation.dart',
  'platform/desktop_shell.dart -> app/app_brand.dart',
  'platform/desktop_shell.dart -> app/app_toast.dart',
  'platform/desktop_shell.dart -> app/close_ask_dialog.dart',
  'platform/desktop_shell.dart -> app/shell_navigation.dart',
  'platform/desktop_tray_status.dart -> app/app_brand.dart',
  'platform/platform_hooks.dart -> app/app_brand.dart',
  'platform/shell_debug_preview.dart -> app/app_toast.dart',
  'platform/windows_desktop_notifications.dart -> app/app_brand.dart',
};

const _featurePairs = {
  'features/academic <-> features/auth',
  'features/academic <-> features/grades',
  'features/agenda <-> features/campus',
  'features/assist <-> features/browser',
  'features/assist <-> features/monitor',
  'features/assist <-> features/rollcall',
  'features/assist <-> features/schedule',
  'features/campus <-> features/homework',
  'features/campus <-> features/location',
  'features/campus <-> features/rollcall',
  'features/campus <-> features/schedule',
  'features/campus <-> features/settings',
  'features/campus <-> features/study_resources',
  'features/campus_card <-> features/lifestyle',
  'features/history <-> features/rollcall',
  'features/homework <-> features/rollcall',
  'features/location <-> features/rollcall',
  'features/location <-> features/schedule',
  'features/monitor <-> features/rollcall',
  'features/monitor <-> features/schedule',
  'features/monitor <-> features/settings',
  'features/rollcall <-> features/schedule',
};

const _cycleEdges = {
  'app/academic_initialization.dart -> app/startup_prewarm.dart',
  'app/startup_prewarm.dart -> app/academic_initialization.dart',

  'core/session/assist_service.dart -> features/auth/auth_repository.dart',
  'features/auth/auth_repository.dart -> core/session/assist_service.dart',

  'features/assist/assist_controller.dart -> features/browser/browser_environment.dart',
  'features/assist/assist_controller.dart -> features/browser/browser_session.dart',
  'features/browser/browser_environment.dart -> features/browser/browser_session.dart',
  'features/browser/browser_session.dart -> features/assist/assist_controller.dart',
  'features/browser/browser_session.dart -> features/rollcall/rollcall_account.dart',
  'features/rollcall/rollcall_account.dart -> features/assist/assist_controller.dart',

  'app/app_adaptive_modal.dart -> app/app_dialogs.dart',
  'app/app_adaptive_modal.dart -> app/chrome.dart',
  'app/app_dialogs.dart -> app/app_form_controls.dart',
  'app/app_dialogs.dart -> app/app_icon_button.dart',
  'app/app_error_state.dart -> app/app_form_controls.dart',
  'app/app_error_state.dart -> app/chrome.dart',
  'app/app_form_controls.dart -> app/app_icon_button.dart',
  'app/app_form_controls.dart -> app/chrome.dart',
  'app/app_icon_button.dart -> app/chrome.dart',
  'app/app_skeleton.dart -> app/chrome.dart',
  'app/app_workspace_hub.dart -> app/chrome.dart',
  'app/chrome.dart -> app/app_adaptive_modal.dart',
  'app/chrome.dart -> app/app_dialogs.dart',
  'app/chrome.dart -> app/app_error_state.dart',
  'app/chrome.dart -> app/app_form_controls.dart',
  'app/chrome.dart -> app/app_icon_button.dart',
  'app/chrome.dart -> app/app_skeleton.dart',
  'app/chrome.dart -> app/app_workspace_hub.dart',
  'app/chrome.dart -> app/shell_tab_exit_guard.dart',
  'app/shell_tab_exit_guard.dart -> app/app_dialogs.dart',
};

typedef _Graph = Map<String, Set<String>>;

// Consume comments and strings as whole tokens. Only the first URI and
// conditional alternatives are dependencies (never "part of" or a condition).
final _tokens = RegExp(
  r"""//[^\n]*|/\*[\s\S]*?\*/|r?'''[\s\S]*?'''|"""
  r'''r?"""[\s\S]*?"""|'''
  r"""r?'(?:\\.|[^'\\])*'|r?"(?:\\.|[^"\\])*"|\w+|[^\s]""",
);

Iterable<String> _dependencies(String source, String code) sync* {
  var directive = false;
  var uriExpected = false;
  for (final match in _tokens.allMatches(code)) {
    final token = match[0]!;
    if (token.startsWith('//') || token.startsWith('/*')) continue;
    if (!directive) {
      directive = const {'import', 'export', 'part'}.contains(token);
      uriExpected = directive;
      continue;
    }
    if (token == ';') {
      directive = false;
      continue;
    }
    if (uriExpected && token != 'of') {
      final literal = token.replaceFirst(RegExp('^r'), '');
      final quote = literal[0];
      if (quote == "'" || quote == '"') {
        final n = literal.startsWith(quote * 3) ? 3 : 1;
        final path = literal.substring(n, literal.length - n);
        const prefix = 'package:xmu_hub/';
        if (path.startsWith(prefix)) {
          yield Uri.parse(path.substring(prefix.length)).normalizePath().path;
        } else if (!Uri.parse(path).hasScheme) {
          yield Uri.parse(source).resolve(path).path;
        }
      }
    }
    uriExpected = token == ')';
  }
}

_Graph _scan() {
  final root = Directory('lib');
  final files = {
    for (final file in root.listSync(recursive: true, followLinks: false))
      if (file is File && file.path.endsWith('.dart'))
        file.uri.path.substring(root.uri.path.length): file,
  };
  if (files.isEmpty) fail('No Dart files found in lib/');
  return {
    for (final entry in files.entries)
      entry.key: _dependencies(
        entry.key,
        entry.value.readAsStringSync(),
      ).where(files.containsKey).toSet(),
  };
}

String _module(String path) =>
    path.split('/').take(path.startsWith('features/') ? 2 : 1).join('/');

_Graph _modules(_Graph files) {
  final graph = <String, Set<String>>{};
  for (final MapEntry(key: source, value: targets) in files.entries) {
    final from = _module(source);
    graph[from] = (graph[from] ?? <String>{})
      ..addAll(targets.map(_module).where((to) => from != to));
  }
  return graph;
}

// Tarjan: only edges back to vertices still on the stack affect low links.
List<Set<String>> _cycles(_Graph graph) {
  final index = <String, int>{};
  final low = <String, int>{};
  final stack = <String>[];
  final active = <String>{};
  final cycles = <Set<String>>[];

  void visit(String v) {
    low[v] = index[v] = index.length;
    stack.add(v);
    active.add(v);
    for (final w in graph[v]!) {
      if (!index.containsKey(w)) {
        visit(w);
        if (low[w]! < low[v]!) low[v] = low[w]!;
      } else if (active.contains(w) && index[w]! < low[v]!) {
        low[v] = index[w]!;
      }
    }
    if (low[v] != index[v]) return;
    final component = <String>{};
    do {
      final w = stack.removeLast();
      active.remove(w);
      component.add(w);
    } while (!component.contains(v));
    if (component.length > 1) cycles.add(component);
  }

  for (final v in graph.keys) {
    if (!index.containsKey(v)) visit(v);
  }
  return cycles;
}

// Find a real return path for the offending edge, even in a branching SCC.
String _loop(_Graph graph, String from, String to) {
  final parent = <String, String>{to: from};
  final queue = [to];
  for (var i = 0; i < queue.length; i++) {
    final v = queue[i];
    if (v == from) {
      final path = [from];
      while (path.last != to) {
        path.add(parent[path.last]!);
      }
      return [from, ...path.reversed].join(' -> ');
    }
    for (final w in graph[v]!) {
      if (parent.containsKey(w)) continue;
      parent[w] = v;
      queue.add(w);
    }
  }
  throw StateError('Missing return path for $from -> $to');
}

void _check(
  Set<String> actual,
  Set<String> allowed,
  String fix, {
  String Function(String)? detail,
}) {
  final added = actual.difference(allowed).toList()..sort();
  final removed = allowed.difference(actual).toList()..sort();
  if (added.isEmpty && removed.isEmpty) return;
  fail(
    [
      if (added.isNotEmpty) ...[
        '禁止新增依赖。$fix',
        for (final edge in added) detail?.call(edge) ?? edge,
      ],
      if (removed.isNotEmpty) ...['依赖已消除，请同步删除以下白名单项以防回退：', ...removed],
    ].join('\n'),
  );
}

void main() {
  final files = _scan();
  final modules = _modules(files);
  for (final (from, to, allowed) in [
    ('core', 'features', _coreFeatures),
    ('platform', 'features', _platformFeatures),
    ('platform', 'app', _platformApp),
  ]) {
    test('$from -> $to reverse dependencies', () {
      _check(
        {
          for (final source in files.keys.where((s) => s.startsWith('$from/')))
            for (final target in files[source]!)
              if (target.startsWith('$to/')) '$source -> $target',
        },
        allowed,
        '将共享契约下沉或由上层注入实现。',
      );
    });
  }

  test('mutual feature dependencies', () {
    _check(
      {
        for (final a in modules.keys.where((s) => s.startsWith('features/')))
          for (final b in modules[a]!)
            if (b.startsWith('features/') &&
                a.compareTo(b) < 0 &&
                modules[b]!.contains(a))
              '$a <-> $b',
      },
      _featurePairs,
      '提取共享接口，消除一个方向的依赖。',
      detail: (pair) {
        final sides = pair.split(' <-> ');
        return [
          pair,
          for (final source in files.keys)
            if (sides.contains(_module(source)))
              for (final target in files[source]!)
                if (_module(source) != _module(target) &&
                    sides.contains(_module(target)))
                  '  $source -> $target',
        ].join('\n');
      },
    );
  });

  test('non-trivial file SCCs', () {
    final cycles = _cycles(files);
    _check(
      {
        for (final component in cycles)
          for (final source in component)
            for (final target in files[source]!.intersection(component))
              '$source -> $target',
      },
      _cycleEdges,
      '将共享模型或状态抽到独立文件，断开以下环路。',
      detail: (edge) {
        final sides = edge.split(' -> ');
        return _loop(files, sides.first, sides.last);
      },
    );
    expect(cycles.length, lessThanOrEqualTo(4));
  });

  test('scan conditional URIs, exports and parts without phantom edges', () {
    expect(
      _dependencies('app/a.dart', """
      // import 'ignored.dart';
      /* export 'ignored.dart'; */
      import 'dart:io';
      import 'package:xmu_hub/core/a.dart'
          if (dart.library.io) '../platform/io.dart';
      export /* comment */ './b.dart';
      part 'c.dart';
      part of 'parent.dart';
      const example = "import 'ignored.dart';";
    """),
      ['core/a.dart', 'platform/io.dart', 'app/b.dart', 'app/c.dart'],
    );
  });
}
