import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:xmu_hub/core/storage/json_disk_cache.dart';
import 'package:xmu_hub/core/network/request_failure.dart';
import 'ta_batch.dart';
import 'ta_csv.dart';
import 'ta_models.dart';
import 'ta_repository.dart';

class TaAssignmentController extends ChangeNotifier {
  TaAssignmentController({
    required TaGradingRepository repository,
    required this.courseId,
    required this.assignment,
    required this.onMessage,
    required this.canPoll,
  }) : _parent = repository,
       _repository = repository.fork(),
       _summary = assignment;

  final TaGradingRepository _parent;
  final int courseId;
  final TaAssignment assignment;
  final void Function(String, {required bool error}) onMessage;
  final bool Function() canPoll;
  bool _disposed = false;
  bool get active => !_disposed && _repository.active;
  TaGradingRepository get repository => _repository;
  bool get batchRunning => _batch.running;
  void stopBatch() {
    _batch.stop();
    _changed();
  }

  void stop() {
    _batch.stop();
    _repository.dispose();
    cancelPolling();
    _zipCooldown?.cancel();
  }

  int _pollGeneration = 0;
  bool get polling => _poll?.isActive ?? false;

  void cancelPolling() {
    // An in-flight status response must not restart a cancelled poll.
    _pollGeneration++;
    _poll?.cancel();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }

  void _changed() {
    if (active) notifyListeners();
  }

  void _message(String text, {bool error = false}) {
    if (active) onMessage(text, error: error);
  }

  void setOverwrite(bool value) {
    _overwrite = value;
    _changed();
  }

  void setAllowUnsubmitted(bool value) {
    _allowUnsubmitted = value;
    _changed();
  }

  TaAssignment? get detail => _detail;
  TaAssignment get summary => _summary;
  List<TaStudent> get students => _students;
  int? get savingStudent => _savingStudent;
  bool get rosterReady => _rosterReady;
  bool get refreshingRoster => _refreshingRoster;
  TaZip? get zip => _zip;
  bool get building => _building;
  bool get zipBusy => _zipBusy;
  bool get importing => _importing;
  String? get zipMessage => _zipMessage;
  bool get zipCoolingDown => _zipCoolingDown;
  List<TaGradeRow> get rows => _rows;
  String? get csvError => _csvError;
  bool get overwrite => _overwrite;
  bool get allowUnsubmitted => _allowUnsubmitted;

  final TaGradingRepository _repository;
  TaAssignment? _detail;
  late TaAssignment _summary;
  List<TaStudent> _students = [];
  final selected = <int>{};
  final scoreDrafts = <int, String>{};
  final _localScores = <int, double>{};
  int? _savingStudent;
  bool _rosterReady = false, _refreshingRoster = false;
  TaZip? _zip, _oldZip;
  Set<int>? _requestedStudentIds, _packedStudentIds;
  bool _building = false, _zipBusy = false, _importing = false;
  String? _zipMessage;
  Timer? _poll;
  int _checks = 0;
  bool _zipCoolingDown = false;
  Timer? _zipCooldown;
  List<TaGradeRow> _rows = [];
  String? _csvError;
  bool _overwrite = false, _allowUnsubmitted = false;
  final _batch = TaGradeBatch();

  List<int> get packTargets => [
    for (final student in _students)
      if (student.submitted &&
          (selected.isEmpty || selected.contains(student.id)))
        student.id,
  ];

  bool get downloadMatchesScope =>
      _zip?.download != null &&
      !_building &&
      _packedStudentIds != null &&
      setEquals(_packedStudentIds, packTargets.toSet());
  Future<void> load({bool refreshSummary = false}) async {
    if (!active ||
        _refreshingRoster ||
        _batch.running ||
        _savingStudent != null) {
      return;
    }
    _refreshingRoster = true;
    _localScores.clear();
    try {
      final cached = await _repository.restoreStudents(courseId, assignment.id);
      if (!active) return;
      if (cached != null && !_rosterReady) {
        _students = cached.students;
        _rosterReady = true;
        _changed();
      }
      final detail = await _repository.detail(courseId, assignment.id);
      if (!active) return;
      _detail = detail;
      // Activity detail has no count fields in the captured response. Counts
      // come from the course assignment list, never the parser's zero defaults.
      final assignments = await _repository.assignments(
        courseId,
        refresh: refreshSummary,
      );
      if (!active) return;
      _summary = assignments.firstWhere(
        (a) => a.id == assignment.id,
        orElse: () => _summary,
      );
      _changed();
      final epoch = JsonDiskCache.captureWriteEpoch();
      final students = await _repository.students(courseId, assignment.id);
      if (!active) return;
      _students = [
        for (final s in students)
          if (_localScores.containsKey(s.id))
            s.withScore(_localScores[s.id])
          else
            s,
      ];
      _rosterReady = true;
      selected.removeWhere((id) => !_students.any((s) => s.id == id));
      _changed();
      await _repository.cacheStudents(
        courseId,
        assignment.id,
        _students,
        clearEpoch: epoch,
      );
      unawaited(checkZip());
    } catch (_) {
      if (!active) return;
      if (!_rosterReady) rethrow;
      _message('更新失败，保留已加载的名单和成绩');
    } finally {
      _refreshingRoster = false;
      _changed();
    }
  }

  Future<void> checkZip() async {
    if (!active || _zipBusy || !canPoll()) {
      return;
    }
    if (_zipCoolingDown) {
      return;
    }
    final generation = _pollGeneration;
    _zipCoolingDown = true;
    _zipCooldown?.cancel();
    _zipCooldown = Timer(const Duration(seconds: 5), () {
      _zipCoolingDown = false;
      _changed();
    });
    _zipBusy = true;
    try {
      final zip = await _repository.zipStatus(assignment.id);
      if (!active) {
        return;
      }
      final fresh =
          _oldZip == null || zip.id != _oldZip!.id || zip.key != _oldZip!.key;
      if (!_building || fresh && zip.download != null) {
        if (!_building && (_zip?.id != zip.id || _zip?.key != zip.key)) {
          _packedStudentIds = null;
        }
        _zip = zip;
        if (_building && zip.download != null) {
          _packedStudentIds = _requestedStudentIds;
        }
        if (zip.download != null) {
          _building = false;
          _zipMessage = null;
        }
      }
      if (zip.status == 'failed' || zip.status == 'error') {
        _building = false;
        _zipMessage = '服务器打包失败，可重新打包';
      }
    } catch (error) {
      if (active) _zipMessage = requestFailureMessage(error);
    } finally {
      _zipBusy = false;
      _changed();
      if (active &&
          generation == _pollGeneration &&
          _building &&
          ++_checks < 60) {
        _poll?.cancel();
        _poll = Timer(const Duration(seconds: 5), checkZip);
      }
    }
  }

  Future<void> pack() async {
    if (_zipBusy || _building || _batch.running || !active) {
      return;
    }
    // Search and submission filters are only a view. Capture the complete
    // assignment scope before awaiting the previous package status.
    final targets = packTargets;
    final all = _students.map((s) => s.id).toList();
    if (targets.isEmpty) {
      _message('当前范围没有已提交的学生');
      return;
    }
    _poll?.cancel();
    _zipBusy = true;
    _zipMessage = null;
    _requestedStudentIds = targets.toSet();
    _packedStudentIds = null;
    _changed();
    try {
      // Obtain a baseline immediately before re-packaging; stale ready packages
      // remain hidden until the server returns a different package identity.
      _oldZip = await _repository.zipStatus(assignment.id);
      if (!active) {
        return;
      }
      _zip = null;
      _building = true;
      _checks = 0;
      _changed();
      await _repository.startZip(assignment.id, targets, all);
      if (active) _zipMessage = '服务器正在打包，请稍候';
    } catch (error) {
      if (active) {
        _zipMessage = _building
            ? '打包请求未确认，请检查状态后再决定是否重新打包'
            : requestFailureMessage(error);
      }
    } finally {
      _zipBusy = false;
      _zipCooldown?.cancel();
      _zipCoolingDown = false;
      _changed();
      if (active && _building) {
        unawaited(checkZip());
      }
    }
  }

  Future<void> importCsv(Future<String?> Function() readCsv) async {
    if (_batch.running || _importing || !active) {
      return;
    }
    _importing = true;
    _csvError = null;
    _changed();
    try {
      final text = await readCsv();
      if (text == null || !active) {
        return;
      }
      final rows = parseTaCsv(text, _students);
      _rows = rows;
      _overwrite = false;
      _allowUnsubmitted = false;
      _changed();
    } on FormatException catch (error) {
      _csvError = error.message;
    } catch (_) {
      _csvError = '无法读取 CSV，请检查文件编码与访问权限';
    } finally {
      if (active) {
        _importing = false;
        _changed();
      }
    }
  }

  Future<void> submit() async {
    if (_batch.running ||
        _savingStudent != null ||
        _importing ||
        !active ||
        _detail?.canGrade != true) {
      return;
    }
    _parent.markAssignmentsStale(courseId);
    await _batch.run(
      repository: _repository,
      activityId: assignment.id,
      rows: _rows,
      overwrite: _overwrite,
      allowUnsubmitted: _allowUnsubmitted,
      onChanged: _changed,
    );
    if (!active) {
      return;
    }
    final saved = {
      for (final row in _rows)
        if (row.status == TaRowStatus.saved)
          row.student!.id: double.parse(row.score),
    };
    _students = [
      for (final student in _students)
        if (saved.containsKey(student.id))
          student.withScore(saved[student.id])
        else
          student,
    ];
    _localScores.addAll(saved);
    scoreDrafts.removeWhere((id, _) => saved.containsKey(id));
    _changed();
    try {
      await _repository.cacheStudentScores(courseId, assignment.id, saved);
    } catch (_) {
      if (!active) return;
      rethrow;
    }
    if (!active) return;
    await _refreshSummary();
  }

  Future<void> _refreshSummary() async {
    try {
      _repository.markAssignmentsStale(courseId);
      final assignments = await _repository.assignments(courseId);
      if (!active) {
        return;
      }
      _summary = assignments.firstWhere(
        (a) => a.id == assignment.id,
        orElse: () => _summary,
      );
      _changed();
    } catch (_) {
      if (active) {
        _message('作业进度未更新，请稍后刷新');
      }
    }
  }

  Future<void> saveInline(TaStudent student, String text) async {
    if (_batch.running ||
        _importing ||
        !active ||
        _detail?.canGrade != true ||
        _savingStudent != null) {
      return;
    }
    if (!student.submitted) {
      _message('未提交作业不能直接评分');
      return;
    }
    final score = text.trim();
    final issue = taPercentageScoreIssue(score);
    if (issue != null) {
      _message(issue, error: true);
      return;
    }
    _savingStudent = student.id;
    final row = TaGradeRow(
      line: 1,
      number: student.number,
      score: score,
      student: student,
    );
    _parent.markAssignmentsStale(courseId);
    try {
      await _batch.run(
        repository: _repository,
        activityId: assignment.id,
        rows: [row],
        overwrite: true,
        allowUnsubmitted: false,
        onChanged: _changed,
      );
      if (!active) return;
      // A lost acknowledgement is resolved by a read, never by retrying a PUT.
      if (row.status == TaRowStatus.uncertain) {
        try {
          if (await _repository.currentScore(assignment.id, student.id) ==
              double.parse(score)) {
            row.status = TaRowStatus.saved;
          }
        } catch (_) {
          /* Keep the draft when the server is still unavailable. */
        }
      }
      if (!active) return;
      if (row.status == TaRowStatus.saved ||
          row.status == TaRowStatus.skipped) {
        final value = double.parse(score);
        _localScores[student.id] = value;
        scoreDrafts.remove(student.id);
        _students = [
          for (final s in _students)
            if (s.id == student.id) s.withScore(value) else s,
        ];
        _changed();
        _message(
          row.status == TaRowStatus.saved ? '${student.name}的成绩已保存' : '成绩未变化',
        );
        await _repository.cacheStudentScores(courseId, assignment.id, {
          student.id: value,
        });
        await _refreshSummary();
      } else {
        _message(
          row.status == TaRowStatus.uncertain
              ? '成绩同步失败，输入已保留，请稍后刷新'
              : '保存失败，输入已保留',
          error: true,
        );
      }
    } catch (_) {
      if (active) {
        _message('成绩同步失败，输入已保留', error: true);
      }
    } finally {
      _savingStudent = null;
      _changed();
    }
  }
}
