import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'core.dart';
import 'errors.dart';
import 'glass.dart';
import 'picker.dart';

/// Full-screen landscape player (libmpv underneath, like the desktop app)
/// with its own glass controls and gestures.
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.anime,
    required this.catalog,
    required this.title,
    required this.episodes,
    required this.index,
    required this.first,
    this.startAt = 0,
    this.locals = const {},
  });

  final Anime anime; // the source title (history key)
  final Anime catalog; // the catalog title (library key)
  final String title;
  final List<Episode> episodes;
  final int index;
  final Play first;
  final double startAt;
  final Map<String, Local> locals;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

enum _Hud { none, seek, brightness, volume, speed }

class _PlayerPageState extends State<PlayerPage> with TickerProviderStateMixin {
  late final Player _player = Player(configuration: const PlayerConfiguration(bufferSize: 64 * 1024 * 1024));
  late final VideoController _video = VideoController(_player);
  final _subs = <StreamSubscription<dynamic>>[];

  late int _index = widget.index;
  late Play _play = widget.first;
  Settings _settings = Settings({});

  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  Duration _buf = Duration.zero;
  bool _playing = false;
  bool _buffering = true;
  double _rate = 1;
  BoxFit _fit = BoxFit.contain;
  SubtitleTrack _sub = SubtitleTrack.no();
  double _subDelay = 0; // seconds; + shows subtitles later

  bool _controls = true;
  bool _locked = false;
  Timer? _hide;

  // double-tap seeking accumulates while you keep tapping one side
  int _seekSide = 0;
  int _seekAcc = 0;
  Timer? _seekTimer;
  Offset _tapAt = Offset.zero;
  late final AnimationController _ripple = AnimationController(vsync: this, duration: const Duration(milliseconds: 550));

  // drags
  _Hud _hud = _Hud.none;
  double _hudValue = 0;
  Duration? _scrubTo;
  double _dragStartX = 0;
  bool _boosted = false;

  // resume / next
  bool _resumeShown = false;
  Timer? _resumeTimer;
  bool _introSkipped = false;
  int _countdown = 0;
  Timer? _countTimer;
  bool _loadingNext = false;
  bool _ending = false;

  // progress
  Timer? _report;
  DateTime _lastReport = DateTime.now();
  double _watchedSecs = 0;

  Episode get _ep => widget.episodes[_index];
  bool get _hasNext => _index + 1 < widget.episodes.length;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _subs.addAll([
      _player.stream.position.listen((p) {
        if (_scrubTo == null) setState(() => _pos = p);
        _onTick(p);
      }),
      _player.stream.duration.listen((d) => setState(() => _dur = d)),
      _player.stream.buffer.listen((b) => setState(() => _buf = b)),
      _player.stream.playing.listen((v) {
        setState(() => _playing = v);
        if (!v) _sendProgress();
      }),
      _player.stream.buffering.listen((v) => setState(() => _buffering = v)),
      _player.stream.rate.listen((r) => setState(() => _rate = r)),
      _player.stream.completed.listen((done) {
        if (done) _onEnded();
      }),
      _player.stream.error.listen((e) {
        if (mounted && e.isNotEmpty) toast(context, 'Oynatma hatası: $e');
      }),
    ]);
    _report = Timer.periodic(const Duration(seconds: 15), (_) => _sendProgress());
    Core.instance.settings().then((s) {
      if (mounted) setState(() => _settings = s);
    }).catchError((Object _) {});
    _open(_play, widget.startAt);
    _armHide();
  }

  @override
  void dispose() {
    _sendProgress();
    for (final s in _subs) {
      s.cancel();
    }
    _hide?.cancel();
    _seekTimer?.cancel();
    _resumeTimer?.cancel();
    _countTimer?.cancel();
    _report?.cancel();
    _ripple.dispose();
    _player.dispose();
    Native.setBrightness(-1);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  // ---- playback ----

  Future<void> _open(Play p, double startAt) async {
    _introSkipped = false;
    _ending = false;
    _countdown = 0;
    _countTimer?.cancel();
    setState(() {
      _pos = Duration.zero;
      _dur = Duration.zero;
      _buffering = true;
    });
    await _player.open(Media(p.url, httpHeaders: p.headers));
    if (p.subtitles.isNotEmpty) {
      final s = p.subtitles.firstWhere(
        (s) => s.label.toLowerCase().contains('türk') || s.label.toLowerCase() == 'tr' || s.label.toLowerCase().contains('turk'),
        orElse: () => p.subtitles.first,
      );
      _setSub(SubtitleTrack.uri(s.url, title: s.label));
    }
    if (startAt > 5) {
      // wait until the length is known, then jump
      final d = await _player.stream.duration
          .firstWhere((d) => d > Duration.zero)
          .timeout(const Duration(seconds: 20), onTimeout: () => Duration.zero);
      if (!mounted || d == Duration.zero) return;
      await _player.seek(Duration(milliseconds: (startAt * 1000).round()));
      setState(() => _resumeShown = true);
      _resumeTimer?.cancel();
      _resumeTimer = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _resumeShown = false);
      });
    }
  }

  Future<void> _setSubDelay(double v) async {
    _subDelay = (v * 10).round() / 10;
    final pl = _player.platform;
    if (pl is NativePlayer) await pl.setProperty('sub-delay', _subDelay.toStringAsFixed(2));
    if (mounted) setState(() {});
  }

  void _setSub(SubtitleTrack t) {
    _player.setSubtitleTrack(t);
    setState(() => _sub = t);
  }

  void _onTick(Duration p) {
    if (_playing) {
      final now = DateTime.now();
      final d = now.difference(_lastReport).inMilliseconds / 1000;
      if (d > 0 && d < 2) _watchedSecs += d * _rate;
      _lastReport = now;
    } else {
      _lastReport = DateTime.now();
    }
    // known opening: skip it by itself when asked to
    final intro = _play.intro;
    if (_settings.skipIntro && intro.valid && !_introSkipped) {
      final s = p.inMilliseconds / 1000;
      if (s >= intro.start && s < intro.end - 1) {
        _introSkipped = true;
        _player.seek(Duration(milliseconds: (intro.end * 1000).round()));
        if (mounted) toast(context, 'Giriş atlandı');
      }
    }
  }

  void _sendProgress() {
    if (_dur.inSeconds <= 0) return;
    final w = _watchedSecs;
    _watchedSecs = 0;
    Core.instance.progress(widget.anime, widget.catalog, _ep, _pos.inMilliseconds / 1000, _dur.inMilliseconds / 1000, w,
        fansub: _play.offline ? '' : _play.fansub);
  }

  void _onEnded() {
    if (_ending) return;
    _ending = true;
    _sendProgress();
    if (_hasNext && _settings.autoNext) {
      setState(() => _countdown = 6);
      _countTimer?.cancel();
      _countTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return t.cancel();
        if (_countdown <= 1) {
          t.cancel();
          setState(() => _countdown = 0);
          _goTo(_index + 1);
        } else {
          setState(() => _countdown--);
        }
      });
    } else {
      setState(() => _controls = true);
    }
  }

  Future<void> _goTo(int i) async {
    if (i < 0 || i >= widget.episodes.length || _loadingNext) return;
    _sendProgress();
    _countTimer?.cancel();
    setState(() {
      _loadingNext = true;
      _countdown = 0;
    });
    try {
      final ep = widget.episodes[i];
      final loc = widget.locals[ep.key];
      final p = loc != null ? Play.local(loc) : await Core.instance.play(widget.anime, ep, fansub: _play.fansub);
      if (!mounted) return;
      setState(() {
        _index = i;
        _play = p;
      });
      await _open(p, 0);
    } catch (e) {
      if (mounted) toast(context, 'Bölüm açılamadı: $e');
    } finally {
      if (mounted) setState(() => _loadingNext = false);
    }
  }

  void _seekBy(int secs) {
    final to = _pos + Duration(seconds: secs);
    final clamped = to < Duration.zero ? Duration.zero : (_dur > Duration.zero && to > _dur ? _dur : to);
    _player.seek(clamped);
    setState(() => _pos = clamped);
  }

  /// Another fansub / server / quality for this episode, from the same second.
  Future<void> _changeSource() async {
    _hide?.cancel();
    final at = _pos.inMilliseconds / 1000;
    final r = await pickSource(context, widget.anime, _ep, current: _play.fansub);
    if (r == null || !mounted) {
      _armHide();
      return;
    }
    setState(() => _play = r.play);
    await _open(r.play, at);
    _armHide();
  }

  // ---- controls visibility ----

  void _armHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 3600), () {
      if (mounted && _playing && _scrubTo == null) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls) _armHide();
  }

  void _poke() {
    if (!_controls) setState(() => _controls = true);
    _armHide();
  }

  // ---- gestures ----

  void _doubleTap(double width) {
    if (_locked) return;
    final x = _tapAt.dx;
    if (x > width * 0.38 && x < width * 0.62) {
      _player.playOrPause();
      HapticFeedback.lightImpact();
      return;
    }
    _seekStep(x < width / 2 ? -1 : 1);
  }

  void _seekStep(int side) {
    HapticFeedback.selectionClick();
    if (_seekSide != side) _seekAcc = 0;
    _seekSide = side;
    _seekAcc += 10;
    _seekBy(10 * side);
    _ripple.forward(from: 0);
    _seekTimer?.cancel();
    _seekTimer = Timer(const Duration(milliseconds: 750), () {
      if (mounted) {
        setState(() {
          _seekSide = 0;
          _seekAcc = 0;
        });
      }
    });
    setState(() {});
  }

  void _singleTap(double width) {
    if (_locked) {
      _poke();
      return;
    }
    // while a double-tap seek is running, single taps keep adding
    if (_seekSide != 0) {
      final side = _tapAt.dx < width / 2 ? -1 : 1;
      if (side == _seekSide) {
        _seekStep(side);
        return;
      }
    }
    _toggleControls();
  }

  Future<void> _vStart(DragStartDetails d, double width) async {
    if (_locked) return;
    _dragStartX = d.localPosition.dx;
    if (_dragStartX < width / 2) {
      _hud = _Hud.brightness;
      _hudValue = await Native.brightness();
    } else {
      _hud = _Hud.volume;
      _hudValue = await Native.volume();
    }
    if (mounted) setState(() {});
  }

  void _vUpdate(DragUpdateDetails d, double height) {
    if (_locked || (_hud != _Hud.brightness && _hud != _Hud.volume)) return;
    _hudValue = (_hudValue - d.delta.dy / (height * 0.75)).clamp(0.0, 1.0);
    if (_hud == _Hud.brightness) {
      Native.setBrightness(math.max(0.01, _hudValue));
    } else {
      Native.setVolume(_hudValue);
    }
    setState(() {});
  }

  void _vEnd() {
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted && (_hud == _Hud.brightness || _hud == _Hud.volume)) setState(() => _hud = _Hud.none);
    });
  }

  void _hStart(DragStartDetails d) {
    if (_locked || _dur == Duration.zero) return;
    _dragStartX = d.localPosition.dx;
    setState(() {
      _hud = _Hud.seek;
      _scrubTo = _pos;
    });
  }

  void _hUpdate(DragUpdateDetails d, double width) {
    if (_scrubTo == null) return;
    // a full swipe across the screen moves ~2 minutes (more for long films)
    final span = math.max(120, _dur.inSeconds / 12);
    final delta = (d.localPosition.dx - _dragStartX) / width * span;
    var to = _pos + Duration(milliseconds: (delta * 1000).round());
    if (to < Duration.zero) to = Duration.zero;
    if (to > _dur) to = _dur;
    setState(() => _scrubTo = to);
  }

  void _hEnd() {
    final to = _scrubTo;
    if (to != null) {
      _player.seek(to);
      _pos = to;
    }
    setState(() {
      _scrubTo = null;
      _hud = _Hud.none;
    });
    _armHide();
  }

  void _boost(bool on) {
    if (_locked) return;
    if (on) {
      _boosted = true;
      HapticFeedback.mediumImpact();
      _player.setRate(2);
      setState(() => _hud = _Hud.speed);
    } else if (_boosted) {
      _boosted = false;
      _player.setRate(1);
      setState(() => _hud = _Hud.none);
    }
  }

  // ---- sheets ----

  Future<void> _saveSettings(Settings s) async {
    setState(() => _settings = s);
    try {
      await Core.instance.saveSettings(s);
    } catch (e, st) {
      ErrorLog.instance.report(e, stack: st, where: 'Oynatıcı');
    }
  }

  void _settingsSheet() {
    _hide?.cancel();
    showGlassSheet(
      context,
      (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void upd(VoidCallback f) {
            f();
            setSheet(() {});
          }

          final audio = _player.state.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _sheetLabel('Oynatma hızı'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final r in [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
                  Pill('${r == r.roundToDouble() ? r.toInt() : r}×',
                      selected: (_rate - r).abs() < 0.01, onTap: () => upd(() => _player.setRate(r))),
              ]),
              _sheetLabel('Görüntü'),
              Wrap(spacing: 8, children: [
                for (final f in [(BoxFit.contain, 'Sığdır'), (BoxFit.cover, 'Doldur'), (BoxFit.fill, 'Uzat')])
                  Pill(f.$2, selected: _fit == f.$1, onTap: () => upd(() => setState(() => _fit = f.$1))),
              ]),
              _sheetLabel('Altyazı boyutu'),
              Wrap(spacing: 8, children: [
                for (final s in [(0.8, 'Küçük'), (1.0, 'Normal'), (1.25, 'Büyük'), (1.5, 'Çok büyük')])
                  Pill(s.$2,
                      selected: (_settings.subScale - s.$1).abs() < 0.01,
                      onTap: () => upd(() => _saveSettings(_settings.copy('subScale', s.$1)))),
              ]),
              _sheetLabel('Altyazı zamanlaması  ·  ${_subDelay >= 0 ? '+' : ''}${_subDelay.toStringAsFixed(1)} sn'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                Pill('−0,5', onTap: () => upd(() => _setSubDelay(_subDelay - 0.5))),
                Pill('−0,1', onTap: () => upd(() => _setSubDelay(_subDelay - 0.1))),
                Pill('Sıfırla', selected: _subDelay == 0, onTap: () => upd(() => _setSubDelay(0))),
                Pill('+0,1', onTap: () => upd(() => _setSubDelay(_subDelay + 0.1))),
                Pill('+0,5', onTap: () => upd(() => _setSubDelay(_subDelay + 0.5))),
              ]),
              if (audio.length > 1) ...[
                _sheetLabel('Ses'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final t in audio)
                    Pill(t.title ?? t.language ?? 'Ses ${t.id}',
                        selected: _player.state.track.audio.id == t.id, onTap: () => upd(() => _player.setAudioTrack(t))),
                ]),
              ],
              _sheetLabel('Otomatik'),
              _switchRow('Sonraki bölüme geç', _settings.autoNext, (v) => upd(() => _saveSettings(_settings.copy('autoNext', v)))),
              _switchRow('Girişi kendiliğinden atla', _settings.skipIntro, (v) => upd(() => _saveSettings(_settings.copy('skipIntro', v)))),
            ]),
          );
        },
      ),
    ).whenComplete(_armHide);
  }

  Widget _sheetLabel(String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 10, left: 4),
        child: Text(t, style: const TextStyle(color: Tokens.faint, fontWeight: FontWeight.w600, fontSize: 13)),
      );

  Widget _switchRow(String label, bool v, ValueChanged<bool> onChanged) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(color: Tokens.ink, fontSize: 15))),
          Switch.adaptive(value: v, onChanged: onChanged, activeTrackColor: Tokens.accent),
        ]),
      );

  void _subtitleSheet() {
    _hide?.cancel();
    final embedded =
        _player.state.tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no' && !t.id.contains('/') && !t.id.contains(':')).toList();
    showGlassSheet(
      context,
      (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.only(top: 10, bottom: 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SheetRow(
            label: 'Kapalı',
            icon: Icons.subtitles_off_outlined,
            selected: _sub.id == 'no',
            onTap: () {
              Navigator.pop(ctx);
              _setSub(SubtitleTrack.no());
            },
          ),
          for (final s in _play.subtitles)
            SheetRow(
              label: s.label.isEmpty ? 'Altyazı' : s.label,
              icon: Icons.subtitles_outlined,
              selected: _sub.id == s.url,
              onTap: () {
                Navigator.pop(ctx);
                _setSub(SubtitleTrack.uri(s.url, title: s.label));
              },
            ),
          for (final t in embedded)
            SheetRow(
              label: t.title ?? t.language ?? 'Gömülü ${t.id}',
              icon: Icons.closed_caption_outlined,
              selected: _sub.id == t.id,
              onTap: () {
                Navigator.pop(ctx);
                _setSub(t);
              },
            ),
        ]),
      ),
    ).whenComplete(_armHide);
  }

  void _episodesSheet() {
    _hide?.cancel();
    showGlassSheet(
      context,
      (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.8,
        child: ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 10),
          itemCount: widget.episodes.length,
          itemBuilder: (_, i) {
            final e = widget.episodes[i];
            return SheetRow(
              label: '${e.label}. ${e.title.isNotEmpty ? e.title : 'bölüm'}',
              icon: widget.locals[e.key] != null ? Icons.offline_pin_rounded : Icons.play_circle_outline_rounded,
              selected: i == _index,
              onTap: () {
                Navigator.pop(ctx);
                if (i != _index) _goTo(i);
              },
            );
          },
        ),
      ),
    ).whenComplete(_armHide);
  }

  // ---- build ----

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final subStyle = TextStyle(
      fontSize: 30 * _settings.subScale,
      height: 1.35,
      color: Colors.white,
      fontWeight: FontWeight.w600,
      shadows: const [
        Shadow(color: Colors.black, blurRadius: 6),
        Shadow(color: Colors.black, blurRadius: 2, offset: Offset(1, 1)),
      ],
    );
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(
          child: Video(
            controller: _video,
            controls: NoVideoControls,
            fit: _fit,
            subtitleViewConfiguration: SubtitleViewConfiguration(
              style: subStyle,
              padding: EdgeInsets.fromLTRB(24, 0, 24, _controls ? 96 : 28),
            ),
          ),
        ),
        // gestures
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _tapAt = d.localPosition,
            onTap: () => _singleTap(size.width),
            onDoubleTapDown: (d) => _tapAt = d.localPosition,
            onDoubleTap: () => _doubleTap(size.width),
            onLongPressStart: (_) => _boost(true),
            onLongPressEnd: (_) => _boost(false),
            onVerticalDragStart: (d) => _vStart(d, size.width),
            onVerticalDragUpdate: (d) => _vUpdate(d, size.height),
            onVerticalDragEnd: (_) => _vEnd(),
            onHorizontalDragStart: _hStart,
            onHorizontalDragUpdate: (d) => _hUpdate(d, size.width),
            onHorizontalDragEnd: (_) => _hEnd(),
          ),
        ),
        if (_seekSide != 0) _seekRipple(size),
        if (_buffering && _scrubTo == null) const Center(child: IgnorePointer(child: Spinner(size: 26))),
        _hudView(),
        _controlsView(size),
        _sideCards(),
      ]),
    );
  }

  Widget _seekRipple(Size size) {
    final left = _seekSide < 0;
    return Positioned(
      top: 0,
      bottom: 0,
      left: left ? 0 : null,
      right: left ? null : 0,
      width: size.width * 0.42,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _ripple,
          builder: (_, __) {
            final t = Curves.easeOut.transform(_ripple.value);
            return ClipPath(
              clipper: _ArcClipper(left),
              child: Stack(alignment: Alignment.center, children: [
                Container(color: Colors.white.withValues(alpha: 0.08)),
                // the wave spreading from where you tapped
                Positioned(
                  left: (left ? _tapAt.dx : _tapAt.dx - size.width * 0.58) - 150 * t,
                  top: _tapAt.dy - 150 * t,
                  child: Container(
                    width: 300 * t,
                    height: 300 * t,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.18 * (1 - t))),
                  ),
                ),
                Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 0; i < 3; i++)
                      Opacity(
                        opacity: (((_ripple.value * 3) - (left ? 2 - i : i)).clamp(0.0, 1.0) * 0.8 + 0.2),
                        child: Icon(left ? Icons.arrow_left_rounded : Icons.arrow_right_rounded, size: 30, color: Colors.white),
                      ),
                  ]),
                  Text('$_seekAcc saniye', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                ]),
              ]),
            );
          },
        ),
      ),
    );
  }

  Widget _hudView() {
    Widget? child;
    switch (_hud) {
      case _Hud.none:
        break;
      case _Hud.seek:
        final to = _scrubTo ?? _pos;
        final diff = to - _pos;
        child = Column(mainAxisSize: MainAxisSize.min, children: [
          Text(fmtDuration(to), style: const TextStyle(color: Tokens.ink, fontSize: 28, fontWeight: FontWeight.w800)),
          Text('${diff.isNegative ? '−' : '+'}${fmtDuration(diff.abs())}  /  ${fmtDuration(_dur)}',
              style: const TextStyle(color: Tokens.sub, fontSize: 13)),
        ]);
      case _Hud.brightness:
      case _Hud.volume:
        final b = _hud == _Hud.brightness;
        child = SizedBox(
          width: 190,
          child: Row(children: [
            Icon(b ? Icons.light_mode_rounded : (_hudValue == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded),
                color: Tokens.ink, size: 20),
            const SizedBox(width: 12),
            Expanded(child: Bar(value: _hudValue, height: 5, color: Tokens.ink)),
            const SizedBox(width: 10),
            SizedBox(
                width: 34,
                child: Text('${(_hudValue * 100).round()}', style: const TextStyle(color: Tokens.ink, fontWeight: FontWeight.w700))),
          ]),
        );
      case _Hud.speed:
        child = const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.fast_forward_rounded, color: Tokens.ink, size: 20),
          SizedBox(width: 8),
          Text('2× hız', style: TextStyle(color: Tokens.ink, fontWeight: FontWeight.w700)),
        ]);
    }
    return Positioned(
      top: 28,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            transitionBuilder: (c, a) =>
                FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(a), child: c)),
            child: child == null
                ? const SizedBox.shrink()
                : Glass(
                    frost: true,
                    key: ValueKey(_hud),
                    radius: 100,
                    tint: 0.1,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    child: child,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _controlsView(Size size) {
    final show = _controls && _hud != _Hud.seek;
    final pad = MediaQuery.paddingOf(context);
    if (_locked) {
      return Positioned(
        left: pad.left + 24,
        top: 0,
        bottom: 0,
        child: Center(
          child: AnimatedOpacity(
            opacity: show ? 1 : 0,
            duration: const Duration(milliseconds: 250),
            child: IgnorePointer(
              ignoring: !show,
              child: GlassIcon(Icons.lock_rounded, size: 22, pad: 14, onTap: () {
                setState(() => _locked = false);
                _armHide();
              }),
            ),
          ),
        ),
      );
    }
    final ep = _ep;
    final introLive =
        _play.intro.valid && _pos.inMilliseconds / 1000 >= _play.intro.start && _pos.inMilliseconds / 1000 < _play.intro.end - 2;
    final guessIntro = !_play.intro.valid && _dur.inMinutes >= 15 && _pos.inSeconds > 5 && _pos.inSeconds < 240;
    return Positioned.fill(
      child: IgnorePointer(
        ignoring: !show,
        child: AnimatedOpacity(
          opacity: show ? 1 : 0,
          duration: const Duration(milliseconds: 260),
          curve: Tokens.ease,
          child: Stack(children: [
            // scrims
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xA6000000), Color(0x00000000), Color(0x00000000), Color(0xB3000000)],
                      stops: [0, 0.28, 0.62, 1],
                    ),
                  ),
                ),
              ),
            ),
            // top bar
            Positioned(
              top: 14,
              left: pad.left + 16,
              right: pad.right + 16,
              child: Row(children: [
                GlassIcon(Icons.arrow_back_ios_new_rounded, size: 18, onTap: () => Navigator.of(context).maybePop()),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Tokens.ink, fontWeight: FontWeight.w700, fontSize: 16)),
                    Text(
                      [
                        '${ep.season > 1 ? '${ep.season}. sezon · ' : ''}${ep.label}. bölüm',
                        if (ep.title.isNotEmpty) ep.title,
                        if (_play.quality.isNotEmpty) _play.quality,
                        if (_play.fansub.isNotEmpty) _play.fansub,
                      ].join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Tokens.sub, fontSize: 12.5),
                    ),
                  ]),
                ),
                if (!_play.offline) ...[
                  GlassIcon(Icons.dns_rounded, onTap: _changeSource),
                  const SizedBox(width: 8),
                ],
                GlassIcon(Icons.format_list_bulleted_rounded, onTap: _episodesSheet),
                const SizedBox(width: 8),
                GlassIcon(_sub.id == 'no' ? Icons.subtitles_off_outlined : Icons.subtitles_rounded, onTap: _subtitleSheet),
                const SizedBox(width: 8),
                GlassIcon(Icons.tune_rounded, onTap: _settingsSheet),
                const SizedBox(width: 8),
                GlassIcon(Icons.lock_open_rounded, onTap: () {
                  HapticFeedback.mediumImpact();
                  setState(() => _locked = true);
                  _armHide();
                }),
              ]),
            ),
            // centre
            Center(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                GlassIcon(Icons.replay_10_rounded, size: 28, pad: 14, onTap: () {
                  _seekBy(-10);
                  _armHide();
                }),
                const SizedBox(width: 36),
                Pressable(
                  scale: 0.88,
                  onTap: () {
                    _player.playOrPause();
                    _armHide();
                  },
                  child: Glass(
                    frost: true,
                    radius: 100,
                    tint: 0.12,
                    padding: const EdgeInsets.all(18),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                      child: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          key: ValueKey(_playing), size: 44, color: Tokens.ink),
                    ),
                  ),
                ),
                const SizedBox(width: 36),
                GlassIcon(Icons.forward_10_rounded, size: 28, pad: 14, onTap: () {
                  _seekBy(10);
                  _armHide();
                }),
              ]),
            ),
            // bottom
            Positioned(
              left: pad.left + 22,
              right: pad.right + 22,
              bottom: 14,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  if (introLive || guessIntro)
                    Pill(introLive ? 'Girişi atla' : '+85 sn', icon: Icons.fast_forward_rounded, onTap: () {
                      if (introLive) {
                        _player.seek(Duration(milliseconds: (_play.intro.end * 1000).round()));
                      } else {
                        _seekBy(85);
                      }
                      _armHide();
                    }),
                  const Spacer(),
                  if (_rate != 1) ...[Pill('${_rate}×', icon: Icons.speed_rounded), const SizedBox(width: 8)],
                  if (_play.offline) ...[
                    const Pill('İnternetsiz', icon: Icons.offline_pin_rounded, color: Tokens.good),
                    const SizedBox(width: 8)
                  ],
                  if (_hasNext)
                    Pill(_loadingNext ? 'Hazırlanıyor…' : 'Sonraki bölüm',
                        icon: Icons.skip_next_rounded, onTap: _loadingNext ? null : () => _goTo(_index + 1)),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Text(fmtDuration(_scrubTo ?? _pos),
                      style: const TextStyle(color: Tokens.ink, fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _SeekBar(
                      pos: _scrubTo ?? _pos,
                      dur: _dur,
                      buf: _buf,
                      intro: _play.intro,
                      onScrub: (d) {
                        _hide?.cancel();
                        setState(() => _scrubTo = d);
                      },
                      onDone: (d) {
                        _player.seek(d);
                        setState(() {
                          _pos = d;
                          _scrubTo = null;
                        });
                        _armHide();
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text('-${fmtDuration(_dur - (_scrubTo ?? _pos) < Duration.zero ? Duration.zero : _dur - (_scrubTo ?? _pos))}',
                      style: const TextStyle(color: Tokens.sub, fontSize: 12.5)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  /// Floating cards that do not hide with the controls.
  Widget _sideCards() {
    final pad = MediaQuery.paddingOf(context);
    Widget? card;
    if (_countdown > 0 && _hasNext) {
      final n = widget.episodes[_index + 1];
      card = Glass(
        frost: true,
        key: const ValueKey('next'),
        radius: 22,
        tint: 0.12,
        padding: const EdgeInsets.all(14),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Ring(
              value: 1 - (_countdown - 1) / 6,
              size: 38,
              child: Text('$_countdown', style: const TextStyle(color: Tokens.ink, fontWeight: FontWeight.w800))),
          const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const Text('Sıradaki', style: TextStyle(color: Tokens.faint, fontSize: 12)),
            Text('${n.label}. bölüm', style: const TextStyle(color: Tokens.ink, fontWeight: FontWeight.w700, fontSize: 15)),
          ]),
          const SizedBox(width: 14),
          Pill('Şimdi', selected: true, onTap: () => _goTo(_index + 1)),
          const SizedBox(width: 6),
          Pill('İptal', onTap: () {
            _countTimer?.cancel();
            setState(() => _countdown = 0);
          }),
        ]),
      );
    } else if (_resumeShown) {
      card = Glass(
        frost: true,
        key: const ValueKey('resume'),
        radius: 100,
        tint: 0.12,
        padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('Kaldığın yerden: ${fmtDuration(Duration(milliseconds: (widget.startAt * 1000).round()))}',
              style: const TextStyle(color: Tokens.ink, fontWeight: FontWeight.w600)),
          const SizedBox(width: 10),
          Pill('Baştan', icon: Icons.replay_rounded, onTap: () {
            _player.seek(Duration.zero);
            setState(() => _resumeShown = false);
          }),
        ]),
      );
    }
    return Positioned(
      right: pad.right + 22,
      bottom: 92,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        transitionBuilder: (c, a) => SlideTransition(
          position: Tween(begin: const Offset(0.3, 0), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Tokens.ease)),
          child: FadeTransition(opacity: a, child: c),
        ),
        child: card ?? const SizedBox.shrink(),
      ),
    );
  }
}

/// The time line: buffered part, the opening marked, a thumb that swells
/// while you drag.
class _SeekBar extends StatefulWidget {
  const _SeekBar(
      {required this.pos, required this.dur, required this.buf, required this.intro, required this.onScrub, required this.onDone});
  final Duration pos;
  final Duration dur;
  final Duration buf;
  final Range intro;
  final ValueChanged<Duration> onScrub;
  final ValueChanged<Duration> onDone;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  bool _drag = false;

  Duration _at(double dx, double w) {
    final f = (dx / w).clamp(0.0, 1.0);
    return Duration(milliseconds: (widget.dur.inMilliseconds * f).round());
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final total = widget.dur.inMilliseconds;
      double frac(Duration d) => total <= 0 ? 0 : (d.inMilliseconds / total).clamp(0.0, 1.0);
      final p = frac(widget.pos), b = frac(widget.buf);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (d) {
          setState(() => _drag = true);
          widget.onScrub(_at(d.localPosition.dx, w));
        },
        onHorizontalDragUpdate: (d) => widget.onScrub(_at(d.localPosition.dx, w)),
        onHorizontalDragEnd: (_) {
          setState(() => _drag = false);
          widget.onDone(widget.pos);
        },
        onTapUp: (d) => widget.onDone(_at(d.localPosition.dx, w)),
        child: SizedBox(
          height: 30,
          child: Stack(alignment: Alignment.centerLeft, clipBehavior: Clip.none, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: _drag ? 8 : 5,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(8)),
            ),
            if (widget.intro.valid && total > 0)
              Positioned(
                left: w * (widget.intro.start * 1000 / total).clamp(0.0, 1.0),
                width: w * ((widget.intro.end - widget.intro.start) * 1000 / total).clamp(0.0, 1.0),
                child: Container(height: 5, color: Tokens.warn.withValues(alpha: 0.55)),
              ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: w * b,
              height: _drag ? 8 : 5,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.30), borderRadius: BorderRadius.circular(8)),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: w * p,
              height: _drag ? 8 : 5,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Tokens.accent, Tokens.accent2]),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            Positioned(
              left: w * p - (_drag ? 11 : 7),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: _drag ? 22 : 14,
                height: _drag ? 22 : 14,
                decoration: BoxDecoration(
                  color: Tokens.ink,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: Tokens.accent.withValues(alpha: 0.6), blurRadius: _drag ? 16 : 8)],
                ),
              ),
            ),
          ]),
        ),
      );
    });
  }
}

/// The curved edge of the double-tap area, like an eye-shaped wave.
class _ArcClipper extends CustomClipper<Path> {
  _ArcClipper(this.left);
  final bool left;

  @override
  Path getClip(Size s) {
    final p = Path();
    if (left) {
      p.moveTo(0, 0);
      p.lineTo(s.width * 0.82, 0);
      p.quadraticBezierTo(s.width * 1.08, s.height / 2, s.width * 0.82, s.height);
      p.lineTo(0, s.height);
    } else {
      p.moveTo(s.width, 0);
      p.lineTo(s.width * 0.18, 0);
      p.quadraticBezierTo(-s.width * 0.08, s.height / 2, s.width * 0.18, s.height);
      p.lineTo(s.width, s.height);
    }
    p.close();
    return p;
  }

  @override
  bool shouldReclip(_ArcClipper old) => old.left != left;
}
