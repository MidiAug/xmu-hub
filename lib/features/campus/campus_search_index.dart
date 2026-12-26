import 'package:xmu_hub/core/text/campus_search_match.dart';

import 'campus_service_registry.dart';

export 'package:xmu_hub/core/text/campus_search_match.dart';
export 'campus_service_registry.dart';

extension CampusSearchIndex on List<ServiceDescriptor> {
  List<ServiceDescriptor> matching(
    String query, {
    bool includeDescription = true,
  }) => where(
    (e) => campusSearchMatches(
      query,
      includeDescription
          ? '${e.title} ${e.description} ${e.keywords}'
          : '${e.title} ${e.keywords}',
    ),
  ).toList();
}
