enum UpdateTarget { android, windows }

class UpdateException implements Exception {
  const UpdateException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

typedef PlatformUpdatePackage = ({String path, UpdateTarget target});

enum InstallLaunch { launched, permissionRequired }

abstract interface class UpdateInstaller {
  Future<InstallLaunch> install(PlatformUpdatePackage package);
}
