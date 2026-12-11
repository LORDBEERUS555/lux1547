import 'dart:async';

import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:rxdart/rxdart.dart';

/// Lux1547 v3: switches [post] to [target], preserving the playback
/// position and play state. Players are cached per URL, so switching
/// back to a rendition that was already loaded is fast.
Future<VideoPlayer?> switchVideoQuality(
  BuildContext context,
  Post post,
  VideoVariant target,
) async {
  final VideoService service = context.read<VideoService>();
  final Settings settings = context.read<Settings>();
  final String currentUrl = post.resolvedVideoUrl(service, settings);
  if (currentUrl == target.url) {
    return service.getVideo(currentUrl);
  }
  final VideoPlayer current = service.getVideo(currentUrl);
  final Duration position = current.state.position;
  final bool wasPlaying = current.state.playing;

  service.setQualityOverride(post.id, target.url);
  final VideoPlayer next = service.getVideo(target.url);
  if (next == current) return next;

  current.pause();
  try {
    await next.initialized
        .firstWhere((ready) => ready)
        .timeout(const Duration(seconds: 15));
  } on Object {
    // The new rendition failed to load; leave it paused rather than
    // hanging the switch forever.
    return next;
  }
  if (position > Duration.zero) await next.seek(position);
  if (wasPlaying) await next.play();
  return next;
}

/// Lux1547 v3: play entry point that first offers the high-quality
/// warning (once per video per session, unless disabled in Settings)
/// when the rendition about to play is very heavy and a lighter one
/// exists to offer instead.
Future<void> requestVideoPlay(
  BuildContext context,
  Post post,
  VideoPlayer player,
) async {
  final Settings settings = context.read<Settings>();
  final VideoService service = context.read<VideoService>();
  if (settings.videoQualityWarning.value && !service.hasWarnedHq(post.id)) {
    final VideoVariant? current = post.variantForUrl(
      post.resolvedVideoUrl(service, settings),
    );
    if (current != null && post.isHeavyVariant(current)) {
      service.markWarnedHq(post.id);
      final VideoVariant? lower = post.variantBelow(current);
      final bool? anyway = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('High-quality video'),
          content: const Text(
            'This is a high-quality video — it might stutter on this phone.',
          ),
          actions: [
            if (lower != null)
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text('Play ${lower.shortLabel} instead'),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Play anyway'),
            ),
          ],
        ),
      );
      if (anyway == false && lower != null) {
        if (!context.mounted) return;
        final VideoPlayer? next = await switchVideoQuality(
          context,
          post,
          lower,
        );
        await next?.play();
        return;
      }
      if (anyway != true) return; // dismissed: leave it paused
    }
  }
  await player.play();
}

/// Lux1547 v3: in-player quality switch. Shows the rendition that is
/// playing now and lets the user pick another; posts with a single
/// rendition render nothing.
class VideoQualityButton extends StatelessWidget {
  const VideoQualityButton({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final List<VideoVariant> variants = post.videoVariants;
    if (variants.length < 2) return const SizedBox.shrink();
    final VideoService service = context.watch<VideoService>();
    final Settings settings = context.watch<Settings>();
    final VideoVariant? current = post.variantForUrl(
      post.resolvedVideoUrl(service, settings),
    );
    return PopupMenuButton<VideoVariant>(
      tooltip: 'Quality',
      initialValue: current,
      onSelected: (variant) => switchVideoQuality(context, post, variant),
      itemBuilder: (context) => [
        for (final variant in variants)
          PopupMenuItem<VideoVariant>(
            value: variant,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 24,
                  child: variant.url == current?.url
                      ? const Icon(Icons.check, size: 18)
                      : null,
                ),
                Text(variant.label),
              ],
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.hd, size: 24, color: Colors.white),
            const SizedBox(width: 4),
            Text(
              current?.shortLabel ?? 'Quality',
              style: const TextStyle(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lux1547 v3: automatic stutter rescue. While the wrapped video
/// plays, this watches playback health — a position that stops
/// advancing, or a buffering state that will not clear — and steps
/// down one rendition at a time, with a short cooldown between steps.
/// It never steps up on its own, and once the lowest rendition is
/// reached it stops intervening for that video.
class VideoQualityGuard extends StatefulWidget {
  const VideoQualityGuard({super.key, required this.post, required this.child});

  final Post post;
  final Widget child;

  @override
  State<VideoQualityGuard> createState() => _VideoQualityGuardState();
}

class _VideoQualityGuardState extends State<VideoQualityGuard> {
  VideoPlayer? _player;
  Timer? _timer;
  Duration _lastPosition = Duration.zero;
  int _stillSamples = 0;
  DateTime? _bufferingSince;
  DateTime _cooldownUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _exhausted = false;
  bool _switching = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final VideoPlayer? next = widget.post.getVideo(context);
    if (next == _player) return;
    _player = next;
    _resetMonitor();
    _exhausted = false;
    _timer?.cancel();
    _timer = next == null
        ? null
        : Timer.periodic(const Duration(seconds: 1), (_) => _sample());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _resetMonitor() {
    _lastPosition = Duration.zero;
    _stillSamples = 0;
    _bufferingSince = null;
  }

  void _sample() {
    final VideoPlayer? player = _player;
    if (player == null || !mounted) return;
    if (!player.state.playing || player.state.completed) {
      _lastPosition = player.state.position;
      _stillSamples = 0;
      _bufferingSince = null;
      return;
    }
    final DateTime now = DateTime.now();
    bool stalled = false;
    if (player.state.buffering) {
      _bufferingSince ??= now;
      if (now.difference(_bufferingSince!) > const Duration(seconds: 3)) {
        stalled = true;
      }
    } else {
      _bufferingSince = null;
      final Duration position = player.state.position;
      if (position - _lastPosition <= const Duration(milliseconds: 100)) {
        _stillSamples++;
      } else {
        _stillSamples = 0;
      }
      _lastPosition = position;
      if (_stillSamples >= 3) stalled = true;
    }
    if (stalled && !_exhausted && !_switching && now.isAfter(_cooldownUntil)) {
      unawaited(_stepDown());
    }
  }

  Future<void> _stepDown() async {
    final VideoPlayer? player = _player;
    if (player == null) return;
    final VideoService service = context.read<VideoService>();
    final Settings settings = context.read<Settings>();
    final VideoVariant? current = widget.post.variantForUrl(
      player.media ?? widget.post.resolvedVideoUrl(service, settings),
    );
    if (current == null) return;
    final VideoVariant? lower = widget.post.variantBelow(current);
    if (lower == null) {
      _exhausted = true;
      return;
    }
    _switching = true;
    _cooldownUntil = DateTime.now().add(const Duration(seconds: 10));
    _resetMonitor();
    try {
      await switchVideoQuality(context, widget.post, lower);
      if (widget.post.variantBelow(lower) == null) _exhausted = true;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Dropped to ${lower.label} — it was stuttering'),
            duration: const Duration(seconds: 3),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      _switching = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class VideoButton extends StatelessWidget {
  const VideoButton({
    super.key,
    required this.player,
    this.size = 54,
    this.post,
  });

  final VideoPlayer player;
  final double size;

  /// The post being played, when known. Enables the high-quality
  /// warning on play (Lux1547 v3).
  final Post? post;

  @override
  Widget build(BuildContext context) {
    ScaffoldFrameController? frameController = ScaffoldFrame.maybeOf(context);
    return SubStream<List<bool>>(
      create: () => CombineLatestStream.list([
        player.stream.playing.startWith(player.state.playing),
        player.stream.buffering.startWith(player.state.buffering),
        player.initialized.startWith(player.isInitialized),
      ]),
      keys: [player],
      builder: (context, states) => SubAnimationController(
        duration: defaultAnimationDuration,
        keys: [player],
        builder: (context, animationController) => AnimatedBuilder(
          animation: Listenable.merge([frameController]),
          builder: (context, child) {
            final [playing, buffering, initialized] =
                states.data ??
                [
                  player.state.playing,
                  player.state.buffering,
                  player.isInitialized,
                ];

            bool loading = !initialized || buffering;
            bool alwaysVisible = !playing || loading;
            bool shown = alwaysVisible || (frameController?.visible ?? false);
            bool showPlayButton = !playing || (playing && !loading);

            return ScaffoldFrameChild(
              shown: shown,
              child: Material(
                clipBehavior: Clip.antiAlias,
                shape: const CircleBorder(),
                color: Colors.black26,
                child: IconButton(
                  iconSize: size,
                  onPressed: () async {
                    if (player.state.playing) {
                      frameController?.cancel();
                      player.pause();
                    } else {
                      if (post != null) {
                        await requestVideoPlay(context, post!, player);
                      } else {
                        await player.play();
                      }
                      frameController?.hideFrame(
                        duration: const Duration(milliseconds: 500),
                      );
                    }
                  },
                  icon: Center(
                    child: CrossFade(
                      showChild: showPlayButton,
                      duration: const Duration(milliseconds: 100),
                      secondChild: const Center(
                        child: Padding(
                          padding: EdgeInsets.all(8),
                          child: HexagonalLoadingIndicator(),
                        ),
                      ),
                      child: SubValue<StreamSubscription<bool>>(
                        create: () {
                          if (player.state.playing) {
                            animationController.forward();
                          } else {
                            animationController.reverse();
                          }
                          return player.stream.playing.listen((event) {
                            if (event) {
                              animationController.forward();
                            } else {
                              animationController.reverse();
                            }
                          });
                        },
                        keys: [player, animationController],
                        dispose: (value) => value.cancel(),
                        builder: (context, _) => AnimatedBuilder(
                          animation: animationController,
                          builder: (context, child) => AnimatedIcon(
                            icon: AnimatedIcons.play_pause,
                            progress: animationController,
                            size: size,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class VideoBar extends StatefulWidget {
  const VideoBar({super.key, required this.player, this.post});

  final VideoPlayer player;

  /// The post being played, when known. Enables the quality switch
  /// (Lux1547 v3).
  final Post? post;

  @override
  State<VideoBar> createState() => _VideoBarState();
}

class _VideoBarState extends State<VideoBar> {
  bool playing = false;
  bool seeking = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  Duration buffer = Duration.zero;

  List<StreamSubscription> subscriptions = [];

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(covariant VideoBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player == widget.player) return;
    for (final s in subscriptions) {
      s.cancel();
    }
    subscriptions.clear();
    _subscribe();
  }

  void _subscribe() {
    playing = widget.player.state.playing;
    position = widget.player.state.position;
    duration = widget.player.state.duration;
    buffer = widget.player.state.buffer;
    subscriptions.addAll([
      widget.player.stream.playing.listen((event) {
        setState(() {
          playing = event;
        });
      }),
      widget.player.stream.completed.listen((event) {
        setState(() {
          position = Duration.zero;
        });
      }),
      widget.player.stream.position.listen((event) {
        setState(() {
          if (!seeking) position = event;
        });
      }),
      widget.player.stream.duration.listen((event) {
        setState(() {
          duration = event;
        });
      }),
      widget.player.stream.buffer.listen((event) {
        setState(() {
          buffer = event;
        });
      }),
    ]);
  }

  @override
  void dispose() {
    for (final s in subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ScaffoldFrameChild(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const VideoServiceVolumeControl(),
                  if (widget.post != null) ...[
                    const SizedBox(width: 4),
                    VideoQualityButton(post: widget.post!),
                  ],
                  const SizedBox(width: 4),
                  Text(videoTime(position)),
                  Flexible(
                    child: Slider(
                      max: duration.inMilliseconds.toDouble(),
                      value: position.inMilliseconds.toDouble().clamp(
                        0.0,
                        duration.inMilliseconds.toDouble(),
                      ),
                      secondaryTrackValue: buffer.inMilliseconds
                          .toDouble()
                          .clamp(0.0, duration.inMilliseconds.toDouble()),
                      onChangeStart: (e) {
                        seeking = true;
                        ScaffoldFrame.maybeOf(
                          context,
                        )?.toggleFrame(shown: true);
                      },
                      onChanged: position.inMilliseconds > 0
                          ? (e) {
                              setState(() {
                                position = Duration(milliseconds: e ~/ 1);
                              });
                            }
                          : null,
                      onChangeEnd: (e) {
                        seeking = false;
                        widget.player.seek(Duration(milliseconds: e ~/ 1));
                        ScaffoldFrame.maybeOf(
                          context,
                        )?.toggleFrame(shown: false);
                      },
                    ),
                  ),
                  Text(videoTime(duration)),
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: Navigator.of(context).maybePop,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.fullscreen_exit,
                        size: 24,
                        color: Theme.of(context).iconTheme.color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const Duration videoSeekStep = Duration(seconds: 10);

Duration videoSeekTarget({
  required Duration position,
  required Duration duration,
  required Duration offset,
}) {
  final target = position + offset;
  if (target < Duration.zero) return Duration.zero;
  if (duration > Duration.zero && target > duration) return duration;
  return target;
}

String videoTime(Duration duration) {
  final String minutes = duration.inMinutes
      .remainder(60)
      .toString()
      .padLeft(2, '0');
  final String seconds = duration.inSeconds
      .remainder(60)
      .toString()
      .padLeft(2, '0');
  if (duration.inHours > 0) return '${duration.inHours}:$minutes:$seconds';
  return '$minutes:$seconds';
}

class VideoGesture extends StatefulWidget {
  const VideoGesture({super.key, required this.forward, required this.player});

  final bool forward;
  final VideoPlayer player;

  @override
  State<VideoGesture> createState() => _VideoGestureState();
}

class _VideoGestureState extends State<VideoGesture>
    with SingleTickerProviderStateMixin {
  late AnimationController animationController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );
  late final Animation<double> fadeAnimation = CurvedAnimation(
    parent: animationController,
    curve: Curves.easeInOut,
  );
  int combo = 0;
  Timer? comboReset;

  @override
  void dispose() {
    comboReset?.cancel();
    animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTap: () async {
        Duration current = widget.player.state.position;
        Duration target = videoSeekTarget(
          position: current,
          duration: widget.player.state.duration,
          offset: widget.forward ? videoSeekStep : -videoSeekStep,
        );
        if (target == current) return;

        setState(() {
          combo++;
        });

        widget.player.seek(target);
        comboReset?.cancel();
        comboReset = Timer(
          const Duration(milliseconds: 900),
          () => setState(() => combo = 0),
        );
        await animationController.forward();
        await animationController.reverse();
      },
      child: FadeTransition(
        opacity: fadeAnimation,
        child: Stack(
          children: [
            IconMessage(
              icon: Icon(
                widget.forward ? Icons.fast_forward : Icons.fast_rewind,
                color: Colors.white,
              ),
              title: Text(
                '${videoSeekStep.inSeconds * combo} seconds',
                style: const TextStyle(color: Colors.white),
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                double size = constraints.maxHeight * 2;
                return AnimatedBuilder(
                  animation: fadeAnimation,
                  builder: (context, child) => Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        right: widget.forward
                            ? null
                            : constraints.maxWidth * 0.2,
                        left: widget.forward
                            ? constraints.maxWidth * 0.2
                            : null,
                        child: Container(
                          width: size,
                          height: size,
                          decoration: BoxDecoration(
                            color: Theme.of(context).splashColor,
                            borderRadius: widget.forward
                                ? BorderRadius.only(
                                    topLeft: Radius.circular(size),
                                    bottomLeft: Radius.circular(size),
                                  )
                                : BorderRadius.only(
                                    topRight: Radius.circular(size),
                                    bottomRight: Radius.circular(size),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class VideoGestures extends StatelessWidget {
  const VideoGestures({super.key, required this.player, required this.child});

  final Widget child;
  final VideoPlayer player;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        alignment: Alignment.center,
        children: [
          child,
          Positioned.fill(
            child: Row(
              children: [
                Expanded(child: VideoGesture(forward: false, player: player)),
                SizedBox(width: constraints.maxWidth * 0.1),
                Expanded(child: VideoGesture(forward: true, player: player)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class PostVideoRoute extends StatefulWidget {
  const PostVideoRoute({
    super.key,
    required this.child,
    required this.post,
    this.stopOnDispose = true,
  });

  final Widget child;
  final Post post;
  final bool stopOnDispose;

  static PostVideoRouteState of(BuildContext context) =>
      context.findAncestorStateOfType<PostVideoRouteState>()!;

  static PostVideoRouteState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<PostVideoRouteState>();

  @override
  State<PostVideoRoute> createState() => PostVideoRouteState();
}

class PostVideoRouteState extends State<PostVideoRoute> {
  VideoPlayer? player;
  VideoService? _videos;
  bool _wasPlaying = false;
  bool _keepPlaying = false;

  void keepPlaying() => _keepPlaying = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lease();
  }

  @override
  void didUpdateWidget(covariant PostVideoRoute oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post != widget.post) _lease();
  }

  void _lease() {
    VideoPlayer? next = widget.post.getVideo(context);
    if (next == player) return;
    if (player case VideoPlayer previous) {
      if (!_keepPlaying) previous.pause();
      _keepPlaying = false;
      _videos?.release(previous);
    }
    player = next;
    _wasPlaying = false;
    if (next != null) {
      _videos = context.read<VideoService>();
      _videos!.acquire(next);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && player == next) _wasPlaying = next.state.playing;
      });
    }
  }

  @override
  void dispose() {
    // The lease outlives this state by a frame, so that pausing cannot land
    // on a player that has already been recycled for another video.
    if (player case VideoPlayer held) {
      bool stop = widget.stopOnDispose && !_wasPlaying;
      VideoService? videos = _videos;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        videos?.release(held);
        if (stop || !held.isLeased) held.pause();
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: ValueKey(widget.post.id), child: widget.child);
}

class PostVideoWidget extends StatelessWidget {
  const PostVideoWidget({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    VideoPlayer? player = post.getVideo(context);

    Widget placeholder() {
      return PostImageWidget(
        post: post,
        size: PostImageSize.sample,
        fit: BoxFit.cover,
        showProgress: false,
        lowResCacheSize: context.watch<ImageCacheSize?>()?.size,
      );
    }

    if (player == null) return placeholder();

    return SubStream<bool>(
      create: () => player.initialized,
      keys: [player],
      builder: (context, snapshot) {
        bool initialized = snapshot.data ?? player.isInitialized;
        if (!initialized) return placeholder();
        return AspectRatio(
          aspectRatio: post.aspectRatio,
          child: Video(
            controller: player.controller,
            fill: Colors.transparent,
            controls: null,
          ),
        );
      },
    );
  }
}
