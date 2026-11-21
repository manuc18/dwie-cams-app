import 'dart:async';

import 'package:flutter/foundation.dart';

import '../notifications/ema_notification_service.dart';
import '../study/cbi_s_instrument.dart';
import '../study/lab_assessment.dart';
import '../study/pss10_instrument.dart';
import '../study/post_task_rating_instrument.dart';
import '../sensing/sensing_service.dart';
import '../storage/study_repository.dart';
import '../study/study_engine.dart';
import '../study/study_models.dart';
import '../study/study_schedule.dart';
import '../study/task_schedule.dart';
import '../study/vas_f_instrument.dart';
import '../sync/status_sync_coordinator.dart';
import '../sync/task_result_sync.dart';
import '../sync/final_archive_coordinator.dart';
import '../sync/final_archive_outbox.dart';

final class AppController extends ChangeNotifier {
  AppController({
    required StudyRepository repository,
    required SensingService sensingService,
    required TimestampProvider now,
    required IdProvider newId,
    required this.appVersion,
    EmaNotificationService? notificationService,
    this.statusSync,
    this.finalArchive,
    this.completionCheckInterval = const Duration(minutes: 1),
  }) : _repository = repository,
       _sensingService = sensingService,
       _now = now,
       _newId = newId,
       _notificationService = notificationService;

  final StudyRepository _repository;
  final SensingService _sensingService;
  final TimestampProvider _now;
  final IdProvider _newId;
  final EmaNotificationService? _notificationService;
  final String appVersion;
  final Duration completionCheckInterval;
  StatusSyncCoordinator? statusSync;
  FinalArchiveCoordinator? finalArchive;
  FinalArchiveState finalArchiveState = FinalArchiveState.notEnabled;
  Future<void>? _archiveQueue;
  SyncResult syncResult = SyncResult.notEnabled;
  Future<void>? _syncQueue;
  static const taskResultsPilot = bool.fromEnvironment(
    'DWIE_TASK_RESULTS_PILOT',
  );
  TaskResultSyncState taskResultSyncState = TaskResultSyncState.unavailable;
  Future<void>? _taskResultSync;
  bool _taskResultSyncRequested = false;
  bool _resetting = false;
  bool _shuttingDown = false;
  StreamSubscription<CollectionHealth>? _healthSubscription;
  Future<void>? _collectionStart;
  Timer? _completionTimer;
  Future<void>? _completionQueue;
  Future<void> _backgroundWork = Future<void>.value();
  Future<void>? _shutdownWork, _localResetWork;
  Future<void> _diagnosticWrites = Future<void>.value();
  final List<StudyEvent> _pendingDiagnostics = <StudyEvent>[];
  Object? _diagnosticWriteError;
  String? _lastDiagnosticKey;
  bool _resetRequested = false,
      _disposed = false,
      _collectionWasStarted = false;
  int _generation = 0, _healthRevision = 0;

  bool get _backgroundBlocked =>
      _resetting ||
      _resetRequested ||
      _shuttingDown ||
      _shutdownWork != null ||
      _disposed;

  bool isInitialized = false;
  bool isBusy = false;
  String? errorMessage;
  String? lastArchivePath;
  Enrollment? enrollment;
  StudyProtocolConfig protocol = const StudyProtocolConfig.phase1();
  StudyEngine? engine;
  bool setupComplete = false;
  bool get canCompleteSetup => PermissionKind.values.every(
    (kind) => permissions[kind] == PermissionState.allowed,
  );
  Map<PermissionKind, PermissionState> permissions =
      <PermissionKind, PermissionState>{};
  CollectionHealth collectionHealth = const CollectionHealth(
    state: CollectionHealthState.notStarted,
  );

  DateTime get today => _now().localCalendarDate;

  SourceTimestamp get currentTimestamp => _now();

  StudyPhase? get currentPhase => schedule?.phaseAt(today);

  StudySnapshot? get snapshot => engine?.snapshot;

  StudySchedule? get schedule =>
      enrollment == null ? null : StudySchedule(enrollment!, protocol);

  BatteryPlan currentBatteryPlan(EmaPeriod period) => const StudyTaskSchedule()
      .planForOrdinal(schedule!.ordinalDayAt(today), period);

  BatteryProgress currentBatteryProgress(EmaPeriod period) =>
      engine!.batteryProgress(period);

  Future<void> initialize() async {
    await initializeCore();
    await initializeBackgroundServices();
  }

  Future<void> initializeCore() async {
    if (_backgroundBlocked || isInitialized) return;
    await _repository.initialize();
    enrollment = await _repository.loadEnrollment();
    protocol =
        await _repository.loadProtocol() ?? const StudyProtocolConfig.phase1();
    if (enrollment != null &&
        protocol.schemaVersion < StudySchema.currentVersion) {
      protocol = StudyProtocolConfig(
        baselineDays: protocol.baselineDays,
        followUpDays: protocol.followUpDays,
        morningStart: protocol.morningStart,
        morningEnd: protocol.morningEnd,
        eveningStart: protocol.eveningStart,
        eveningEnd: protocol.eveningEnd,
        schemaVersion: StudySchema.currentVersion,
      );
      await _repository.saveEnrollment(enrollment!, protocol);
    }
    final existingEvents = await loadStudyEvents(_repository);
    setupComplete = existingEvents.any(
      (StudyEvent event) => event.type == EventType.setupCompleted,
    );
    if (enrollment != null) {
      await _createEngine();
    }
    _healthSubscription ??= _sensingService.health.listen(_onCollectionHealth);
    isInitialized = true;
    notifyListeners();
  }

  Future<void> initializeBackgroundServices() => _queueBackgroundWork(() async {
    _completionTimer ??= Timer.periodic(completionCheckInterval, (_) {
      unawaited(_completeStudyIfDue());
      final sync = statusSync;
      if (taskResultsPilot &&
          sync != null &&
          taskResultSyncState == TaskResultSyncState.waiting) {
        _requestTaskResultSync(sync);
      }
    });
    await _refreshPermissionsSafely();
    await retryCollection();
    if (engine?.snapshot.isComplete == true) {
      await _sensingService.stop();
      _collectionWasStarted = false;
    }
    await _synchronizeNotificationsSafely();
    await refreshStatusSync();
    unawaited(refreshFinalArchive());
  });

  Future<void> _queueBackgroundWork(Future<void> Function() action) {
    if (_backgroundBlocked) return Future<void>.value();
    final generation = _generation;
    final result = _backgroundWork.then((_) async {
      if (generation != _generation || _disposed) return;
      await action();
    });
    _backgroundWork = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<void> retryCollection() =>
      _collectionStart ??= _startCollectionSafely()
          .then((_) => refreshStatusSync())
          .whenComplete(() => _collectionStart = null);

  Future<void> _startCollectionSafely() async {
    final activeEnrollment = enrollment;
    if (_backgroundBlocked ||
        activeEnrollment == null ||
        !setupComplete ||
        !_isStudyActive()) {
      return;
    }
    final prerequisiteGuidance = _requiredSensingPrerequisiteGuidance();
    if (prerequisiteGuidance != null) {
      if (_collectionWasStarted) {
        try {
          await _sensingService.stop();
          _collectionWasStarted = false;
        } on Object {
          _setCollectionHealth(
            const CollectionHealth(
              state: CollectionHealthState.attentionNeeded,
              code: 'sensing_stop_failed',
            ),
          );
        }
      }
      _setCollectionHealth(prerequisiteGuidance);
      return;
    }
    try {
      final revision = _healthRevision;
      await _sensingService.start(activeEnrollment);
      _collectionWasStarted = true;
      // A service can report a sample or a failure before start completes.
      if (_healthRevision == revision) {
        _setCollectionHealth(
          _healthWithPermissionGuidance(
            CollectionHealth(
              state: CollectionHealthState.collecting,
              lastSampleAt: collectionHealth.lastSampleAt,
            ),
          ),
        );
      }
    } on Object {
      _setCollectionHealth(
        const CollectionHealth(
          state: CollectionHealthState.attentionNeeded,
          code: 'foreground_service_start_failed',
          message:
              'Background collection could not start. Tap Retry in Status.',
        ),
      );
    }
  }

  Future<void> enroll({
    required String participantId,
    required DateTime labDate,
    required String protocolVersion,
  }) async {
    if (!Enrollment.isValidParticipantId(participantId)) {
      throw const FormatException('Use the format DWIE-P001');
    }
    await _runBusy(() async {
      final timestamp = _now();
      enrollment = Enrollment(
        participantId: participantId,
        labDate: DateTime(labDate.year, labDate.month, labDate.day),
        protocolVersion: protocolVersion,
        deploymentId: _newId(),
        enrolledAt: timestamp.utcTimestamp,
      );
      finalArchiveState = finalArchive?.client == null
          ? FinalArchiveState.notEnabled
          : FinalArchiveState.notComplete;
      protocol = const StudyProtocolConfig.phase1();
      await _repository.saveEnrollment(enrollment!, protocol);
      await _createEngine();
      setupComplete = false;
    });
  }

  Future<void> requestPermission(PermissionKind permission) async {
    if (_backgroundBlocked) return;
    await _sensingService.request(permission);
    await refreshPermissions();
  }

  Future<void> refreshPermissions() async {
    if (_backgroundBlocked) return;
    final refreshed = await _sensingService.permissionStates();
    _updatePermissionStates(refreshed);
    await refreshStatusSync();
  }

  void _updatePermissionStates(Map<PermissionKind, PermissionState> refreshed) {
    final activeEnrollment = enrollment;
    if (activeEnrollment != null) {
      for (final entry in refreshed.entries) {
        if (permissions[entry.key] == entry.value) continue;
        _queueDiagnostic(
          StudyEvent.create(
            id: _newId(),
            enrollment: activeEnrollment,
            type: EventType.permissionChanged,
            sourceTime: _now(),
            appVersion: appVersion,
            payload: <String, Object?>{
              'permission': entry.key.name,
              'state': entry.value.name,
            },
          ),
        );
      }
    }
    permissions = refreshed;
    notifyListeners();
  }

  Future<void> _refreshPermissionsSafely() async {
    try {
      await refreshPermissions();
    } on Object {
      _updatePermissionStates(<PermissionKind, PermissionState>{
        for (final kind in PermissionKind.values)
          kind: PermissionState.unavailable,
      });
      _setCollectionHealth(
        const CollectionHealth(
          state: CollectionHealthState.attentionNeeded,
          code: 'permission_status_unavailable',
          message: 'Collection permissions could not be checked.',
        ),
      );
    }
  }

  Future<void> completeSetup() async {
    if (_backgroundBlocked) return;
    final activeEnrollment = enrollment;
    if (activeEnrollment == null || setupComplete) {
      return;
    }
    await _runBusy(() async {
      await _refreshPermissionsSafely();
      if (!canCompleteSetup) return;
      await _repository.append(
        StudyEvent.create(
          id: _newId(),
          enrollment: activeEnrollment,
          type: EventType.setupCompleted,
          sourceTime: _now(),
          appVersion: appVersion,
          payload: <String, Object?>{
            'available_permissions': permissions.entries
                .where(
                  (MapEntry<PermissionKind, PermissionState> entry) =>
                      entry.value == PermissionState.allowed,
                )
                .map(
                  (MapEntry<PermissionKind, PermissionState> entry) =>
                      entry.key.name,
                )
                .toList(growable: false),
          },
        ),
      );
      setupComplete = true;
      if (_isStudyActive()) {
        await retryCollection();
      }
      await _synchronizeNotificationsSafely();
    });
  }

  Future<void> submitEma(EmaResponse response, {String? attemptId}) async {
    final activeEngine = engine;
    if (activeEngine == null) {
      return;
    }
    await _runBusy(() async {
      await activeEngine.submitEma(response, attemptId: attemptId);
      await _synchronizeNotificationsSafely();
    });
  }

  Future<void> saveEmaDraft(
    EmaPeriod period,
    Map<String, int> scores, {
    String? attemptId,
  }) async {
    await engine?.saveQuestionnaireDraft(period, scores, attemptId: attemptId);
  }

  Map<String, int> latestEmaDraft(EmaPeriod period) =>
      engine?.latestQuestionnaireDraft(period) ?? <String, int>{};

  Future<void> saveCbiSDraft(
    Map<int, int> responses, {
    String? attemptId,
  }) async => engine?.saveCbiSDraft(responses, attemptId: attemptId);

  Map<int, int> latestCbiSDraft() => engine?.latestCbiSDraft() ?? <int, int>{};

  Future<void> submitCbiS(CbiSResponse response, {String? attemptId}) async {
    await _runBusy(
      () async => engine?.submitCbiS(response, attemptId: attemptId),
    );
  }

  Future<String> startAssessment(TaskKind kind, EmaPeriod period) async =>
      (await engine?.startTask(kind, period))!;

  Future<void> completeAssessment(
    TaskKind kind,
    EmaPeriod period, {
    required String attemptId,
    required Map<String, Object?> payload,
  }) async => _runBusy(
    () async => engine?.completeTask(
      kind,
      period,
      attemptId: attemptId,
      payload: payload,
    ),
  );

  Future<void> abortAssessment(
    TaskKind kind,
    EmaPeriod period, {
    required String attemptId,
    required String reason,
  }) async => _runBusy(
    () async =>
        engine?.abortTask(kind, period, attemptId: attemptId, reason: reason),
  );

  Future<void> startLabSession() async {
    final activeEngine = engine;
    if (activeEngine == null) {
      return;
    }
    await _runBusy(activeEngine.startLabSession);
  }

  Future<void> endLabSession() async {
    final activeEngine = engine;
    if (activeEngine == null) {
      return;
    }
    await _runBusy(activeEngine.endLabSession);
  }

  LabAssessmentState? get labAssessment => engine?.labAssessment;

  bool get canUpgradeLabProtocol => engine?.canUpgradeLabProtocol ?? false;

  String get effectiveProtocolVersion =>
      engine?.effectiveProtocolVersion ?? enrollment!.protocolVersion;

  Future<void> upgradeLabProtocol() async =>
      _runBusy(() async => engine?.upgradeLabProtocol());

  Future<void> submitLabPss10(Pss10Response response) async =>
      _runBusy(() async => engine?.submitLabPss10(response));

  Future<void> endFirstLabExperiment() async =>
      _runBusy(() async => engine?.endFirstLabExperiment());

  Future<void> submitLabPostTaskRating(PostTaskRatingResponse response) async =>
      _runBusy(() async => engine?.submitLabPostTaskRating(response));

  Future<void> submitLabVasF(VasFResponse response) async =>
      _runBusy(() async => engine?.submitLabVasF(response));

  Future<void> endLabExperiment() async =>
      _runBusy(() async => engine?.endLabExperiment());

  Future<void> saveLabQuestionnaireDraft({
    required String instrument,
    required LabAssessmentPhase phase,
    required Map<int, int> responses,
  }) async => engine?.saveLabQuestionnaireDraft(
    instrument: instrument,
    phase: phase,
    responses: responses,
  );

  Map<int, int> latestLabQuestionnaireDraft({
    required String instrument,
    required LabAssessmentPhase phase,
  }) =>
      engine?.latestLabQuestionnaireDraft(
        instrument: instrument,
        phase: phase,
      ) ??
      <int, int>{};

  Future<int> repositoryRecordCount() async {
    await _flushSensingAndDiagnostics();
    final repo = _repository;
    if (repo is StudyControlReader) {
      return (repo as StudyControlReader).eventCount();
    }
    return (await repo.snapshot()).recordCount;
  }

  Future<RepositorySnapshot> repositorySnapshot() async {
    await _flushSensingAndDiagnostics();
    return _repository.snapshot();
  }

  Future<void> _flushSensingAndDiagnostics() async {
    if (_sensingService case final SensingFlushService service) {
      await service.flush();
    }
    await _flushDiagnostics();
  }

  Future<void> _flushDiagnostics() async {
    await _diagnosticWrites;
    if (_pendingDiagnostics.isNotEmpty) {
      _diagnosticWrites = _diagnosticWrites.then(
        (_) => _writePendingDiagnostics(),
      );
      await _diagnosticWrites;
    }
    if (_diagnosticWriteError != null) {
      throw StateError('Collection diagnostics could not be saved.');
    }
  }

  Future<void> onAppResumed() => _queueBackgroundWork(_resumeBackgroundWork);

  Future<void> _resumeBackgroundWork() async {
    final activeEngine = engine;
    if (activeEngine == null) return;
    await _refreshPermissionsSafely();
    await activeEngine.recordClockContextIfChanged();
    await _completeStudyIfDue();
    if (!activeEngine.snapshot.isComplete) {
      await activeEngine.markMissedEmaWindows();
    }
    if (_isStudyActive() && setupComplete) {
      await retryCollection();
    } else if (activeEngine.snapshot.isComplete &&
        collectionHealth.state != CollectionHealthState.stopped) {
      await _sensingService.stop();
      _collectionWasStarted = false;
    }
    await _synchronizeNotificationsSafely();
    await refreshStatusSync();
    unawaited(refreshFinalArchive());
    notifyListeners();
  }

  Future<String> archiveAndReset() {
    if (_backgroundBlocked) {
      return Future<String>.error(
        StateError('Study lifecycle is already changing.'),
      );
    }
    _resetRequested = true;
    _generation += 1;
    final result = _archiveAndReset();
    _localResetWork = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<String> _archiveAndReset() async {
    try {
      return await _performArchiveAndReset();
    } finally {
      _resetRequested = false;
    }
  }

  Future<String> _performArchiveAndReset() async {
    late String archivePath;
    await _backgroundWork;
    await _collectionStart;
    await _completeStudyIfDue();
    _resetting = true;
    await _completionQueue;
    await _syncQueue;
    await _archiveQueue;
    await _taskResultSync;
    try {
      await _runBusy(() async {
        final archive = finalArchive;
        if (archive != null) {
          final state = await archive.prepareIfComplete();
          if (state != FinalArchiveState.notEnabled &&
              state != FinalArchiveState.notComplete &&
              state != FinalArchiveState.received) {
            throw const PendingFinalArchiveException();
          }
          await archive.outbox.ensureNoPending();
        }
        await statusSync?.outbox.ensureNoPendingStatus();
        await _sensingService.stop();
        _collectionWasStarted = false;
        await _flushSensingAndDiagnostics();
        archivePath = await _repository.archiveAndReset();
        _lastDiagnosticKey = null;
        permissions = <PermissionKind, PermissionState>{};
        await statusSync?.pairingStore.clear();
        syncResult = SyncResult.notPaired;
        taskResultSyncState = TaskResultSyncState.unavailable;
        lastArchivePath = archivePath;
        enrollment = null;
        finalArchiveState = finalArchive?.client == null
            ? FinalArchiveState.notEnabled
            : FinalArchiveState.notComplete;
        engine = null;
        setupComplete = false;
        collectionHealth = const CollectionHealth(
          state: CollectionHealthState.notStarted,
        );
      });
    } finally {
      _resetting = false;
    }
    return archivePath;
  }

  Future<void> _createEngine() async {
    engine = StudyEngine(
      enrollment: enrollment!,
      protocol: protocol,
      repository: _repository,
      now: _now,
      newId: _newId,
      appVersion: appVersion,
    );
    await engine!.initialize();
  }

  bool _isStudyActive() {
    final phase = schedule?.phaseAt(today);
    return phase == StudyPhase.baseline ||
        phase == StudyPhase.lab ||
        phase == StudyPhase.followUp;
  }

  Future<void> _synchronizeNotifications() async {
    final service = _notificationService;
    final activeSchedule = schedule;
    final activeEngine = engine;
    if (service == null || activeSchedule == null || activeEngine == null) {
      return;
    }
    await service.synchronize(
      schedule: activeSchedule,
      snapshot: activeEngine.snapshot,
      now: _now(),
      completedBatteryIds: activeEngine.completedBatteryIds,
    );
  }

  Future<void> _synchronizeNotificationsSafely() async {
    try {
      await _synchronizeNotifications();
    } on Object {
      errorMessage = 'Reminder scheduling needs attention.';
      notifyListeners();
    }
  }

  void _onCollectionHealth(CollectionHealth health) {
    if (_disposed) return;
    // Measurements wake this path even if a suspended runtime delayed its timer.
    unawaited(_completeStudyIfDue());
    _setCollectionHealth(
      health.state == CollectionHealthState.attentionNeeded
          ? CollectionHealth(
              state: health.state,
              lastSampleAt: health.lastSampleAt,
              code: health.code ?? 'sensing_reported_attention',
              message: 'Background collection needs attention.',
            )
          : _healthWithPermissionGuidance(health),
    );
  }

  void _setCollectionHealth(CollectionHealth health) {
    if (_disposed) return;
    final previousState = collectionHealth.state;
    collectionHealth = health;
    _healthRevision += 1;
    final activeEnrollment = enrollment;
    if (activeEnrollment != null &&
        health.state != CollectionHealthState.notStarted) {
      final rawCode = health.code;
      final code =
          rawCode != null && RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(rawCode)
          ? rawCode
          : health.state == CollectionHealthState.attentionNeeded
          ? 'sensing_reported_attention'
          : health.state.name;
      final key = '${activeEnrollment.deploymentId}:${health.state.name}:$code';
      if (_lastDiagnosticKey != key) {
        _lastDiagnosticKey = key;
        _queueDiagnostic(
          StudyEvent.create(
            id: _newId(),
            enrollment: activeEnrollment,
            type: EventType.collectionHealth,
            sourceTime: _now(),
            appVersion: appVersion,
            payload: <String, Object?>{
              'status': 'diagnostic',
              'state': health.state.name,
              'code': code,
            },
          ),
        );
      }
    }
    notifyListeners();
    if (previousState != collectionHealth.state && _completionQueue == null) {
      unawaited(refreshStatusSync());
    }
  }

  void _queueDiagnostic(StudyEvent event) {
    _pendingDiagnostics.add(event);
    _diagnosticWrites = _diagnosticWrites.then(
      (_) => _writePendingDiagnostics(),
    );
  }

  Future<void> _writePendingDiagnostics() async {
    while (_pendingDiagnostics.isNotEmpty) {
      try {
        await _repository.append(_pendingDiagnostics.first);
        _pendingDiagnostics.removeAt(0);
      } on Object catch (error) {
        _diagnosticWriteError = error;
        errorMessage = 'Collection diagnostics could not be saved.';
        return;
      }
    }
    _diagnosticWriteError = null;
    if (errorMessage == 'Collection diagnostics could not be saved.') {
      errorMessage = null;
    }
  }

  CollectionHealth _healthWithPermissionGuidance(CollectionHealth health) {
    final prerequisiteGuidance = _requiredSensingPrerequisiteGuidance();
    if (prerequisiteGuidance != null) return prerequisiteGuidance;
    if (permissions[PermissionKind.notifications] ==
        PermissionState.needsSetup) {
      return CollectionHealth(
        state: CollectionHealthState.attentionNeeded,
        lastSampleAt: health.lastSampleAt,
        code: 'notification_permission_required',
        message: 'Study reminder access needs setup.',
      );
    }
    if (permissions[PermissionKind.notifications] ==
        PermissionState.unavailable) {
      return CollectionHealth(
        state: CollectionHealthState.attentionNeeded,
        lastSampleAt: health.lastSampleAt,
        code: 'permission_status_unavailable',
        message: 'Reminder permission status could not be checked.',
      );
    }
    return health;
  }

  CollectionHealth? _requiredSensingPrerequisiteGuidance() {
    if (permissions[PermissionKind.physicalActivity] ==
            PermissionState.unavailable ||
        permissions[PermissionKind.batteryOptimization] ==
            PermissionState.unavailable) {
      return const CollectionHealth(
        state: CollectionHealthState.attentionNeeded,
        code: 'permission_status_unavailable',
        message: 'Collection permissions could not be checked.',
      );
    }
    if (permissions[PermissionKind.physicalActivity] !=
        PermissionState.allowed) {
      return CollectionHealth(
        state: CollectionHealthState.attentionNeeded,
        code: 'activity_permission_required',
        message: 'Physical activity access needs setup.',
      );
    }
    if (permissions[PermissionKind.batteryOptimization] !=
        PermissionState.allowed) {
      return CollectionHealth(
        state: CollectionHealthState.attentionNeeded,
        code: 'battery_optimization_required',
        message: 'Background activity settings need review.',
      );
    }
    return null;
  }

  Future<void> _runBusy(Future<void> Function() operation) async {
    isBusy = true;
    errorMessage = null;
    notifyListeners();
    try {
      await operation();
      await refreshStatusSync();
    } on Object catch (error) {
      errorMessage = error.toString();
      rethrow;
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }

  Future<void> shutdown() => _shutdownWork ??= _shutdown();

  Future<void> _shutdown() async {
    _generation += 1;
    await _localResetWork;
    _shuttingDown = true;
    _completionTimer?.cancel();
    await _backgroundWork;
    await _collectionStart;
    await _completionQueue;
    await _syncQueue;
    await _archiveQueue;
    await _taskResultSync;
    await statusSync?.flushPending();
    await _sensingService.dispose();
    await _healthSubscription?.cancel();
    await _flushSensingAndDiagnostics();
    await _repository.close();
  }

  /// Wait only for durable local storage; the bounded HTTP attempt runs aside
  /// from participant interactions. Serialize projections in foreground order.
  Future<void> refreshStatusSync() {
    final sync = statusSync;
    if (sync == null || _resetting || _shuttingDown) {
      return Future<void>.value();
    }
    _syncQueue = (_syncQueue ?? Future<void>.value()).then((_) async {
      try {
        await sync.refreshAndQueue();
        if (!_resetting && !_shuttingDown) {
          if (taskResultsPilot) _requestTaskResultSync(sync);
          syncResult = sync.client == null
              ? SyncResult.notEnabled
              : SyncResult.pending;
          unawaited(
            sync.flushPending().then((result) {
              if (_shuttingDown || _resetting) return;
              syncResult = result;
              notifyListeners();
            }),
          );
        }
      } on Object {
        syncResult = SyncResult.needsAttention;
      }
    });
    return _syncQueue!;
  }

  void _requestTaskResultSync(StatusSyncCoordinator sync) {
    if (sync.client == null || _backgroundBlocked) return;
    _taskResultSyncRequested = true;
    _taskResultSync ??= _drainTaskResultSync(sync).whenComplete(() {
      _taskResultSync = null;
      if (_taskResultSyncRequested && !_backgroundBlocked) {
        _requestTaskResultSync(sync);
      }
    });
  }

  Future<void> _drainTaskResultSync(StatusSyncCoordinator sync) async {
    while (_taskResultSyncRequested && !_backgroundBlocked) {
      _taskResultSyncRequested = false;
      try {
        final pairing = await sync.pairingStore.load();
        if (pairing == null ||
            pairing.endpoint != sync.client!.endpoint ||
            pairing.deploymentId != enrollment?.deploymentId ||
            _backgroundBlocked) {
          return;
        }
        taskResultSyncState = await syncTaskResults(
          repository: _repository,
          pairing: pairing,
        );
      } on Object {
        taskResultSyncState = TaskResultSyncState.waiting;
      }
      if (!_backgroundBlocked) notifyListeners();
    }
  }

  /// Coalesce foreground requests; expensive export and bounded transfer run
  /// outside task interaction while reset/shutdown await the active attempt.
  Future<void> refreshFinalArchive() {
    final archive = finalArchive;
    if (archive == null || _resetting || _shuttingDown) {
      return Future<void>.value();
    }
    return _archiveQueue ??= (() async {
      try {
        await _flushDiagnostics();
        final prepared = await archive.prepareIfComplete();
        final result = prepared == FinalArchiveState.pending
            ? await archive.uploadPending()
            : prepared;
        if (!_resetting && !_shuttingDown) {
          finalArchiveState = result;
          notifyListeners();
        }
      } on Object {
        if (!_resetting && !_shuttingDown) {
          finalArchiveState = FinalArchiveState.needsAttention;
          notifyListeners();
        }
      }
    })().whenComplete(() => _archiveQueue = null);
  }

  /// The same runtime owns both the collector and this timer while backgrounded.
  /// Close intake and drain accepted writes before taking the idle-sensing lease.
  /// Never acquire a lease by stealing it from a live owner.
  Future<void> _completeStudyIfDue() {
    if (_resetting || _shuttingDown || currentPhase != StudyPhase.complete) {
      return Future<void>.value();
    }
    return _completionQueue ??= (() async {
      try {
        if (engine?.snapshot.isComplete == true &&
            collectionHealth.state == CollectionHealthState.stopped) {
          await refreshFinalArchive();
          return;
        }
        await _collectionStart;
        await _sensingService.stop();
        _collectionWasStarted = false;
        await _flushSensingAndDiagnostics();
        final outbox = finalArchive?.outbox;
        final resetLease = outbox?.acquire();
        try {
          final sensingLease = outbox?.acquireIdleSensing();
          try {
            // Reload events: a headless worker may already have completed it.
            await engine?.initializeForFinalArchive();
          } finally {
            sensingLease?.close();
          }
        } finally {
          resetLease?.close();
        }
        _setCollectionHealth(
          const CollectionHealth(state: CollectionHealthState.stopped),
        );
        await _flushDiagnostics();
        await refreshStatusSync();
        await refreshFinalArchive();
        await _synchronizeNotificationsSafely();
      } on Object {
        // Contention/storage failures retain ownership safety; timer/worker retry.
        if (!_shuttingDown) {
          errorMessage = 'Study completion needs another attempt.';
        }
      }
    })().whenComplete(() => _completionQueue = null);
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation += 1;
    _shuttingDown = true;
    _completionTimer?.cancel();
    unawaited(_healthSubscription?.cancel());
    super.dispose();
  }
}
