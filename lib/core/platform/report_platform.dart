/// The Android side of the daily report that never opens anything on screen:
/// writing to the chosen folder (Storage Access Framework) or to
/// Downloads/Souqi/Reports (MediaStore), WorkManager scheduling, the
/// notification, and the job's status.
///
/// It is usable from the BACKGROUND engine that WorkManager starts — no
/// activity, no Riverpod. What does open something (the folder picker, the
/// share sheet, a file manager, the battery settings) is on `NativeBridge`,
/// where the PIN locks are told about it first.
///
/// The Android half: android/app/src/main/kotlin/com/souqi/souqi/
/// ReportChannel.kt and its neighbours.
library;

import 'dart:convert';

import 'package:flutter/services.dart';

/// Where report files go. [treeUri] null = Download/Souqi/Reports.
class ReportDestination {
  const ReportDestination.folder(String this.treeUri);

  const ReportDestination.downloads() : treeUri = null;

  final String? treeUri;

  bool get isDownloads => treeUri == null;

  Map<String, Object?> toArgs() => {'uri': treeUri};

  @override
  bool operator ==(Object other) =>
      other is ReportDestination && other.treeUri == treeUri;

  @override
  int get hashCode => treeUri.hashCode;
}

/// The folder is gone: its permission was revoked, the SD card or USB drive
/// is out, the cloud app was removed.
class ReportDestinationUnavailable implements Exception {
  const ReportDestinationUnavailable([this.detail]);

  final String? detail;

  @override
  String toString() => 'ReportDestinationUnavailable($detail)';
}

/// The folder is there but a file could not be written (full, read-only…).
class ReportWriteFailed implements Exception {
  const ReportWriteFailed([this.detail]);

  final String? detail;

  @override
  String toString() => 'ReportWriteFailed($detail)';
}

/// WHICH of the job's notifications a [ReportNotice] is. Each has its own
/// place in the notification shade — a new one replaces the last of ITS
/// kind only — and its own tap.
enum ReportNoticeSlot {
  /// The daily debt report / the daily backup: tap → the debtors list.
  report(4810, 'debt_reports', ReportLaunchAction.openDebtors),

  /// The daily summary (app 1.2.0): tap → the summary screen.
  summary(4811, 'daily_summary', ReportLaunchAction.openSummary),

  /// The alerts of the activity log (app 2.0.5), several side by side
  /// ([ReportNotice.tag]): tap → the lines it is about.
  alert(4812, 'activity_alerts', ReportLaunchAction.openAlert);

  const ReportNoticeSlot(this.notificationId, this.channelId, this.tap);

  /// Android's notification id.
  final int notificationId;

  /// Android's notification channel: the phone's settings can silence the
  /// summary without silencing the reports, and the other way round.
  final String channelId;

  /// What tapping the notification itself asks the app to do.
  final ReportLaunchAction tap;
}

/// A notification the job posts (a new one replaces the last of its
/// [slot]).
class ReportNotice {
  const ReportNotice({
    required this.channelName,
    required this.title,
    required this.text,
    required this.publicTitle,
    this.shareLabel,
    this.openFolderLabel,
    this.slot = ReportNoticeSlot.report,
    this.tag,
    this.entry,
  });

  final ReportNoticeSlot slot;

  /// The name of the notification channel in the phone's settings.
  final String channelName;
  final String title;
  final String text;

  /// What the LOCK SCREEN shows instead: the text names customers' debts.
  final String publicTitle;

  /// The two actions; null leaves an action out.
  final String? shareLabel;
  final String? openFolderLabel;

  /// Notifications of one slot with different tags stand side by side; the
  /// same tag replaces.
  final String? tag;

  /// What a tap is about ([ReportPlatform.takeLaunchEntry]).
  final int? entry;

  Map<String, Object?> toArgs() => {
        'channelName': channelName,
        'title': title,
        'text': text,
        'publicTitle': publicTitle,
        'shareLabel': shareLabel,
        'openFolderLabel': openFolderLabel,
        'notificationId': slot.notificationId,
        'channelId': slot.channelId,
        'tapAction': slot.tap.wire,
        if (tag != null) 'tag': tag,
        if (entry != null) 'entry': entry,
      };
}

/// What tapping the notification (or one of its actions) asks the app to do.
enum ReportLaunchAction {
  /// The notification itself: the debtors list.
  openDebtors('debtors'),
  share('share'),
  openFolder('folder'),

  /// The daily summary's notification: the summary screen.
  openSummary('summary'),

  /// An alert of the activity log.
  openAlert('alert');

  const ReportLaunchAction(this.wire);

  final String wire;

  static ReportLaunchAction? fromWire(Object? value) {
    for (final action in values) {
      if (action.wire == value) return action;
    }
    return null;
  }
}

abstract class ReportPlatform {
  /// One run at a time across BOTH engines (the app's and WorkManager's):
  /// false while another run holds the lock.
  Future<bool> tryBeginRun();

  Future<void> endRun();

  /// The chosen folder can still be written to: its permission is held and
  /// the storage behind it answers.
  Future<bool> folderAvailable(String treeUri);

  /// Copies the file at [sourcePath] into [destination] as [name],
  /// OVERWRITING a file of that name. Returns where it went, to show.
  /// Throws [ReportDestinationUnavailable] or [ReportWriteFailed].
  Future<String> writeFile(
    ReportDestination destination, {
    required String name,
    required String sourcePath,
    required String mimeType,
  });

  /// The names of the files in [destination] (for the keep-N rule).
  Future<List<String>> listFiles(ReportDestination destination);

  Future<void> deleteFile(ReportDestination destination, String name);

  /// Gives up the persisted permission of a folder no longer used.
  Future<void> releaseFolder(String treeUri);

  /// Daily at [minuteOfDay] (WorkManager). [replace] re-plans even when a
  /// run is already planned for that time.
  Future<void> schedule(int minuteOfDay, {bool replace = false});

  Future<void> cancelSchedule();

  Future<void> showNotice(ReportNotice notice);

  Future<bool> notificationsAllowed();

  Future<bool> batteryOptimizationIgnored();

  /// The job's status, kept by Android (SharedPreferences) — not in the
  /// database, which the background engine only reads.
  Future<Map<String, Object?>?> loadStatus();

  Future<void> saveStatus(Map<String, Object?> status);

  /// The notification action the app was opened with, once.
  Future<ReportLaunchAction?> takeLaunchAction();

  /// The [ReportNotice.entry] of the notification last taken; null = it had
  /// none.
  Future<int?> takeLaunchEntry();

  /// Called when the app is opened from the notification while it is
  /// already running, and when the background job has finished.
  void setListener({
    void Function()? onLaunchAction,
    void Function()? onJobFinished,
  });

  /// Background engine only: tells WorkManager's worker it may end.
  Future<void> workerFinished();
}

class MethodChannelReportPlatform implements ReportPlatform {
  const MethodChannelReportPlatform();

  static const _channel = MethodChannel('souqi/report');

  static Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      switch (e.code) {
        case 'UNAVAILABLE':
          throw ReportDestinationUnavailable(e.message);
        case 'WRITE_FAILED':
          throw ReportWriteFailed(e.message);
      }
      rethrow;
    }
  }

  /// The lines `PRAGMA quick_check` answers for the database file at
  /// [path] — a COPY nobody else has open — read by the phone's own SQLite
  /// on a thread of its own (app 1.4.6; `DatabaseHealth.safeForBackground`).
  Future<List<String>> quickCheck(String path) async =>
      (await _call<List<Object?>>('quickCheck', {'path': path}) ?? const [])
          .whereType<String>()
          .toList();

  /// Runs [steps] on the database FILE at [path] — one nobody else has
  /// open — with the phone's own SQLite on a thread of its own, and answers
  /// the rows of the steps that read (`snapshotStillCopy`). sqflite has one
  /// thread for the whole app; nothing long may run on it while the shop
  /// sells.
  Future<List<List<Map<String, Object?>>>> runSql(
    String path,
    List<({String sql, List<Object?> args, bool read})> steps,
  ) async {
    final answers = await _call<List<Object?>>('runSql', {
      'path': path,
      'steps': [
        for (final step in steps)
          {'sql': step.sql, 'args': step.args, 'read': step.read},
      ],
    });
    return [
      for (final rows in answers ?? const [])
        [
          for (final row in rows! as List<Object?>)
            (row! as Map<Object?, Object?>).cast<String, Object?>(),
        ],
    ];
  }

  @override
  Future<bool> tryBeginRun() async => await _call<bool>('tryBeginRun') ?? false;

  @override
  Future<void> endRun() => _call<void>('endRun');

  @override
  Future<bool> folderAvailable(String treeUri) async =>
      await _call<bool>('folderAvailable', {'uri': treeUri}) ?? false;

  @override
  Future<String> writeFile(
    ReportDestination destination, {
    required String name,
    required String sourcePath,
    required String mimeType,
  }) async =>
      await _call<String>('writeFile', {
        ...destination.toArgs(),
        'name': name,
        'path': sourcePath,
        'mimeType': mimeType,
      }) ??
      name;

  @override
  Future<List<String>> listFiles(ReportDestination destination) async {
    final list =
        await _call<List<Object?>>('listFiles', destination.toArgs()) ?? [];
    return list.whereType<String>().toList();
  }

  @override
  Future<void> deleteFile(ReportDestination destination, String name) =>
      _call<void>('deleteFile', {...destination.toArgs(), 'name': name});

  @override
  Future<void> releaseFolder(String treeUri) =>
      _call<void>('releaseFolder', {'uri': treeUri});

  @override
  Future<void> schedule(int minuteOfDay, {bool replace = false}) =>
      _call<void>('schedule', {'minute': minuteOfDay, 'replace': replace});

  @override
  Future<void> cancelSchedule() => _call<void>('cancelSchedule');

  @override
  Future<void> showNotice(ReportNotice notice) =>
      _call<void>('notify', notice.toArgs());

  @override
  Future<bool> notificationsAllowed() async =>
      await _call<bool>('notificationsAllowed') ?? false;

  @override
  Future<bool> batteryOptimizationIgnored() async =>
      await _call<bool>('batteryOptimizationIgnored') ?? false;

  @override
  Future<Map<String, Object?>?> loadStatus() async {
    final raw = await _call<String>('loadStatus');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? decoded.cast<String, Object?>() : null;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> saveStatus(Map<String, Object?> status) =>
      _call<void>('saveStatus', {'json': jsonEncode(status)});

  @override
  Future<ReportLaunchAction?> takeLaunchAction() async =>
      ReportLaunchAction.fromWire(await _call<String>('takeLaunchAction'));

  @override
  Future<int?> takeLaunchEntry() => _call<int>('takeLaunchEntry');

  @override
  void setListener({
    void Function()? onLaunchAction,
    void Function()? onJobFinished,
  }) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'launchAction':
          onLaunchAction?.call();
        case 'jobFinished':
          onJobFinished?.call();
      }
      return null;
    });
  }

  @override
  Future<void> workerFinished() => _call<void>('workerFinished');
}
