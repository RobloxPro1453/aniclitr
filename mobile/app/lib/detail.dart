import 'dart:ui';

import 'package:flutter/material.dart';

import 'core.dart';
import 'glass.dart';
import 'player.dart';

const _sourceNames = {
  'animecix': 'AnimeciX',
  'anihub': 'AniHub',
  'animetr': 'AnimeTR',
  'animim': 'Animim',
  'sonanime': 'SonAnime',
  'hianime': 'HiAnime',
  'animedepo': 'AnimeDepo',
};

String sourceName(String id) => _sourceNames[id] ?? id;

class DetailPage extends StatefulWidget {
  const DetailPage({super.key, required this.item, required this.heroTag});
  final CatalogItem item;
  final String heroTag;

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  List<Anime>? _sources;
  int _src = 0;
  Anime? _opened;
  int _season = 1;
  List<Episode>? _eps;
  Object? _error;
  bool _expanded = false;
  String? _preparing; // episode label while its link is being resolved

  Anime get _catalog => widget.item.anime;

  @override
  void initState() {
    super.initState();
    _findSources();
  }

  Future<void> _findSources() async {
    setState(() {
      _sources = null;
      _error = null;
    });
    try {
      final s = await Core.instance.sources(_catalog);
      if (!mounted) return;
      setState(() => _sources = s);
      if (s.isNotEmpty) await _openSource(0);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _openSource(int i) async {
    setState(() {
      _src = i;
      _opened = null;
      _eps = null;
      _error = null;
    });
    try {
      final (an, season, eps) = await Core.instance.open(_sources![i]);
      if (!mounted || _src != i) return;
      setState(() {
        _opened = an;
        _season = season;
        _eps = eps;
      });
    } catch (e) {
      if (mounted && _src == i) setState(() => _error = e);
    }
  }

  Future<void> _openSeason(int n) async {
    final an = _opened;
    if (an == null) return;
    setState(() {
      _season = n;
      _eps = null;
    });
    try {
      final eps = await Core.instance.episodes(an, n);
      if (mounted && _season == n) setState(() => _eps = eps);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _play(int index) async {
    final an = _opened, eps = _eps;
    if (an == null || eps == null || _preparing != null) return;
    setState(() => _preparing = eps[index].label);
    try {
      final p = await Core.instance.play(an, eps[index]);
      if (!mounted) return;
      setState(() => _preparing = null);
      await Navigator.of(context).push(PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 420),
        pageBuilder: (_, __, ___) =>
            PlayerPage(anime: an, title: _catalog.title, episodes: eps, index: index, first: p),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _preparing = null);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xE6202230),
        content: Text('Bu kaynakta açılamadı: $e\nBaşka bir kaynak deneyebilirsin.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final item = widget.item;
    final a = _catalog;
    final tt = Theme.of(context).textTheme;
    final backdrop = item.banner.isNotEmpty ? item.banner : a.poster;
    return Scaffold(
      body: Ambient(
        color: parseHex(item.color),
        child: Stack(children: [
          // the backdrop: banner, softly blurred and faded into the night
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 360 + top,
            child: ShaderMask(
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.white, Colors.transparent],
              ).createShader(r),
              blendMode: BlendMode.dstIn,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                child: Opacity(opacity: 0.55, child: Poster(backdrop, radius: 0)),
              ),
            ),
          ),
          CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(Tokens.pad, top + 70, Tokens.pad, 0),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Hero(
                      tag: widget.heroTag,
                      child: SizedBox(
                        width: 118,
                        height: 168,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(Tokens.radiusSm),
                            boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 30, offset: Offset(0, 14))],
                          ),
                          child: Poster(a.poster),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(a.title, style: tt.titleLarge, maxLines: 3, overflow: TextOverflow.ellipsis),
                        if (a.altTitle.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(a.altTitle, style: tt.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                        ],
                        const SizedBox(height: 10),
                        Text(
                          [
                            if (a.kind.isNotEmpty) a.kind,
                            if (item.season.isNotEmpty) item.season,
                            if (item.studio.isNotEmpty) item.studio,
                          ].join('  ·  '),
                          style: tt.bodySmall,
                        ),
                      ]),
                    ),
                  ]),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Tokens.pad, 18, Tokens.pad, 0),
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    if (item.score > 0) Pill('★ ${(item.score / 10).toStringAsFixed(1)}'),
                    if (a.epCount > 0) Pill('${a.epCount} bölüm'),
                    for (final g in a.genres.take(4)) Pill(g),
                  ]),
                ),
              ),
              if (a.description.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Tokens.pad, 16, Tokens.pad, 0),
                    child: GestureDetector(
                      onTap: () => setState(() => _expanded = !_expanded),
                      child: AnimatedSize(
                        duration: const Duration(milliseconds: 360),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: Text(
                          a.description,
                          maxLines: _expanded ? null : 4,
                          overflow: _expanded ? TextOverflow.visible : TextOverflow.fade,
                          style: tt.bodyMedium,
                        ),
                      ),
                    ),
                  ),
                ),
              SliverToBoxAdapter(child: _playButton()),
              SliverToBoxAdapter(child: _sourcePicker(tt)),
              if (_opened != null && _opened!.seasons.length > 1) SliverToBoxAdapter(child: _seasonPicker()),
              ..._episodeList(tt),
              const SliverToBoxAdapter(child: SizedBox(height: 60)),
            ],
          ),
          Positioned(
            top: top + 8,
            left: 14,
            child: Pressable(
              onTap: () => Navigator.of(context).maybePop(),
              child: const Glass(
                radius: 100,
                padding: EdgeInsets.all(10),
                child: Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: Tokens.ink),
              ),
            ),
          ),
          if (_preparing != null) _preparingOverlay(tt),
        ]),
      ),
    );
  }

  Widget _playButton() {
    final ready = _eps != null && _eps!.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tokens.pad, 22, Tokens.pad, 0),
      child: Pressable(
        onTap: ready ? () => _play(0) : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 300),
          opacity: ready ? 1 : 0.45,
          child: Container(
            height: 54,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: Tokens.ink,
              boxShadow: [BoxShadow(color: Colors.white.withValues(alpha: 0.12), blurRadius: 24)],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.play_arrow_rounded, color: Tokens.bg, size: 26),
              const SizedBox(width: 6),
              Text(ready ? '1. bölümden izle' : 'Kaynaklar aranıyor…',
                  style: const TextStyle(color: Tokens.bg, fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _sourcePicker(TextTheme tt) {
    final s = _sources;
    return Padding(
      padding: const EdgeInsets.only(top: 26),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
          child: Text('Kaynak', style: tt.titleMedium),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 38,
          child: s == null
              ? ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                  children: const [
                    Shimmer(width: 96, height: 36, radius: 100),
                    SizedBox(width: 8),
                    Shimmer(width: 80, height: 36, radius: 100),
                    SizedBox(width: 8),
                    Shimmer(width: 104, height: 36, radius: 100),
                  ],
                )
              : s.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                      child: Text('Bu anime hiçbir Türkçe kaynakta bulunamadı.', style: tt.bodySmall),
                    )
                  : ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                      itemCount: s.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) => Pill(sourceName(s[i].source),
                          selected: i == _src, onTap: i == _src ? null : () => _openSource(i)),
                    ),
        ),
      ]),
    );
  }

  Widget _seasonPicker() {
    final seasons = _opened!.seasons;
    return SizedBox(
      height: 54,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(Tokens.pad, 16, Tokens.pad, 0),
        itemCount: seasons.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final n = seasons[i].number;
          final name = seasons[i].name.isNotEmpty ? seasons[i].name : '$n. sezon';
          return Pill(name, selected: n == _season, onTap: n == _season ? null : () => _openSeason(n));
        },
      ),
    );
  }

  List<Widget> _episodeList(TextTheme tt) {
    final header = SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Tokens.pad, 26, Tokens.pad, 10),
        child: Text('Bölümler', style: tt.titleMedium),
      ),
    );
    if (_error != null) {
      return [
        header,
        SliverToBoxAdapter(child: Notice('$_error', onRetry: _sources == null || _sources!.isEmpty ? _findSources : () => _openSource(_src))),
      ];
    }
    final eps = _eps;
    if (_sources != null && _sources!.isEmpty) return const [];
    if (eps == null) {
      return [
        header,
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
          sliver: SliverList.separated(
            itemCount: 5,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, __) => const Shimmer(height: 56),
          ),
        ),
      ];
    }
    if (eps.isEmpty) {
      return [header, const SliverToBoxAdapter(child: Notice('Bu sezonda bölüm yok.', icon: Icons.inbox_rounded))];
    }
    return [
      header,
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
        sliver: SliverList.separated(
          itemCount: eps.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (_, i) {
            final e = eps[i];
            return Pressable(
              scale: 0.98,
              onTap: () => _play(i),
              child: Glass(
                radius: 16,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  SizedBox(
                    width: 40,
                    child: Text(e.label,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Tokens.ink)),
                  ),
                  Expanded(
                    child: Text(
                      e.title.isNotEmpty ? e.title : '${e.label}. bölüm',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodyMedium?.copyWith(color: Tokens.ink),
                    ),
                  ),
                  if (e.filler) ...[const Pill('dolgu'), const SizedBox(width: 8)],
                  const Icon(Icons.play_arrow_rounded, color: Tokens.sub),
                ]),
              ),
            );
          },
        ),
      ),
    ];
  }

  Widget _preparingOverlay(TextTheme tt) {
    return Positioned.fill(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 260),
        builder: (_, t, child) => Opacity(opacity: t, child: child),
        child: ColoredBox(
          color: const Color(0x66000000),
          child: Center(
            child: Glass(
              radius: 24,
              tint: 0.12,
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 22),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircularProgressIndicator.adaptive(),
                const SizedBox(height: 14),
                Text('$_preparing. bölüm hazırlanıyor', style: tt.titleMedium),
                const SizedBox(height: 2),
                Text(sourceName(_sources![_src].source), style: tt.bodySmall),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
