/// Only the values required by native integrations cross this boundary.
typedef PlatformAppIdentity = ({String appName, String appId});

typedef PlatformRollcallAlert = ({
  int rollcallId,
  String courseTitle,
  String? typeLabel,
});

typedef PlatformTrayStatus = ({
  bool running,
  bool starting,
  bool courseWatch,
  bool waitingForWindow,
  bool discovering,
  bool retrying,
});

typedef CloseChoice = ({bool toTray, bool remember});

typedef DesktopShellCallbacks = ({
  void Function() openRollcall,
  bool Function(String body) showInApp,
  Future<CloseChoice?> Function(bool busy, bool courseWatch, bool remember)
  askClose,
  Future<void> Function({required bool toTray, required bool remember})
  applyAskChoice,
  void Function() stopMonitor,
});

typedef MonitorShellDelegate = ({
  void Function() stopMonitor,
  void Function() openRollcall,
  void Function(String message) onUserMessage,
  void Function(Map<String, dynamic> event) onForegroundNotice,
});
