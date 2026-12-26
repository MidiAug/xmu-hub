import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/features/ta_grading/ta_assignment_controller.dart';
import 'package:xmu_hub/features/ta_grading/ta_models.dart';

import '../fixtures/ta_http_fixture.dart';

void main() {
  late TaHttpFixture http;
  late TaAssignmentController controller;
  final messages = <String>[];

  setUp(() async {
    messages.clear();
    http = TaHttpFixture();
    final repository = await http.repository();
    addTearDown(repository.dispose);
    controller = TaAssignmentController(
      repository: repository,
      courseId: 91,
      assignment: TaAssignment.parse(http.assignment),
      canPoll: () => true,
      onMessage: (message, {required error}) => messages.add(message),
    );
    addTearDown(controller.dispose);
  });

  Future<void> load() async {
    await controller.load();
    await pumpEventQueue();
  }

  test(
    'publishes complete scores, caches the roster and preserves zero',
    () async {
      http.scores[1] = 0;
      await load();
      expect(controller.detail!.canGrade, isTrue);
      expect(controller.summary.graded, 1);
      expect(controller.students, hasLength(3));
      expect(controller.students.first.score, 0);
      expect(controller.students.last.score, isNull);
      final snapshot = await controller.repository.restoreStudents(91, 81);
      expect(snapshot!.students.first.score, 0);
      expect(
        http.requests.where((r) => r.uri.path.endsWith('/homework-scores')),
        hasLength(1),
      );
    },
  );

  test('rejects invalid inline scores and saves a valid draft once', () async {
    await load();
    final student = controller.students.first;
    await controller.saveInline(student, '101');
    await controller.saveInline(controller.students.last, '80');
    expect(messages, hasLength(2));
    expect(http.scores, isEmpty);
    controller.scoreDrafts[1] = '85.5';
    await controller.saveInline(student, '85.5');
    expect(controller.scoreDrafts, isEmpty);
    expect(controller.students.first.score, 85.5);
    expect(controller.savingStudent, isNull);
    expect(http.requests.where((r) => r.method == 'PUT'), hasLength(1));
  });

  test(
    'CSV validation blocks invalid rows, then skips existing and unsubmitted scores',
    () async {
      http.scores[1] = 75;
      await load();
      await controller.importCsv(() async => 'user_no,score\n0002,150');
      expect(controller.rows.single.issue, isNotNull);
      await controller.submit();
      expect(http.scores, {1: 75});
      await controller.importCsv(
        () async => 'user_no,score\n0001,99\n0002,80\n0003,72',
      );
      await controller.submit();
      expect(controller.rows.map((row) => row.status), [
        TaRowStatus.skipped,
        TaRowStatus.saved,
        TaRowStatus.skipped,
      ]);
      expect(http.scores, {1: 75, 2: 80});
      expect(controller.students[1].score, 80);
      expect(controller.summary.graded, 2);
    },
  );

  test('ZIP cooldown, stale package polling and cancellation', () async {
    await load();
    int checks() =>
        http.requests.where((r) => r.uri.path.contains('/zip-status/')).length;
    expect(checks(), 1);
    await controller.checkZip();
    expect(checks(), 1);
    final polled = Completer<void>();
    http.intercept = (request) async {
      if (request.uri.path.contains('/zip-status/') && checks() == 4) {
        polled.complete();
      }
      return null;
    };
    await controller.pack();
    await pumpEventQueue();
    expect(controller.polling, isTrue);
    expect(controller.downloadMatchesScope, isFalse);
    await polled.future.timeout(const Duration(seconds: 10));
    await pumpEventQueue();
    expect(controller.polling, isTrue);
    controller.cancelPolling();
    expect(controller.polling, isFalse);
    controller.stop();
    expect(controller.active, isFalse);
  });

  test('cancelled in-flight ZIP check cannot schedule another poll', () async {
    await load();
    final gate = Completer<void>();
    final checking = Completer<void>();
    http.intercept = (request) async {
      if (http.packed && request.uri.path.contains('/zip-status/')) {
        checking.complete();
        await gate.future;
      }
      return null;
    };
    await controller.pack();
    await checking.future;
    controller.cancelPolling();
    gate.complete();
    await pumpEventQueue();
    expect(controller.zipBusy, isFalse);
    expect(controller.building, isTrue);
    expect(controller.polling, isFalse);
  });

  test(
    'a fresh package matches only the submitted selection captured at start',
    () async {
      await load();
      controller.selected.add(1);
      http.intercept = (request) async {
        if (request.uri.path.endsWith('/zip')) {
          http.zip = {'id': 72, 'status': 'ready', 'key': 'b' * 40};
        }
        return null;
      };
      await controller.pack();
      await pumpEventQueue();
      expect(controller.downloadMatchesScope, isTrue);
      expect(controller.polling, isFalse);
      controller.selected.add(2);
      expect(controller.downloadMatchesScope, isFalse);
    },
  );

  test('restored roster survives a failed detail refresh', () async {
    final roster = await controller.repository.students(91, 81);
    await controller.repository.cacheStudents(91, 81, roster);
    http.intercept = (r) async => TaHttpFixture.response({}, 404);
    await controller.load();
    expect(controller.rosterReady, isTrue);
    expect(controller.students, hasLength(3));
    expect(messages.single, contains('保留已加载'));
  });

  test(
    'stopping during a pending load suppresses late notifications',
    () async {
      final gate = Completer<void>();
      final started = Completer<void>();
      http.intercept = (r) async {
        if (r.uri.path.endsWith('/students')) {
          started.complete();
          await gate.future;
        }
        return null;
      };
      final loading = controller.load();
      await started.future;
      controller.stop();
      controller.addListener(() => fail('late notification'));
      gate.complete();
      await loading;
      expect(controller.rosterReady, isFalse);
    },
  );
}
