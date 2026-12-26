import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_selector/file_selector.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/homework/homework_providers.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'ta_repository.dart';

final taCsvReaderProvider = Provider<Future<String?> Function()>(
  (ref) => () async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'CSV 成绩表',
          extensions: ['csv'],
          mimeTypes: ['text/csv'],
        ),
      ],
    );
    if (file == null) return null;
    if (await file.length() > 5 * 1024 * 1024) {
      throw const FormatException('CSV 文件不能超过 5 MB');
    }
    return file.readAsString();
  },
);

final taRepositoryProvider = FutureProvider.autoDispose<TaGradingRepository>((
  ref,
) async {
  final (signedIn, ownerId) = ref.watch(
    authControllerProvider.select((s) => (s.isSignedIn, s.profile?.id)),
  );
  final scope = ref.watch(selectedRollcallAccountProvider);
  final http = ref.watch(homeworkRepositoryProvider).http;
  var alive = true;
  TaGradingRepository? repository;
  ref.onDispose(() {
    alive = false;
    repository?.dispose();
  });
  final userId = scope ?? ownerId;
  if (!signedIn || userId == null || userId <= 0) {
    throw StateError('请先登录');
  }
  // Local mirrors must not wait for assisted-account authentication.
  // Identity dependencies still cancel this repository on switch/logout.
  ref.keepAlive();
  return repository = TaGradingRepository(
    http,
    cacheUserId: userId,
    prepareSession: () async {
      if (!alive) throw StateError('账号已变更');
      await prepareHomeworkSession(ref, scope);
      if (!alive) throw StateError('账号已变更');
      await http.init();
      if (!alive) throw StateError('账号已变更');
    },
  );
});
