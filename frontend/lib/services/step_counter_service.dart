import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_client.dart';

enum StepPermissionState {
  unknown,
  granted,
  denied,
  permanentlyDenied,
  unsupported,
}

class StepSensorStatus {
  final bool supported;
  final bool hasPermission;
  final int? sdkInt;

  const StepSensorStatus({
    required this.supported,
    required this.hasPermission,
    this.sdkInt,
  });
}

abstract class StepCounterBridge {
  Future<StepSensorStatus> getStatus();
  Future<StepPermissionState> requestPermission();
  Future<bool> openAppSettings();
  Future<int?> getCurrentSteps();
  Stream<int> get stepStream;
}

class MethodChannelStepCounterBridge implements StepCounterBridge {
  static const MethodChannel _method = MethodChannel(
    'com.healthifycore.healthify_calorie_app/step_counter',
  );
  static const EventChannel _events = EventChannel(
    'com.healthifycore.healthify_calorie_app/step_counter_stream',
  );

  bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<StepSensorStatus> getStatus() async {
    if (!_isAndroid) {
      return const StepSensorStatus(supported: false, hasPermission: false);
    }
    try {
      final res = await _method.invokeMapMethod<String, dynamic>('getStatus');
      return StepSensorStatus(
        supported: res?['supported'] == true,
        hasPermission: res?['hasPermission'] == true,
        sdkInt: (res?['sdkInt'] as num?)?.toInt(),
      );
    } on MissingPluginException {
      return const StepSensorStatus(supported: false, hasPermission: false);
    } on PlatformException {
      return const StepSensorStatus(supported: false, hasPermission: false);
    }
  }

  @override
  Future<StepPermissionState> requestPermission() async {
    if (!_isAndroid) return StepPermissionState.unsupported;
    try {
      final state = await _method.invokeMethod<String>('requestPermission');
      switch (state) {
        case 'granted':
          return StepPermissionState.granted;
        case 'permanentlyDenied':
          return StepPermissionState.permanentlyDenied;
        case 'denied':
          return StepPermissionState.denied;
        default:
          return StepPermissionState.unknown;
      }
    } on MissingPluginException {
      return StepPermissionState.unsupported;
    } on PlatformException {
      return StepPermissionState.denied;
    }
  }

  @override
  Future<bool> openAppSettings() async {
    if (!_isAndroid) return false;
    try {
      final ok = await _method.invokeMethod<bool>('openAppSettings');
      return ok == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<int?> getCurrentSteps() async {
    if (!_isAndroid) return null;
    try {
      final val = await _method.invokeMethod<dynamic>('getCurrentSteps');
      if (val is num) return math.max(0, val.toInt());
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Stream<int> get stepStream {
    if (!_isAndroid) return const Stream<int>.empty();
    return _events
        .receiveBroadcastStream()
        .where((event) => event is num)
        .map((event) => math.max(0, (event as num).toInt()));
  }
}

/// Converts Android's cumulative since-boot step sensor into daily step totals,
/// safely surviving app restarts, midnight rollovers, reboots, and manual edits.
class StepSyncTracker {
  static String _kDate(int userId) => 'step_sync_date_v1_$userId';
  static String _kBaseline(int userId) => 'step_sync_baseline_v1_$userId';
  static String _kAccumulated(int userId) => 'step_sync_accumulated_v1_$userId';
  static String _kLastSensor(int userId) => 'step_sync_last_sensor_v1_$userId';
  static String _kPaused(int userId) => 'step_sync_paused_v1_$userId';
  static String _kPrompted(int userId) => 'step_sync_prompted_v1_$userId';

  Future<bool> isPaused(int userId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kPaused(userId)) ?? false;
  }

  Future<void> setPaused(int userId, bool paused) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kPaused(userId), paused);
  }

  Future<bool> wasPermissionPrompted(int userId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kPrompted(userId)) ?? false;
  }

  Future<void> markPermissionPrompted(int userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kPrompted(userId), true);
  }

  Future<int> applySensorReading({
    required int userId,
    required String todayDate,
    required int sensorSteps,
    required int existingTodaySteps,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final safeSensor = math.max(0, sensorSteps);
    final storedDate = prefs.getString(_kDate(userId));
    final baseline = prefs.getInt(_kBaseline(userId));
    final accumulated = prefs.getInt(_kAccumulated(userId)) ?? 0;
    final lastSensor = prefs.getInt(_kLastSensor(userId));

    if (storedDate != todayDate || baseline == null || lastSensor == null) {
      final initAccumulated = math.max(0, existingTodaySteps);
      await prefs.setString(_kDate(userId), todayDate);
      await prefs.setInt(_kBaseline(userId), safeSensor);
      await prefs.setInt(_kAccumulated(userId), initAccumulated);
      await prefs.setInt(_kLastSensor(userId), safeSensor);
      return initAccumulated;
    }

    if (safeSensor < lastSensor) {
      // Device rebooted since last reading today: lock in pre-reboot steps, then count from 0.
      final preRebootTotal = math.max(0, accumulated + (lastSensor - baseline));
      await prefs.setInt(_kAccumulated(userId), preRebootTotal);
      await prefs.setInt(_kBaseline(userId), 0);
      await prefs.setInt(_kLastSensor(userId), safeSensor);
      return math.max(0, preRebootTotal + safeSensor);
    }

    await prefs.setInt(_kLastSensor(userId), safeSensor);
    return math.max(0, accumulated + (safeSensor - baseline));
  }

  Future<void> rebaseToManualSteps({
    required int userId,
    required String todayDate,
    required int manualSteps,
    int? currentSensorSteps,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final safeManual = math.max(0, manualSteps);
    final anchor = currentSensorSteps != null
        ? math.max(0, currentSensorSteps)
        : prefs.getInt(_kLastSensor(userId));
    await prefs.setString(_kDate(userId), todayDate);
    await prefs.setInt(_kAccumulated(userId), safeManual);
    if (anchor != null) {
      await prefs.setInt(_kBaseline(userId), anchor);
      await prefs.setInt(_kLastSensor(userId), anchor);
    } else {
      await prefs.remove(_kBaseline(userId));
      await prefs.remove(_kLastSensor(userId));
    }
  }
}

class StepCounterController extends ChangeNotifier {
  final ApiClient api;
  final StepCounterBridge bridge;
  final StepSyncTracker tracker;
  final Future<void> Function()? onStepsSynced;
  final String Function() todayProvider;

  StepCounterController({
    required this.api,
    StepCounterBridge? bridge,
    StepSyncTracker? tracker,
    this.onStepsSynced,
    String Function()? todayProvider,
  })  : bridge = bridge ?? MethodChannelStepCounterBridge(),
        tracker = tracker ?? StepSyncTracker(),
        todayProvider = todayProvider ?? _defaultTodayIso;

  static String _defaultTodayIso() => DateTime.now().toIso8601String().substring(0, 10);

  int? _userId;
  bool _supported = false;
  bool _hasPermission = false;
  bool _permanentlyDenied = false;
  bool _paused = false;
  bool _syncing = false;
  bool _disposed = false;
  DateTime? _lastSyncedAt;
  int? _lastSensorSteps;
  int? _lastUploadedSteps;
  DateTime? _lastUploadTime;
  String? _statusMessage;

  StreamSubscription<int>? _streamSub;
  Timer? _debounceTimer;
  int? _pendingStreamSteps;

  bool get supported => _supported;
  bool get hasPermission => _hasPermission;
  bool get permanentlyDenied => _permanentlyDenied;
  bool get paused => _paused;
  bool get syncing => _syncing;
  bool get isActive => _supported && _hasPermission && !_paused;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  int? get lastSensorSteps => _lastSensorSteps;
  int? get lastComputedSteps => _lastUploadedSteps;
  String? get statusMessage => _statusMessage;

  Future<void> initialize({
    required int userId,
    int existingTodaySteps = 0,
    bool promptIfNeeded = true,
  }) async {
    _userId = userId;
    _paused = await tracker.isPaused(userId);
    final status = await bridge.getStatus();
    _supported = status.supported;
    _hasPermission = status.hasPermission;
    _notify();

    if (!_supported) return;

    if (!_hasPermission && !_paused && promptIfNeeded) {
      final prompted = await tracker.wasPermissionPrompted(userId);
      if (!prompted) {
        await tracker.markPermissionPrompted(userId);
        await requestPermissionAndStart(existingTodaySteps: existingTodaySteps);
        return;
      }
    }

    if (_hasPermission && !_paused) {
      _startStream();
      await syncNow(existingTodaySteps: existingTodaySteps);
    }
  }

  Future<bool> requestPermissionAndStart({int existingTodaySteps = 0}) async {
    final userId = _userId;
    if (userId != null) {
      await tracker.setPaused(userId, false);
    }
    _paused = false;

    final status = await bridge.getStatus();
    _supported = status.supported;
    if (!_supported) {
      _notify();
      return false;
    }

    if (status.hasPermission) {
      _hasPermission = true;
      _permanentlyDenied = false;
      _statusMessage = null;
      _startStream();
      await syncNow(existingTodaySteps: existingTodaySteps);
      return true;
    }

    final perm = await bridge.requestPermission();
    _hasPermission = perm == StepPermissionState.granted;
    _permanentlyDenied = perm == StepPermissionState.permanentlyDenied;
    _statusMessage = _hasPermission
        ? null
        : (_permanentlyDenied
            ? 'Activity permission denied permanently. Enable Physical Activity in Settings.'
            : 'Physical Activity permission is needed to read phone steps.');
    _notify();

    if (_hasPermission) {
      _startStream();
      await syncNow(existingTodaySteps: existingTodaySteps);
    }
    return _hasPermission;
  }

  Future<void> setPaused(bool paused, {int existingTodaySteps = 0}) async {
    final userId = _userId;
    _paused = paused;
    if (userId != null) {
      await tracker.setPaused(userId, paused);
    }
    if (paused) {
      _debounceTimer?.cancel();
      await _streamSub?.cancel();
      _streamSub = null;
      _notify();
    } else {
      await requestPermissionAndStart(existingTodaySteps: existingTodaySteps);
    }
  }

  Future<void> openSettings() async {
    await bridge.openAppSettings();
  }

  Future<void> onAppResumed({int existingTodaySteps = 0}) async {
    final status = await bridge.getStatus();
    _supported = status.supported;
    _hasPermission = status.hasPermission;
    if (_hasPermission) {
      _permanentlyDenied = false;
      _statusMessage = null;
    }
    _notify();

    if (isActive) {
      if (_streamSub == null) _startStream();
      await syncNow(existingTodaySteps: existingTodaySteps);
    }
  }

  void _startStream() {
    if (_disposed || !isActive) return;
    if (_streamSub != null) return;
    _streamSub = bridge.stepStream.listen(
      (sensorSteps) {
        _handleSensorEvent(sensorSteps);
      },
      onError: (_) {
        // Keep last valid state; manual sync or resume will retry.
      },
    );
  }

  Future<void> _handleSensorEvent(int sensorSteps) async {
    final userId = _userId;
    if (_disposed || userId == null || !isActive) return;
    _lastSensorSteps = sensorSteps;
    final today = todayProvider();
    final computed = await tracker.applySensorReading(
      userId: userId,
      todayDate: today,
      sensorSteps: sensorSteps,
      existingTodaySteps: _lastUploadedSteps ?? 0,
    );

    final prev = _lastUploadedSteps;
    final now = DateTime.now();
    final enoughDelta = prev == null || (computed - prev).abs() >= 10;
    final enoughTime =
        _lastUploadTime == null || now.difference(_lastUploadTime!).inSeconds >= 5;

    if (computed != prev && (enoughDelta || enoughTime)) {
      _debounceTimer?.cancel();
      _pendingStreamSteps = null;
      await _uploadSteps(today, computed);
    } else if (computed != prev) {
      _pendingStreamSteps = computed;
      _debounceTimer?.cancel();
      _debounceTimer = Timer(const Duration(seconds: 2), () async {
        final pending = _pendingStreamSteps;
        _pendingStreamSteps = null;
        if (!_disposed && pending != null && pending != _lastUploadedSteps) {
          await _uploadSteps(todayProvider(), pending);
        }
      });
    }
  }

  Future<void> syncNow({int? existingTodaySteps}) async {
    final userId = _userId;
    if (_disposed || userId == null || !isActive) return;

    _syncing = true;
    _statusMessage = null;
    _notify();

    try {
      final sensorSteps = await bridge.getCurrentSteps();
      if (sensorSteps == null) {
        _syncing = false;
        _notify();
        return;
      }
      _lastSensorSteps = sensorSteps;
      final today = todayProvider();
      final computed = await tracker.applySensorReading(
        userId: userId,
        todayDate: today,
        sensorSteps: sensorSteps,
        existingTodaySteps: existingTodaySteps ?? _lastUploadedSteps ?? 0,
      );
      if (computed != existingTodaySteps || _lastUploadedSteps != computed) {
        await _uploadSteps(today, computed);
      } else {
        _lastUploadedSteps = computed;
        _lastSyncedAt = DateTime.now();
      }
    } catch (e) {
      _statusMessage = 'Could not sync phone steps: $e';
    } finally {
      _syncing = false;
      _notify();
    }
  }

  Future<void> _uploadSteps(String today, int steps) async {
    try {
      await api.updateSteps(date: today, steps: steps);
      _lastUploadedSteps = steps;
      _lastUploadTime = DateTime.now();
      _lastSyncedAt = _lastUploadTime;
      _statusMessage = null;
      _notify();
      if (onStepsSynced != null) {
        await onStepsSynced!();
      }
    } catch (e) {
      _statusMessage = 'Step sync failed: $e';
      _notify();
    }
  }

  Future<void> onManualStepsUpdated({required int newTodaySteps}) async {
    final userId = _userId;
    if (userId == null) return;
    int? sensor = _lastSensorSteps;
    if (sensor == null && isActive) {
      sensor = await bridge.getCurrentSteps();
      _lastSensorSteps = sensor;
    }
    await tracker.rebaseToManualSteps(
      userId: userId,
      todayDate: todayProvider(),
      manualSteps: newTodaySteps,
      currentSensorSteps: sensor,
    );
    _lastUploadedSteps = newTodaySteps;
    _lastSyncedAt = DateTime.now();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    _streamSub?.cancel();
    super.dispose();
  }
}
