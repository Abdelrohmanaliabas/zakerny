import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';

import '../../recitations/data/recitation_service.dart';
import '../domain/lecture_models.dart';

class LectureService {
  LectureService({Dio? dio, AudioPlayer? player})
      : _dio = dio ?? Dio(),
        _player = player ?? RecitationService.sharedPlayer {
    _initListener();
  }

  final Dio _dio;
  final AudioPlayer _player;
  static AudioPlayer? _listenedPlayer;
  static StreamSubscription<PlayerState>? _playerSubscription;
  static bool _recitationBridgeInitialized = false;

  static final ValueNotifier<ActiveLecture?> _activeLectureNotifier =
      ValueNotifier<ActiveLecture?>(null);
  static final ValueNotifier<bool> _autoPlayNextNotifier =
      ValueNotifier<bool>(true);
  static final ValueNotifier<bool> _hasNextNotifier =
      ValueNotifier<bool>(false);
  static final ValueNotifier<bool> _hasPreviousNotifier =
      ValueNotifier<bool>(false);

  static Future<void> Function()? _onNextLecture;
  static Future<void> Function()? _onPreviousLecture;
  static ProcessingState? _lastProcessingState;
  static bool _isAdvancingQueue = false;
  static int _playbackGeneration = 0;

  static void _clearQueueNavigation() {
    _onNextLecture = null;
    _onPreviousLecture = null;
    _hasNextNotifier.value = false;
    _hasPreviousNotifier.value = false;
  }

  static void _setQueueNavigation({
    Future<void> Function()? onNext,
    Future<void> Function()? onPrevious,
  }) {
    _onNextLecture = onNext;
    _onPreviousLecture = onPrevious;
    _hasNextNotifier.value = onNext != null;
    _hasPreviousNotifier.value = onPrevious != null;
  }

  ValueListenable<ActiveLecture?> get activeLectureNotifier =>
      _activeLectureNotifier;
  ValueListenable<bool> get autoPlayNextNotifier => _autoPlayNextNotifier;
  ValueListenable<bool> get hasNextNotifier => _hasNextNotifier;
  ValueListenable<bool> get hasPreviousNotifier => _hasPreviousNotifier;
  bool get autoPlayNext => _autoPlayNextNotifier.value;
  bool get hasNext => _hasNextNotifier.value;
  bool get hasPrevious => _hasPreviousNotifier.value;
  void setAutoPlayNext(bool enabled) => _autoPlayNextNotifier.value = enabled;
  void toggleAutoPlayNext() =>
      _autoPlayNextNotifier.value = !_autoPlayNextNotifier.value;
  ActiveLecture? get activeLecture => _activeLectureNotifier.value;

  // Track live download progress: lectureId -> 0.0 .. 1.0
  final ValueNotifier<Map<String, double>> downloadProgressNotifier =
      ValueNotifier<Map<String, double>>({});

  final ValueNotifier<double> speedNotifier = ValueNotifier<double>(1.0);
  Timer? _sleepTimer;
  final ValueNotifier<Duration?> sleepTimerRemainingNotifier =
      ValueNotifier<Duration?>(null);

  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  PlayerState get playerState => _player.playerState;
  bool get isPlaying => _player.playing;

  Stream<Duration> get positionStream => _player.positionStream;
  Duration get position => _player.position;

  Stream<Duration?> get durationStream => _player.durationStream;
  Duration? get duration => _player.duration;

  Stream<Duration> get bufferedPositionStream => _player.bufferedPositionStream;

  void _initListener() {
    if (!_recitationBridgeInitialized) {
      _recitationBridgeInitialized = true;
      RecitationService().activeRecitationNotifier.addListener(() {
        if (RecitationService().activeRecitation != null &&
            _activeLectureNotifier.value != null) {
          _playbackGeneration++;
          _activeLectureNotifier.value = null;
          _clearQueueNavigation();
        }
      });
    }
    if (identical(_listenedPlayer, _player)) return;
    _listenedPlayer = _player;
    _playerSubscription?.cancel();
    _playerSubscription = _player.playerStateStream.listen((state) async {
      final prevState = _lastProcessingState;
      _lastProcessingState = state.processingState;

      if (state.processingState == ProcessingState.completed &&
          prevState != ProcessingState.completed) {
        if (_activeLectureNotifier.value == null || _isAdvancingQueue) {
          return;
        }
        await _handleLectureCompleted();
      }
    });
  }

  Future<void> _handleLectureCompleted() async {
    final nextCallback = _autoPlayNextNotifier.value ? _onNextLecture : null;
    if (nextCallback == null) {
      await stop();
      return;
    }

    _isAdvancingQueue = true;
    final genAtCompletion = _playbackGeneration;
    try {
      await _player.stop();
      if (_playbackGeneration != genAtCompletion ||
          _activeLectureNotifier.value == null) {
        return;
      }
      await nextCallback();
    } catch (_) {
      if (_playbackGeneration == genAtCompletion) {
        _activeLectureNotifier.value = null;
        _clearQueueNavigation();
        try {
          await _player.stop();
        } catch (_) {}
      }
    } finally {
      _isAdvancingQueue = false;
    }
  }

  Future<void> playNext() async {
    final cb = _onNextLecture;
    if (cb == null || _isAdvancingQueue) return;
    _isAdvancingQueue = true;
    try {
      await _player.stop();
      await cb();
    } finally {
      _isAdvancingQueue = false;
    }
  }

  Future<void> playPrevious() async {
    final cb = _onPreviousLecture;
    if (cb == null || _isAdvancingQueue) return;
    _isAdvancingQueue = true;
    try {
      await _player.stop();
      await cb();
    } finally {
      _isAdvancingQueue = false;
    }
  }

  Future<void> playLecture(
    LectureItem lecture, {
    bool isDownloaded = false,
    String? localPath,
    Duration? initialPosition,
    Future<void> Function()? onNext,
    Future<void> Function()? onPrevious,
  }) async {
    final generation = ++_playbackGeneration;
    _setQueueNavigation(onNext: onNext, onPrevious: onPrevious);

    // 1. Reset any active Quran recitation to avoid conflicts
    RecitationService.resetActive();

    final mediaItem = MediaItem(
      id: 'lecture_${lecture.id}',
      album: lecture.seriesTitle ?? 'الخطب والدروس الإسلامية',
      title: lecture.title,
      artist: lecture.sheikhName,
      artUri: Uri.parse('asset:///assets/branding/app_icon.png'),
      duration: lecture.durationSeconds != null
          ? Duration(seconds: lecture.durationSeconds!)
          : null,
      playable: true,
    );

    _activeLectureNotifier.value = ActiveLecture(
      lecture: lecture,
      isDownloaded: isDownloaded,
      localPath: localPath,
    );

    if (isDownloaded && localPath != null && await File(localPath).exists()) {
      final source = AudioSource.file(localPath, tag: mediaItem);
      await _player.setAudioSource(source);
      if (generation != _playbackGeneration) return;
      if (initialPosition != null && initialPosition > Duration.zero) {
        await _player.seek(initialPosition);
      }
      await _player.setSpeed(speedNotifier.value);
      unawaited(_player.play().catchError((Object _) {}));
      return;
    }

    Object? lastError;
    final urls = lecture.allUrls;
    for (final url in urls) {
      if (generation != _playbackGeneration) return;
      try {
        final source = AudioSource.uri(
          Uri.parse(url),
          headers: (kIsWeb || !Platform.isWindows)
              ? const {
                  'User-Agent':
                      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
                  'Accept': '*/*',
                }
              : null,
          tag: mediaItem,
        );
        await _player.setAudioSource(source);
        if (generation != _playbackGeneration) return;
        if (initialPosition != null && initialPosition > Duration.zero) {
          await _player.seek(initialPosition);
        }
        await _player.setSpeed(speedNotifier.value);
        unawaited(_player.play().catchError((Object _) {}));
        return;
      } catch (err) {
        if (generation != _playbackGeneration) return;
        if (err.toString().contains('Loading interrupted') ||
            err.toString().contains('abort')) {
          return;
        }
        lastError = err;
      }
    }

    if (generation != _playbackGeneration) return;
    if (lastError != null &&
        (lastError.toString().contains('Loading interrupted') ||
            lastError.toString().contains('abort'))) {
      return;
    }

    _activeLectureNotifier.value = null;
    _clearQueueNavigation();
    throw lastError ??
        Exception('تعذر تشغيل الدرس، يرجى التأكد من اتصال الإنترنت');
  }

  Future<void> pause() async {
    await _player.pause();
  }

  Future<void> resume() async {
    unawaited(_player.play().catchError((Object _) {}));
  }

  Future<void> stop() async {
    _playbackGeneration++;
    _activeLectureNotifier.value = null;
    _clearQueueNavigation();
    await _player.stop();
    cancelSleepTimer();
  }

  Future<void> seek(Duration pos) async {
    await _player.seek(pos);
  }

  Future<void> seekRelative(Duration delta) async {
    final current = _player.position;
    final total = _player.duration ?? Duration.zero;
    final target = current + delta;
    if (target < Duration.zero) {
      await seek(Duration.zero);
    } else if (total > Duration.zero && target > total) {
      await seek(total);
    } else {
      await seek(target);
    }
  }

  Future<void> setSpeed(double speed) async {
    speedNotifier.value = speed;
    await _player.setSpeed(speed);
  }

  void setSleepTimer(Duration duration, {VoidCallback? onExpire}) {
    cancelSleepTimer();
    sleepTimerRemainingNotifier.value = duration;
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining = sleepTimerRemainingNotifier.value;
      if (remaining == null || remaining.inSeconds <= 1) {
        cancelSleepTimer();
        pause();
        onExpire?.call();
      } else {
        sleepTimerRemainingNotifier.value =
            remaining - const Duration(seconds: 1);
      }
    });
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepTimerRemainingNotifier.value = null;
  }

  Future<String> downloadLecture(LectureItem lecture) async {
    final dir = await getApplicationDocumentsDirectory();
    final lecturesDir = Directory('${dir.path}/lectures');
    if (!await lecturesDir.exists()) {
      await lecturesDir.create(recursive: true);
    }

    final safeFileName = lecture.id.replaceAll(RegExp(r'[^\w\-]'), '_');
    final filePath = '${lecturesDir.path}/$safeFileName.mp3';

    final id = lecture.id;
    _updateProgress(id, 0.01);

    Object? lastError;
    final urls = lecture.allUrls;
    for (final url in urls) {
      try {
        await _dio.download(
          url,
          filePath,
          onReceiveProgress: (received, total) {
            if (total > 0) {
              final progress = (received / total).clamp(0.0, 1.0);
              _updateProgress(id, progress);
            }
          },
        );
        _clearProgress(id);
        return filePath;
      } catch (err) {
        lastError = err;
        final f = File(filePath);
        if (await f.exists()) await f.delete();
      }
    }

    _clearProgress(id);
    throw lastError ?? Exception('تعذر تحميل الدرس');
  }

  void _updateProgress(String id, double val) {
    final map = Map<String, double>.from(downloadProgressNotifier.value);
    map[id] = val;
    downloadProgressNotifier.value = map;
  }

  void _clearProgress(String id) {
    final map = Map<String, double>.from(downloadProgressNotifier.value);
    map.remove(id);
    downloadProgressNotifier.value = map;
  }

  Future<void> deleteDownload(String path) async {
    final active = _activeLectureNotifier.value;
    if (active?.localPath == path) {
      await stop();
    }
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }
}
