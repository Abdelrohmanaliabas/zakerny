import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zakerny/src/core/storage/app_local_store.dart';
import 'package:zakerny/src/features/dua_tawashih/application/dua_tawashih_controller.dart';
import 'package:zakerny/src/features/dua_tawashih/data/dua_tawashih_repository.dart';
import 'package:zakerny/src/features/lectures/application/lecture_service.dart';
import 'package:zakerny/src/features/lectures/application/lectures_controller.dart';
import 'package:zakerny/src/features/lectures/data/lecture_repository.dart';
import 'package:zakerny/src/features/recitations/application/recitations_controller.dart';
import 'package:zakerny/src/features/recitations/data/recitation_repository.dart';
import 'package:zakerny/src/features/recitations/data/recitation_service.dart';
import 'package:zakerny/src/features/recitations/domain/recitation_models.dart';
import 'package:zakerny/src/features/recitations/presentation/widgets/recitation_player_bar.dart';

class _FakeAudioPlayer implements AudioPlayer {
  final _playerStateController = StreamController<PlayerState>.broadcast();
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();

  final List<AudioSource> loadedSources = [];
  PlayerState _state = PlayerState(false, ProcessingState.idle);
  Duration _position = Duration.zero;
  final Duration _duration = const Duration(minutes: 2);
  Completer<void>? _playCompleter;

  @override
  Stream<PlayerState> get playerStateStream => _playerStateController.stream;

  @override
  PlayerState get playerState => _state;

  @override
  bool get playing => _state.playing;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Duration get position => _position;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  Duration? get duration => _duration;

  void _emit(PlayerState next) {
    _state = next;
    _playerStateController.add(next);
  }

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    loadedSources.add(audioSource);
    _position = initialPosition ?? Duration.zero;
    _emit(PlayerState(_state.playing, ProcessingState.ready));
    _durationController.add(_duration);
    return _duration;
  }

  @override
  Future<void> play() {
    if (_state.playing) return Future.value();
    _emit(PlayerState(true, _state.processingState));
    _playCompleter = Completer<void>();
    return _playCompleter!.future;
  }

  @override
  Future<void> pause() async {
    _emit(PlayerState(false, _state.processingState));
    if (_playCompleter != null && !_playCompleter!.isCompleted) {
      _playCompleter!.complete();
    }
  }

  @override
  Future<void> stop() async {
    _emit(PlayerState(false, ProcessingState.idle));
    if (_playCompleter != null && !_playCompleter!.isCompleted) {
      _playCompleter!.complete();
    }
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    _position = position ?? Duration.zero;
    _positionController.add(_position);
  }

  @override
  Future<void> setSpeed(double speed) async {}

  /// Simulates natural end-of-track completion in just_audio (which emits
  /// ProcessingState.completed while playing remains true, plus a duplicate
  /// completed emission like just_audio_windows sometimes sends).
  Future<void> completeTrack() async {
    _emit(PlayerState(true, ProcessingState.completed));
    _emit(PlayerState(false, ProcessingState.completed));
    if (_playCompleter != null && !_playCompleter!.isCompleted) {
      _playCompleter!.complete();
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  Future<void> disposePlayer() async {
    await _playerStateController.close();
    await _positionController.close();
    await _durationController.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const testReciter = Reciter(
    id: 'alafasy',
    name: 'مشاري راشد العفاسي',
    surahs: [
      RecitationSurah(id: 71, name: 'سورة نوح', url: 'https://example.com/071.mp3'),
      RecitationSurah(id: 72, name: 'سورة الجن', url: 'https://example.com/072.mp3'),
      RecitationSurah(id: 73, name: 'سورة المزمل', url: 'https://example.com/073.mp3'),
    ],
  );

  test('RecitationsController auto-plays next surahs sequentially until end of list', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SharedPrefsAppLocalStore();
    await store.init();

    final fakePlayer = _FakeAudioPlayer();
    final service = RecitationService(player: fakePlayer);
    service.setAutoPlayNext(true);
    final controller = RecitationsController(RecitationRepository(store), service);

    // Start from Surah 71
    await controller.play(testReciter, testReciter.surahs[0]);
    expect(controller.activeRecitation?.surah.id, 71);
    expect(controller.hasNext, isTrue);
    expect(controller.hasPrevious, isFalse);

    // Complete 71 -> should auto-advance to 72
    await fakePlayer.completeTrack();
    expect(controller.activeRecitation?.surah.id, 72);
    expect(controller.hasNext, isTrue);
    expect(controller.hasPrevious, isTrue);
    expect(fakePlayer.playing, isTrue);

    // Complete 72 -> should auto-advance to 73 (and keep advancing)
    await fakePlayer.completeTrack();
    expect(controller.activeRecitation?.surah.id, 73);
    expect(controller.hasNext, isFalse);
    expect(controller.hasPrevious, isTrue);
    expect(fakePlayer.playing, isTrue);

    // Manual previous jumps back to 72
    await controller.playPrevious();
    expect(controller.activeRecitation?.surah.id, 72);

    // Manual next jumps to 73
    await controller.playNext();
    expect(controller.activeRecitation?.surah.id, 73);

    // Complete 73 (last surah) -> stops cleanly
    await fakePlayer.completeTrack();
    expect(controller.activeRecitation, isNull);
    expect(fakePlayer.playing, isFalse);
    expect(fakePlayer.loadedSources.length, 5);

    await fakePlayer.disposePlayer();
  });

  test('RecitationService stops instead of advancing when autoPlayNext is disabled', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SharedPrefsAppLocalStore();
    await store.init();

    final fakePlayer = _FakeAudioPlayer();
    final service = RecitationService(player: fakePlayer);
    service.setAutoPlayNext(false);
    final controller = RecitationsController(RecitationRepository(store), service);

    await controller.play(testReciter, testReciter.surahs[0]);
    expect(controller.activeRecitation?.surah.id, 71);

    await fakePlayer.completeTrack();
    expect(controller.activeRecitation, isNull);
    expect(fakePlayer.loadedSources.length, 1);

    service.setAutoPlayNext(true);
    await fakePlayer.disposePlayer();
  });

  test('DuaTawashihController auto-plays next tawashih item sequentially', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SharedPrefsAppLocalStore();
    await store.init();

    final fakePlayer = _FakeAudioPlayer();
    final service = RecitationService(player: fakePlayer);
    service.setAutoPlayNext(true);
    final controller = DuaTawashihController(
      repository: DuaTawashihRepository(store),
      recitationService: service,
    );

    final items = controller.filteredTawashih;
    expect(items.length, greaterThanOrEqualTo(2));

    await controller.playTawashih(items[0]);
    expect(controller.currentTawashihId, items[0].id);

    await fakePlayer.completeTrack();
    expect(controller.currentTawashihId, items[1].id);
    expect(service.activeRecitation?.customTitle, items[1].title);

    await service.stop();
    expect(controller.currentTawashihId, isNull);

    controller.dispose();
    await fakePlayer.disposePlayer();
  });

  test('LecturesController auto-plays next lecture in series sequentially', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SharedPrefsAppLocalStore();
    await store.init();

    final fakePlayer = _FakeAudioPlayer();
    final service = LectureService(player: fakePlayer);
    service.setAutoPlayNext(true);
    final controller = LecturesController(
      repository: LectureRepository(store),
      service: service,
    );

    final seriesLectures = controller.allSeries
        .map((s) => controller.getLecturesForSeries(s.id))
        .firstWhere((list) => list.length >= 2);

    await controller.play(seriesLectures[0]);
    expect(service.activeLecture?.lecture.id, seriesLectures[0].id);
    expect(service.hasNext, isTrue);

    await fakePlayer.completeTrack();
    expect(service.activeLecture?.lecture.id, seriesLectures[1].id);

    await service.stop();
    controller.dispose();
    await fakePlayer.disposePlayer();
  });

  testWidgets('RecitationPlayerBar renders cleanly on mobile and desktop without overflow', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = SharedPrefsAppLocalStore();
    await store.init();

    final fakePlayer = _FakeAudioPlayer();
    final service = RecitationService(player: fakePlayer);
    final controller = RecitationsController(RecitationRepository(store), service);

    await controller.play(testReciter, testReciter.surahs[1]);

    // Mobile narrow viewport (360x640)
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Center(child: RecitationPlayerBar(service: service)),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('سورة الجن'), findsOneWidget);
    expect(find.text('تلقائي'), findsOneWidget);
    expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
    expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);

    // Toggle auto-play pill -> switches label to 'فردي'
    await tester.tap(find.text('تلقائي'));
    await tester.pump();
    expect(find.text('فردي'), findsOneWidget);

    // Desktop wide viewport (1280x800)
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Center(child: RecitationPlayerBar(service: service)),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.tv_rounded), findsOneWidget);

    await service.stop();
    await fakePlayer.disposePlayer();
  });
}
