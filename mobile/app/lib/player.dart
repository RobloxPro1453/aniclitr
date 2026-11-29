import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'core.dart';
import 'glass.dart';

/// Full-screen landscape player (libmpv underneath, like the desktop app).
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.anime,
    required this.title,
    required this.episodes,
    required this.index,
    required this.first,
  });

  final Anime anime;
  final String title;
  final List<Episode> episodes;
  final int index;
  final Play first;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final Player _player = Player();
  late final VideoController _video = VideoController(_player);
  late int _index = widget.index;
  late Play _play = widget.first;
  bool _loadingNext = false;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _open(_play);
  }

  @override
  void dispose() {
    _player.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  Future<void> _open(Play p) async {
    await _player.open(Media(p.url, httpHeaders: p.headers));
    if (p.subtitles.isNotEmpty) {
      final s = p.subtitles.firstWhere(
        (s) => s.label.toLowerCase().contains('türk') || s.label.toLowerCase() == 'tr',
        orElse: () => p.subtitles.first,
      );
      await _player.setSubtitleTrack(SubtitleTrack.uri(s.url, title: s.label));
    }
  }

  bool get _hasNext => _index + 1 < widget.episodes.length;

  Future<void> _next() async {
    if (!_hasNext || _loadingNext) return;
    setState(() => _loadingNext = true);
    try {
      final p = await Core.instance.play(widget.anime, widget.episodes[_index + 1]);
      if (!mounted) return;
      setState(() {
        _index++;
        _play = p;
      });
      await _open(p);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sonraki bölüm açılamadı: $e')));
      }
    } finally {
      if (mounted) setState(() => _loadingNext = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ep = widget.episodes[_index];
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(
          child: MaterialVideoControlsTheme(
            normal: MaterialVideoControlsThemeData(
              seekBarThumbColor: Tokens.ink,
              seekBarPositionColor: Tokens.accent,
              buttonBarButtonColor: Tokens.ink,
              topButtonBar: [
                MaterialCustomButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_ios_new_rounded),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('${widget.title}  ·  ${ep.label}. bölüm',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Tokens.ink, fontWeight: FontWeight.w600)),
                ),
                if (_play.quality.isNotEmpty || _play.fansub.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text([_play.quality, _play.fansub].where((s) => s.isNotEmpty).join(' · '),
                        style: const TextStyle(color: Tokens.sub, fontSize: 12)),
                  ),
              ],
              bottomButtonBar: [
                const MaterialPlayOrPauseButton(),
                const MaterialPositionIndicator(),
                const Spacer(),
                if (_hasNext)
                  MaterialCustomButton(
                    onPressed: _next,
                    icon: _loadingNext
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.skip_next_rounded),
                  ),
              ],
            ),
            fullscreen: const MaterialVideoControlsThemeData(),
            child: Video(controller: _video, controls: MaterialVideoControls),
          ),
        ),
        if (_loadingNext)
          const Positioned(
            top: 20,
            right: 20,
            child: Glass(
              radius: 100,
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text('Sonraki bölüm hazırlanıyor…', style: TextStyle(color: Tokens.ink, fontSize: 13)),
            ),
          ),
      ]),
    );
  }
}
