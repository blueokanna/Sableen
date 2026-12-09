import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'danmaku.dart';
import 'design.dart';
import 'episode_media.dart';
import 'episode_picker.dart';
import 'favorite_button.dart';
import 'library.dart';
import 'offline.dart';
import 'player_open.dart';
import 'player_sheet.dart';
import 'playback_shortcuts.dart';
import 'playback_stall.dart';
import 'playback_window.dart';
import 'src/rust/api/library.dart';
import 'src/rust/api/media.dart';
import 'video_quality.dart';

bool _acceleratedTexture = true;
bool _androidEmulator = false;

Future<void> initializePlayback() async {
  MediaKit.ensureInitialized();
  if (androidVideo) {
    _androidEmulator =
        await const OptionalMethodChannel('com.alexmercerind/media_kit_video')
            .invokeMethod<bool>('Utils.IsEmulator') ??
        false;
  }
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS) {
    _acceleratedTexture =
        await const MethodChannel('sableen/video')
            .invokeMethod<bool>('supportsAcceleratedTexture') ??
        false;
  }
}

class Theater extends StatefulWidget {
  const Theater({
    super.key,
    required this.library,
    required this.drama,
    required this.initial,
    this.initialFile,
    this.preferOffline = false,
    this.openCenc = prepareCencPlayback,
    this.poster,
  });
  final Library library;
  final Drama drama;
  final int initial;
  final Episode? initialFile;
  final bool preferOffline;
  final Future<String?> Function(Episode, String?) openCenc;
  final ImageProvider? poster;
  @override
  State<Theater> createState() => _TheaterState();
}

class _TheaterState extends State<Theater> with WidgetsBindingObserver {
  late final Player player;
  late final VideoController video;
  final subscriptions = <StreamSubscription<dynamic>>[];
  final elapsed = Stopwatch();
  final timeline = ValueNotifier(0);
  final playedInSession = <String>{};
  late Drama drama;
  late int index;
  int watched = 0, previous = 0, lastWrite = 0;
  bool opening = true, failed = false, closed = false, completed = false;
  bool mediaOpened = false;
  bool awaitingNetworkStart = false;
  bool needsStreamingWorker = false;
  bool background = false, seeking = false;
  bool choosingNext = false;
  bool showControls = true, smallWindow = false, supportsPip = false;
  bool landscape = false;
  bool fill = false;
  bool fullscreen = true;
  bool changingFullscreen = false;
  bool choosingEpisode = false;
  DanmakuSettings danmaku = const DanmakuSettings();
  ({String url, DateTime requested, Future<String?> address})? prefetch;
  Timer? hideControls;
  Timer? stallTimer;
  PlaybackStall stall = PlaybackStall();
  int visibilityChange = 0;
  late final VoidCallback removePipListener;
  late final VoidCallback removeFullscreenListener;
  double? dragging;
  double requested = 0;
  int? pendingStart;
  double swipeDistance = 0;
  String? localSource;
  String? cencSource;
  int openRevision = 0;
  late Episode episode;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    removePipListener = observeBrowserPipExit(_refreshVisibility);
    removeFullscreenListener = observeBrowserFullscreen(_update);
    if (androidVideo) {
      displayChannel.setMethodCallHandler((call) async {
        if (call.method == 'pipChanged' && !closed) {
          smallWindow = call.arguments == true;
          _refreshVisibility();
          _update();
        }
      });
    }
    supportsSmallWindow().then((value) {
      supportsPip = value;
      _update();
    });
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    background =
        lifecycle == AppLifecycleState.paused ||
        lifecycle == AppLifecycleState.hidden;
    index = widget.initial;
    drama = widget.drama;
    episode = widget.initialFile ?? drama.episodes[index];
    playedInSession.add(drama.id);
    player = Player(
      configuration: const PlayerConfiguration(
        bufferSize: 16 * 1024 * 1024,
        protocolWhitelist: [
          'http',
          'https',
          'httpproxy',
          'tcp',
          'tls',
          'crypto',
          'file',
        ],
      ),
    );
    video = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: _acceleratedTexture,
        vo: _androidEmulator ? 'mediacodec_embed' : null,
        hwdec: _androidEmulator ? 'mediacodec' : null,
      ),
    );
    subscriptions.addAll([
      player.stream.position.listen(_position),
      player.stream.duration.listen((_) {
        if (player.state.duration > Duration.zero) awaitingNetworkStart = false;
        _resumeWhenReady();
        _update();
      }),
      player.stream.width.listen((_) => _update()),
      player.stream.height.listen((_) => _update()),
      player.stream.buffering.listen((_) {
        _resetEvidence();
        if (!opening && !player.state.buffering && showControls) {
          _scheduleControls(player.state.playing);
        }
        _cadence();
        _update();
      }),
      player.stream.playing.listen((playing) {
        _watchPlayback();
        _scheduleControls(playing);
        _resetEvidence();
        _cadence();
        if (!playing && !opening) _save();
        _update();
      }),
      player.stream.tracks.listen((_) {
        _cadence();
        _update();
      }),
      player.stream.track.listen((_) {
        _cadence();
        _update();
      }),
      player.stream.rate.listen((_) {
        _resetEvidence();
        _update();
      }),
      player.stream.completed.listen((done) {
        if (!done ||
            closed ||
            opening ||
            completed ||
            failed ||
            !mediaOpened ||
            awaitingNetworkStart) {
          return;
        }
        final duration = player.state.duration.inMilliseconds;
        final position = math.max(
          previous,
          player.state.position.inMilliseconds,
        );
        if ((episode.isFullLength || episode.playsHongguoApp) &&
            (!_matchesDuration(duration) || position + 1500 < duration)) {
          failed = true;
          _cadence();
          _update();
          return;
        }
        completed = true;
        _save();
        _cadence();
        if (!background) unawaited(_advance());
        _update();
      }),
      player.stream.error.listen((error) {
        if (error.isNotEmpty && !closed && !awaitingNetworkStart) {
          failed = true;
          _cadence();
          _update();
        }
      }),
    ]);
    unawaited(_open(index, file: episode));
  }

  void _update() {
    if (mounted && !closed) setState(() {});
  }

  void _watchPlayback() {
    bool active() =>
        !closed &&
        !opening &&
        mediaOpened &&
        (player.state.playing || awaitingNetworkStart);
    if (!active()) {
      stallTimer?.cancel();
      stall.suspend();
      return;
    }
    if (stallTimer?.isActive == true) return;
    void check() {
      if (!active() ||
          background ||
          seeking ||
          dragging != null ||
          failed ||
          completed) {
        stall.suspend();
        return;
      }
      switch (stall.observe(
        elapsed.elapsed,
        player.state.position,
        player.state.buffer,
      )) {
        case StallAction.wait:
          return;
        case StallAction.reopen:
          unawaited(
            _open(
              index,
              file: episode,
              resumeMs: pendingStart ?? previous,
              recovering: true,
            ),
          );
        case StallAction.stop:
          stallTimer?.cancel();
          awaitingNetworkStart = false;
          failed = true;
          unawaited(player.pause());
          _cadence();
          _update();
      }
    }

    check();
    stallTimer = Timer.periodic(const Duration(seconds: 1), (_) => check());
  }

  void _scheduleControls(bool playing) {
    if (closed) return;
    hideControls?.cancel();
    if (!playing || MediaQuery.accessibleNavigationOf(context)) {
      showControls = true;
    } else {
      hideControls = Timer(const Duration(seconds: 3), () {
        if (!closed && ModalRoute.of(context)?.isCurrent == false) {
          _scheduleControls(player.state.playing);
          return;
        }
        if (!closed &&
            dragging == null &&
            !failed &&
            !opening &&
            !player.state.buffering) {
          setState(() => showControls = false);
        }
      });
    }
  }

  void _reveal() {
    final hidden = !showControls;
    _scheduleControls(player.state.playing);
    if (hidden) setState(() => showControls = true);
  }

  void _togglePlaying() {
    if (opening || choosingNext || closed || background) return;
    _reveal();
    if (completed || failed) {
      unawaited(_open(index, file: episode));
    } else {
      if (player.state.playing) awaitingNetworkStart = false;
      unawaited(player.playOrPause());
    }
  }

  void _toggleLandscape() {
    setState(() => landscape = !landscape);
    if (playbackOnPhone(context)) {
      unawaited(
        setPhoneOrientation(
          landscape ? PhoneOrientation.landscape : PhoneOrientation.automatic,
        ),
      );
    }
    _reveal();
  }

  bool get isFullscreen => browserFullscreen ?? fullscreen;

  Future<void> _toggleFullscreen() async {
    if (closed || smallWindow || changingFullscreen) return;
    final enabled = !isFullscreen;
    changingFullscreen = true;
    try {
      await setTheaterFullscreen(enabled);
      fullscreen = enabled;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.zh('无法切换全屏', '無法切換全螢幕'))),
        );
      }
    } finally {
      changingFullscreen = false;
    }
    if (mounted && !closed) {
      _reveal();
      _update();
    }
  }

  Future<void> _showDanmaku() async {
    final current = (drama.id, episode.id);
    final choice = await showDialog<DanmakuSettings>(
      context: context,
      builder: (_) => DanmakuSettingsDialog(initial: danmaku),
    );
    if (choice != null &&
        mounted &&
        !closed &&
        current == (drama.id, episode.id)) {
      setState(() => danmaku = choice);
    }
  }

  void _prefetchFollowing(int position, int duration) {
    if (widget.preferOffline ||
        position < 1000 ||
        duration <= 0 ||
        duration - position > 30000) {
      return;
    }
    final next = drama.nextEpisodeIndex(index);
    if (next == null) return;
    final file = drama.episodes[next];
    if (file.needsHongguoAppStream ||
        !canPrefetchPlayback(file) ||
        prefetch?.url == file.url) {
      return;
    }
    prefetch = (
      url: file.url,
      requested: DateTime.now(),
      address: playbackUrl(file)
          .then<String?>((url) => url, onError: (Object _) => null),
    );
  }

  Future<void> _open(
    int next, {
    Drama? series,
    Episode? file,
    int? resumeMs,
    bool play = true,
    bool recovering = false,
  }) async {
    if (closed) return;
    final revision = ++openRevision;
    stallTimer?.cancel();
    if (!recovering) stall = PlaybackStall();
    stall.suspend();
    bool current() => !closed && revision == openRevision;
    if (!opening && !completed) _save();
    final existing = (drama.id, episode.id);
    final prepared = prefetch;
    prefetch = null;
    opening = true;
    mediaOpened = false;
    awaitingNetworkStart = false;
    needsStreamingWorker = false;
    failed = false;
    completed = false;
    dragging = null;
    if (series != null) {
      drama = series;
      playedInSession.add(drama.id);
    }
    index = next;
    episode = file ?? drama.episodes[index];
    if (existing != (drama.id, episode.id)) {
      danmaku = danmaku.withCues(const []);
    }
    pendingStart = null;
    timeline.value = 0;
    _cadence();
    _update();
    try {
      final old = localSource;
      final oldCenc = cencSource;
      cencSource = null;
      localSource = null;
      try {
        await Future.wait([
          if (oldCenc != null) closeCencPlayback(url: oldCenc),
          if (player.state.playlist.medias.isNotEmpty) player.stop(),
        ]);
      } finally {
        releaseOfflinePath(old);
      }
      if (!current()) return;
      final local = widget.preferOffline ? await offlinePath(episode) : null;
      if (!current()) {
        releaseOfflinePath(local);
        return;
      }
      localSource = local;
      final stored = widget.library.latest(drama.id, episode.id);
      final prior =
          stored != null &&
              !episode.replacesShorterCut(stored, localFile: local != null) &&
              !episode.hasLongerHistory(stored, localFile: local != null)
          ? stored
          : null;
      previous =
          resumeMs ?? (prior == null || prior.completed ? 0 : prior.positionMs);
      // The emulator must see a decoded frame before seeking its new surface.
      final deferSeek = kIsWeb || _androidEmulator;
      pendingStart = deferSeek && previous > 0 ? previous : null;
      watched = prior?.watchedMs ?? 0;
      timeline.value = previous;
      final cenc = await widget.openCenc(episode, local);
      if (!current()) {
        if (cenc != null) await closeCencPlayback(url: cenc);
        return;
      }
      cencSource = cenc;
      String? ready;
      if (local == null &&
          prepared != null &&
          prepared.url == episode.url &&
          DateTime.now().difference(prepared.requested) <
              const Duration(seconds: 45)) {
        ready = await prepared.address.timeout(
          const Duration(seconds: 2),
          onTimeout: () => null,
        );
      }
      if (!current()) return;
      final source = cenc ?? local ?? ready ?? await playbackUrl(episode);
      if (!current()) return;
      final http =
          source.startsWith('https://') || source.startsWith('http://');
      // libmpv can go idle after an HTTP read timeout before emitting any
      // metadata. Keep the bounded startup watchdog alive in that state.
      awaitingNetworkStart = !kIsWeb && http && play && !background;
      await openPlayerMedia(
        player,
        Media(
          source,
          httpHeaders: http ? const {'Cache-Control': 'no-store'} : null,
          start: !deferSeek && previous > 0
              ? Duration(milliseconds: previous)
              : null,
        ),
        play: play && !background,
      ).timeout(const Duration(seconds: 30));
      if (!current()) return;
      mediaOpened = true;
      if (!closed && background) await player.pause();
    } catch (error) {
      if (!current()) return;
      awaitingNetworkStart = false;
      final cenc = cencSource;
      cencSource = null;
      try {
        await Future.wait([
          if (cenc != null) closeCencPlayback(url: cenc),
          player.stop(),
        ]);
      } catch (_) {}
      if (!current()) return;
      failed = true;
      needsStreamingWorker = error is StreamingWorkerUnavailable;
    }
    if (!current()) return;
    opening = false;
    _resumeWhenReady();
    _scheduleControls(player.state.playing);
    lastWrite = 0;
    lastTick = 0;
    elapsed.reset();
    elapsed.start();
    _watchPlayback();
    _resetEvidence();
    _cadence();
    _update();
  }

  Future<void> _advance({bool manual = false}) async {
    if (opening ||
        choosingNext ||
        seeking ||
        closed ||
        background ||
        !manual && !episode.isFullLength && !episode.playsHongguoApp) {
      return;
    }
    final next = drama.nextEpisodeIndex(index);
    if (next != null) {
      await _open(next);
      return;
    }
    if (!drama.endsSeasonAt(index)) {
      if (manual) _reveal();
      return;
    }
    final nextSeason = widget.library.neighboringSeason(drama, 1);
    if (nextSeason != null) {
      final first = drama.adjacentSeasonEpisode(nextSeason, 1);
      if (first != null) await _open(first, series: nextSeason);
      if (first == null && manual) _reveal();
      return;
    }
    if (!completed) {
      if (manual) _reveal();
      return;
    }
    choosingNext = true;
    try {
      final series = await widget.library.nextDrama({
        ...playedInSession,
        for (final season in widget.library.seasonsFor(drama)) season.id,
      });
      if (closed || background || !completed || series == null) return;
      final first = series.startingIndex();
      if (first != null) await _open(first, series: series);
    } catch (error) {
      if (kDebugMode) debugPrint('Playlist selection failed: $error');
      if (!closed) _reveal();
    } finally {
      choosingNext = false;
    }
  }

  void _swipeEnd(DragEndDetails details) {
    final distance = swipeDistance;
    final velocity = details.primaryVelocity ?? 0;
    swipeDistance = 0;
    if (distance.abs() < 44 && velocity.abs() < 450) return;
    _stepEpisode((distance.abs() >= 44 ? distance : velocity) < 0 ? 1 : -1);
  }

  void _stepEpisode(int offset) {
    if (opening || choosingNext || seeking || closed || background) return;
    if (offset > 0) {
      unawaited(_advance(manual: true));
    } else if (drama.previousEpisodeIndex(index) case final previous?) {
      unawaited(_open(previous));
    } else if (drama.startsSeasonAt(index)) {
      final earlier = widget.library.neighboringSeason(drama, -1);
      final last = earlier == null
          ? null
          : drama.adjacentSeasonEpisode(earlier, -1);
      if (earlier != null && last != null) {
        unawaited(_open(last, series: earlier));
      }
    }
  }

  void _seekBy(int offsetMs) {
    if (opening ||
        choosingNext ||
        seeking ||
        closed ||
        background ||
        completed ||
        failed ||
        dragging != null ||
        player.state.duration <= Duration.zero) {
      return;
    }
    _reveal();
    unawaited(_seek(player.state.position.inMilliseconds + offsetMs));
  }

  int lastTick = 0;
  bool hasBaseline = false;

  void _resetEvidence() {
    hasBaseline = false;
    lastTick = elapsed.elapsedMilliseconds;
  }

  Future<void> _seek(int target) async {
    if (closed || seeking || opening) return;
    seeking = true;
    stall.suspend();
    final currentIndex = index;
    target = target.clamp(0, player.state.duration.inMilliseconds);
    timeline.value = target;
    _resetEvidence();
    _update();
    try {
      await player.seek(Duration(milliseconds: target));
      if (!closed && index == currentIndex) {
        if (target < player.state.duration.inMilliseconds) completed = false;
        previous = target;
        _save(userSeek: true);
      }
    } catch (_) {
      if (!closed && index == currentIndex) {
        timeline.value = previous;
        failed = true;
      }
    } finally {
      if (!closed) {
        seeking = false;
        _resetEvidence();
        _cadence();
        _update();
        if (completed && !background) unawaited(_advance());
      }
    }
  }

  bool _resumeWhenReady() {
    final resume = pendingStart;
    if (resume == null || closed || opening || seeking) return false;
    final duration = player.state.duration.inMilliseconds;
    if (!_matchesDuration(duration)) return true;
    if (_androidEmulator &&
        player.state.playing &&
        player.state.position <= Duration.zero) {
      return true;
    }
    pendingStart = null;
    unawaited(_seek(resume < duration ? resume : 0));
    return true;
  }

  bool _matchesDuration(int duration) =>
      duration > 0 &&
      (!episode.isFullLength || (duration - episode.durationMs!).abs() <= 1000);

  void _position(Duration position) {
    if (closed || opening || seeking || background || !mediaOpened) return;
    final ms = position.inMilliseconds, now = elapsed.elapsedMilliseconds;
    if (ms > 0) awaitingNetworkStart = false;
    final duration = player.state.duration.inMilliseconds;
    if (episode.isFullLength && duration > 0 && !_matchesDuration(duration)) {
      failed = true;
      if (player.state.playing) unawaited(player.pause());
      _cadence();
      _update();
      return;
    }
    if (failed) {
      if (!player.state.playing || player.state.buffering || ms <= previous) {
        return;
      }
      failed = false;
      _resetEvidence();
      _update();
    }
    if (_resumeWhenReady()) return;
    final delta = ms - previous;
    final advancing = player.state.playing && !player.state.buffering;
    if (hasBaseline &&
        advancing &&
        delta > 0 &&
        delta <= (now - lastTick) * player.state.rate + 750) {
      watched += math.min(
        (delta / player.state.rate).round(),
        math.max(0, now - lastTick),
      );
    }
    hasBaseline = advancing;
    previous = ms;
    lastTick = now;
    if (dragging == null &&
        (timeline.value - ms).abs() >=
            (danmaku.enabled && danmaku.cues.isNotEmpty ? 50 : 250)) {
      timeline.value = ms;
    }
    if (advancing) _prefetchFollowing(ms, duration);
    if (now - lastWrite >= 10000) {
      _save();
      lastWrite = now;
    }
  }

  void _save({bool userSeek = false}) {
    final duration = player.state.duration.inMilliseconds;
    if (opening ||
        !mediaOpened ||
        !_matchesDuration(duration) ||
        (watched <= 0 && !userSeek)) {
      return;
    }
    final prior = widget.library.latest(drama.id, episode.id);
    if (prior != null &&
        episode.hasLongerHistory(prior, localFile: localSource != null)) {
      return;
    }
    widget.library.record(
      Progress(
        drama: drama.id,
        episode: episode.id,
        positionMs: (completed ? duration : previous).clamp(0, duration),
        durationMs: duration,
        watchedMs: watched.clamp(0, duration),
        updated: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        completed: completed,
      ),
    );
  }

  void _cadence() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final selected = player.state.track.video;
    final tracks = player.state.tracks.video.where((t) => (t.fps ?? 0) > 0);
    final fps = selected.id == 'no'
        ? 0.0
        : (selected.fps ?? 0) > 0
        ? selected.fps!
        : tracks.where((t) => t.id == selected.id).firstOrNull?.fps ??
              tracks.firstOrNull?.fps ??
              0.0;
    final next =
        closed ||
            opening ||
            failed ||
            completed ||
            background ||
            !player.state.playing ||
            player.state.buffering
        ? 0.0
        : fps;
    if (next == requested) return;
    requested = next;
    unawaited(
      const OptionalMethodChannel('sableen/display')
          .invokeMethod<void>('cadence', next),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final revision = ++visibilityChange;
    if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive) {
      background = false;
      _cadence();
      return;
    }
    unawaited(_checkVisibility(state, revision));
  }

  void _refreshVisibility() {
    if (!closed) {
      didChangeAppLifecycleState(
        WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed,
      );
    }
  }

  Future<void> _checkVisibility(AppLifecycleState state, int revision) async {
    final visible =
        state != AppLifecycleState.detached && await videoInSmallWindow();
    if (closed || visibilityChange != revision) return;
    background = !visible;
    _resetEvidence();
    _cadence();
    if (background) {
      awaitingNetworkStart = false;
      await player.pause();
      if (!closed) _save();
    }
  }

  @override
  void dispose() {
    closed = true;
    removePipListener();
    removeFullscreenListener();
    hideControls?.cancel();
    stallTimer?.cancel();
    if (androidVideo) displayChannel.setMethodCallHandler(null);
    _cadence();
    _save();
    elapsed.stop();
    WidgetsBinding.instance.removeObserver(this);
    for (final s in subscriptions) {
      unawaited(s.cancel());
    }
    timeline.dispose();
    if (cencSource case final url?) unawaited(closeCencPlayback(url: url));
    unawaited(
      player.dispose().whenComplete(() => releaseOfflinePath(localSource)),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final surface = kIsWeb
        // media_kit registers one HTML video element per controller. Keep its
        // view mounted while track dimensions reset so Chrome can finish play().
        ? ValueListenableBuilder<int?>(
            valueListenable: video.id,
            builder: (_, id, _) => id == null
                ? const SizedBox.shrink()
                : HtmlElementView(
                    viewType: 'com.alexmercerind.media_kit_video.$id',
                  ),
          )
        : Video(
            controller: video,
            controls: null,
            pauseUponEnteringBackgroundMode: false,
            subtitleViewConfiguration: const SubtitleViewConfiguration(
              visible: false,
            ),
          );
    final controls = Row(
      children: [
        IconButton.filled(
          tooltip: player.state.playing ? context.zh('暂停', '暫停') : '播放',
          onPressed: opening ? null : _togglePlaying,
          icon: Icon(
            player.state.playing
                ? Icons.pause_rounded
                : Icons.play_arrow_rounded,
          ),
        ),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: timeline,
            builder: (context, position, _) {
              final duration = player.state.duration.inMilliseconds;
              final value = (dragging ?? position.toDouble()).clamp(
                0.0,
                math.max(1, duration).toDouble(),
              );
              return Row(
                children: [
                  Expanded(
                    child: Slider(
                      value: value,
                      max: math.max(1, duration).toDouble(),
                      semanticFormatterCallback: (v) =>
                          playbackClock(v.round()),
                      onChanged: opening || seeking || failed || duration <= 0
                          ? null
                          : (v) {
                              dragging = v;
                              timeline.value = v.round();
                            },
                      onChangeEnd: (v) {
                        dragging = null;
                        _reveal();
                        unawaited(_seek(v.round()));
                      },
                    ),
                  ),
                  Text(
                    '${playbackClock(value.round())} / ${playbackClock(duration)}',
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
    final rotate =
        landscape &&
        !smallWindow &&
        MediaQuery.orientationOf(context) == Orientation.portrait;
    final seasons = widget.library.seasonsFor(drama);
    final width = player.state.width ?? 0;
    final height = player.state.height ?? 0;
    final theater = RotatedBox(
      quarterTurns: rotate ? 1 : 0,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: MouseRegion(
          onHover: (_) => _reveal(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onVerticalDragStart: smallWindow ? null : (_) => swipeDistance = 0,
            onVerticalDragUpdate: smallWindow
                ? null
                : (details) => swipeDistance += details.primaryDelta ?? 0,
            onVerticalDragEnd: smallWindow ? null : _swipeEnd,
            child: Stack(
              fit: StackFit.expand,
              children: [
                FittedBox(
                  fit: fill && !smallWindow ? BoxFit.cover : BoxFit.contain,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                    width: width > 0 && height > 0 ? width.toDouble() : 360,
                    height: width > 0 && height > 0 ? height.toDouble() : 640,
                    child: surface,
                  ),
                ),
                if (widget.poster case final poster?
                    when drama.id == widget.drama.id &&
                        !MediaQuery.disableAnimationsOf(context))
                  Hero(
                    tag: widget.drama.id,
                    flightShuttleBuilder: (_, animation, direction, _, _) =>
                        FadeTransition(
                          opacity: ReverseAnimation(animation),
                          child: Image(
                            image: poster,
                            fit: BoxFit.contain,
                            excludeFromSemantics: true,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                    child: const SizedBox.expand(),
                  ),
                if (!smallWindow) ...[
                  if (danmaku.enabled && danmaku.cues.isNotEmpty)
                    DanmakuOverlay(position: timeline, settings: danmaku),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: _reveal,
                  ),
                  Center(
                    child: FractionallySizedBox(
                      widthFactor: .45,
                      heightFactor: .45,
                      child: GestureDetector(
                        key: const ValueKey('center-playback'),
                        behavior: HitTestBehavior.opaque,
                        onTap: _togglePlaying,
                        onDoubleTap: _toggleFullscreen,
                        child: Semantics(
                          button: true,
                          label: player.state.playing
                              ? context.zh('暂停', '暫停')
                              : '播放',
                        ),
                      ),
                    ),
                  ),
                  if (!failed && (opening || player.state.buffering))
                    const IgnorePointer(
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (failed)
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (needsStreamingWorker)
                            Text(
                              context.zh(
                                '在线播放需要浏览器启用 Service Worker',
                                '線上播放需要瀏覽器啟用 Service Worker',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white),
                            ),
                          FilledButton.tonalIcon(
                            onPressed: opening
                                ? null
                                : () => _open(index, file: episode),
                            icon: const Icon(Icons.refresh_rounded),
                            label: Text(context.zh('播放失败，重试', '播放失敗，重試')),
                          ),
                        ],
                      ),
                    ),
                  AnimatedSwitcher(
                    duration: motion(context),
                    switchInCurve: fluidCurve,
                    child: showControls || failed
                        ? SafeArea(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                children: [
                                  OverflowBar(
                                    alignment: MainAxisAlignment.end,
                                    overflowAlignment: OverflowBarAlignment.end,
                                    children: [
                                      IconButton.filledTonal(
                                        tooltip: MaterialLocalizations.of(
                                          context,
                                        ).backButtonTooltip,
                                        onPressed: () =>
                                            Navigator.maybePop(context),
                                        icon: const Icon(
                                          Icons.arrow_back_rounded,
                                        ),
                                      ),
                                      FavoriteButton(
                                        library: widget.library,
                                        id: drama.id,
                                      ),
                                      if (seasons.length > 1)
                                        IconButton.filledTonal(
                                          tooltip: '系列全季',
                                          icon: const Icon(
                                            Icons.collections_bookmark_outlined,
                                          ),
                                          onPressed: opening || seeking
                                              ? null
                                              : () => _selectEpisode(
                                                  rotate,
                                                  selectSeasonFirst: true,
                                                ),
                                        ),
                                      downloadButton(
                                        widget.library.downloadCatalog,
                                        drama: drama,
                                        episode: episode,
                                        rotated: rotate,
                                      ),
                                      IconButton.filledTonal(
                                        tooltip: landscape
                                            ? context.zh('跟随设备方向', '跟隨裝置方向')
                                            : context.zh('横屏播放', '橫向播放'),
                                        onPressed: _toggleLandscape,
                                        icon: const Icon(
                                          Icons.screen_rotation_outlined,
                                        ),
                                      ),
                                      IconButton.filledTonal(
                                        tooltip: isFullscreen
                                            ? context.zh('退出全屏', '退出全螢幕')
                                            : context.zh('全屏播放', '全螢幕播放'),
                                        onPressed: _toggleFullscreen,
                                        icon: Icon(
                                          isFullscreen
                                              ? Icons.fullscreen_exit_rounded
                                              : Icons.fullscreen_rounded,
                                        ),
                                      ),
                                      PopupMenuButton<String>(
                                        tooltip: context.zh('画面和弹幕', '畫面和彈幕'),
                                        onSelected: (value) {
                                          if (value == 'fit') {
                                            setState(() => fill = !fill);
                                          } else {
                                            unawaited(_showDanmaku());
                                          }
                                        },
                                        itemBuilder: (context) => [
                                          PopupMenuItem(
                                            value: 'fit',
                                            child: Text(
                                              fill
                                                  ? context.zh(
                                                      '显示完整画面',
                                                      '顯示完整畫面',
                                                    )
                                                  : context.zh('铺满画面', '填滿畫面'),
                                            ),
                                          ),
                                          PopupMenuItem(
                                            value: 'comments',
                                            child: Text(
                                              context.zh('弹幕设置', '彈幕設定'),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (supportsPip)
                                        IconButton.filledTonal(
                                          tooltip: context.zh('小窗播放', '小窗播放'),
                                          onPressed: () async {
                                            final w = player.state.width ?? 0,
                                                h = player.state.height ?? 0;
                                            final ok = await enterSmallWindow(
                                              w > 0 && h > 0 ? w / h : 1.0,
                                            );
                                            if (context.mounted && !ok) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(
                                                    SnackBar(
                                                      content: Text(
                                                        context.zh(
                                                          '系统未开启小窗',
                                                          '系統未開啟小窗',
                                                        ),
                                                      ),
                                                    ),
                                                  );
                                            }
                                          },
                                          icon: const Icon(
                                            Icons
                                                .picture_in_picture_alt_rounded,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const Spacer(),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 720,
                                    ),
                                    child: Card.filled(
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          12,
                                          8,
                                          16,
                                          6,
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    '${drama.title} · ${episode.title}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .titleSmall,
                                                  ),
                                                ),
                                                Tooltip(
                                                  message: context.zh(
                                                    '播放倍速',
                                                    '播放倍速',
                                                  ),
                                                  child: TextButton(
                                                    onPressed: opening
                                                        ? null
                                                        : () => _selectRate(
                                                            rotate,
                                                          ),
                                                    child: Text(
                                                      '${_rateLabel(player.state.rate)}×',
                                                    ),
                                                  ),
                                                ),
                                                VideoQuality(
                                                  key: ValueKey(episode.id),
                                                  player: player,
                                                  episode: episode,
                                                  selectFile: (file) {
                                                    if (opening ||
                                                        seeking ||
                                                        closed) {
                                                      return;
                                                    }
                                                    final source =
                                                        drama.episodes[index];
                                                    unawaited(
                                                      _open(
                                                        index,
                                                        file: source
                                                            .withEncoding(file),
                                                        resumeMs: player
                                                            .state
                                                            .position
                                                            .inMilliseconds,
                                                        play: player
                                                            .state
                                                            .playing,
                                                      ),
                                                    );
                                                  },
                                                  enabled: !opening && !seeking,
                                                  rotated: rotate,
                                                ),
                                                IconButton(
                                                  tooltip: context.zh(
                                                    '选集',
                                                    '選集',
                                                  ),
                                                  icon: const Icon(
                                                    Icons
                                                        .video_library_outlined,
                                                  ),
                                                  onPressed: opening || seeking
                                                      ? null
                                                      : () => _selectEpisode(
                                                          rotate,
                                                        ),
                                                ),
                                              ],
                                            ),
                                            controls,
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return PlaybackShortcuts(
      enabled: !smallWindow,
      onToggle: _togglePlaying,
      onEpisode: _stepEpisode,
      onSeek: _seekBy,
      onFullscreen: _toggleFullscreen,
      onPicker: () {
        if (!choosingEpisode && !opening && !seeking) {
          _selectEpisode(rotate);
        }
      },
      child: theater,
    );
  }

  Future<void> _selectEpisode(
    bool rotated, {
    bool selectSeasonFirst = false,
  }) async {
    if (choosingEpisode) return;
    choosingEpisode = true;
    final series = drama;
    final picked = await showPlayerSheet<EpisodeChoice>(
      context: context,
      rotated: rotated,
      sidePanel: true,
      builder: (context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(
            LogicalKeyboardKey.keyJ,
            includeRepeats: false,
          ): () =>
              Navigator.maybePop(context),
        },
        child: Focus(
          autofocus: true,
          child: EpisodePicker(
            drama: series,
            current: index,
            seasons: widget.library.seasonsFor(series),
            editionsFor: widget.library.editionsFor,
            history: widget.library.history,
            descriptionFor: widget.library.descriptionFor,
            castFor: widget.library.castFor,
            selectSeasonFirst: selectSeasonFirst,
          ),
        ),
      ),
    ).whenComplete(() => choosingEpisode = false);
    if (!closed &&
        !opening &&
        !choosingNext &&
        drama == series &&
        picked != null) {
      final next = picked.index;
      if (picked.season.id != drama.id || next != index) {
        await _open(next, series: picked.season);
      }
    }
  }

  String _rateLabel(double rate) =>
      rate == rate.roundToDouble() ? rate.toStringAsFixed(0) : rate.toString();

  Future<void> _selectRate(bool rotated) async {
    final rate = await showPlayerSheet<double>(
      context: context,
      rotated: rotated,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(title: Text(ctx.zh('播放倍速', '播放倍速'))),
          for (final speed in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
            ListTile(
              title: Text('${_rateLabel(speed)}×'),
              selected: speed == player.state.rate,
              trailing: speed == player.state.rate
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.pop(ctx, speed),
            ),
        ],
      ),
    );
    if (closed || rate == null || rate == player.state.rate) return;
    try {
      await player.setRate(rate);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.zh('倍速切换失败', '倍速切換失敗'))));
      }
    }
  }
}
