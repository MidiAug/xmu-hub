import 'package:xmu_hub/core/cache/feature_session_cache.dart';
import 'package:xmu_hub/core/cache/scoped_swr_notifier.dart' as core;
import 'package:xmu_hub/features/assist/identity_selection.dart' as selection;

export 'package:xmu_hub/core/cache/scoped_swr_notifier.dart'
    show ScopedCacheHit;

/// Bind both cache engines to the same provider used by browser sessions.
final featureSessionCacheProvider = createFeatureSessionCacheProvider(
  selection.identityScopeProvider,
);

abstract class ScopedSwrNotifier<T> extends core.ScopedSwrNotifier<T> {
  ScopedSwrNotifier() : super(selection.identityScopeProvider);
}
