import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';
import 'errors.dart';
import 'glass.dart';
import 'home.dart';
import 'motion.dart';
import 'picker.dart';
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

const statuses = [
  ('izliyor', 'İzliyorum', Icons.play_circle_outline_rounded),
  ('planlanan', 'Planlıyorum', Icons.bookmark_add_outlined),
  ('tamamlandı', 'Tamamladım', Icons.check_circle_outline_rounded),
  ('beklemede', 'Beklemede', Icons.pause_circle_outline_rounded),
  ('bırakıldı', 'Bıraktım', Icons.remove_circle_outline_rounded),
];

String statusName(String s) {
  for (final x in statuses) {
    if (x.$1 == s) return x.$2;
  }
  return s;
}

class DetailPage extends StatefulWidget {
  const DetailPage({super.key, required this.item, required this.heroTag, this.resume});
  final CatalogItem item;
  final String heroTag;
  final ContinueItem? resume; // opened from "keep watching": play right away

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  final _scroll = ScrollController();
  // the scroll offset drives only the backdrop and the pull-to-close shrink
  final _off = ValueNotifier<double>(0);
  int _tab = 0; // 0 bölümler, 1 detaylar, 2 ilgili
  Extra? _extra;
  Object? _extraErr;
  bool _extraBusy = false;

  List<Anime>? _sources;
  int _src = 0;
  Anime? _opened;
  int _season = 1;
  List<Episode>? _eps;
  Object? _error;
  bool _expanded = false;
  String? _preparing;
  bool _resumed = false;
  bool _pulling = false;
  bool _closing = false;

  LibItem? _lib;
  History _hist = History.empty();
  Map<String, Local> _local = {};
  bool _selecting = false;
  final Set<String> _picked = {};
  int _doneSeen = -1;

  Anime get _catalog => widget.item.anime;
  bool get _direct => _catalog.source != 'anilist';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _off.value = _scroll.offset);
    Downloads.instance.addListener(_onDownloads);
    _findSources();
  }

  @override
  void dispose() {
    Downloads.instance.removeListener(_onDownloads);
    _scroll.dispose();
    _off.dispose();
    super.dispose();
  }

  void _onDownloads() {
    final an = _opened;
    if (an == null || !mounted) return;
    final done = Downloads.instance.info.jobs.where((j) => j.animeKey == an.key && j.isDone).length;
    if (done != _doneSeen) {
      _doneSeen = done;
      _loadLocal();
    } else {
      setState(() {});
    }
  }

  Future<void> _findSources() async {
    setState(() {
      _sources = null;
      _error = null;
    });
    try {
      if (_direct) {
        setState(() => _sources = [_catalog]);
        await _openSource(0);
        // other sources for the same title, in the background
        final more = await Core.instance.sources(_catalog);
        if (!mounted) return;
        final seen = {_catalog.key};
        setState(() => _sources = [_catalog, ...more.where((a) => seen.add(a.key))]);
        return;
      }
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
      _selecting = false;
      _picked.clear();
    });
    try {
      final (an, season, eps) = await Core.instance.open(_sources![i]);
      if (!mounted || _src != i) return;
      var s = season;
      var list = eps;
      // continue where you left off: jump to that season
      final r = widget.resume;
      if (r != null && !_resumed && r.season != season && r.anime.key == an.key) {
        s = r.season;
        list = await Core.instance.episodes(an, s);
      }
      if (!mounted || _src != i) return;
      setState(() {
        _opened = an;
        _season = s;
        _eps = list;
      });
      await Future.wait([_loadState(), _loadLocal()]);
      _maybeResume();
    } catch (e) {
      if (mounted && _src == i) setState(() => _error = e);
    }
  }

  Future<void> _loadState() async {
    final an = _opened;
    if (an == null) return;
    try {
      final (item, hist) = await Core.instance.state(_catalog.key, [an.key]);
      if (!mounted) return;
      setState(() {
        _lib = item;
        _hist = hist[an.key] ?? History.empty();
      });
    } catch (e, st) {
      ErrorLog.instance.report(e, stack: st, where: 'Anime sayfası');
    }
  }

  Future<void> _loadLocal() async {
    final an = _opened;
    if (an == null) return;
    try {
      final (done, _) = await Core.instance.local(an);
      if (mounted) setState(() => _local = done);
    } catch (e, st) {
      ErrorLog.instance.report(e, stack: st, where: 'Anime sayfası');
    }
  }

  void _maybeResume() {
    final r = widget.resume, eps = _eps;
    if (r == null || _resumed || eps == null || _opened?.key != r.anime.key) return;
    _resumed = true;
    final i = eps.indexWhere((e) => e.season == r.season && e.number == r.episode);
    if (i >= 0) _play(i, startAt: r.percent >= 90 ? 0 : r.position);
  }

  Future<void> _openSeason(int n) async {
    final an = _opened;
    if (an == null) return;
    setState(() {
      _season = n;
      _eps = null;
      _picked.clear();
    });
    try {
      final eps = await Core.instance.episodes(an, n);
      if (mounted && _season == n) setState(() => _eps = eps);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// The episode to start with: after the last watched one.
  int get _nextIndex {
    final eps = _eps;
    if (eps == null || eps.isEmpty) return 0;
    if (_hist.episode != 0) {
      final i = eps.indexWhere((e) => e.season == _hist.season && e.number == _hist.episode);
      if (i >= 0) {
        final finished = _hist.watched[eps[i].key] == true;
        return finished && i + 1 < eps.length ? i + 1 : i;
      }
    }
    final firstUnwatched = eps.indexWhere((e) => _hist.watched[e.key] != true);
    return firstUnwatched < 0 ? 0 : firstUnwatched;
  }

  Future<void> _play(int index, {double startAt = -1, Play? chosen}) async {
    final an = _opened, eps = _eps;
    if (an == null || eps == null || _preparing != null) return;
    final ep = eps[index];
    var start = startAt;
    if (start < 0 && _hist.season == ep.season && _hist.episode == ep.number && _hist.watched[ep.key] != true) {
      start = _hist.position;
    }
    Play p;
    final loc = _local[ep.key];
    if (chosen != null) {
      p = chosen;
    } else if (loc != null) {
      p = Play.local(loc);
    } else {
      setState(() => _preparing = ep.label);
      try {
        p = await Core.instance.play(an, ep);
      } catch (e) {
        if (!mounted) return;
        setState(() => _preparing = null);
        ErrorLog.instance.report(e, where: '${ep.label}. bölüm', quiet: true);
        toast(context, 'Otomatik açılamadı: $e\nKaynağı kendin seç.');
        _pickAndPlay(index);
        return;
      }
      if (!mounted) return;
      setState(() => _preparing = null);
    }
    final art = _catalog.poster.isNotEmpty ? _catalog.poster : an.poster;
    await Navigator.of(context).push(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 420),
      reverseTransitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, __, ___) => PlayerPage(
        anime: an.withPoster(art),
        catalog: _catalog,
        title: _catalog.title,
        episodes: eps,
        index: index,
        first: p,
        startAt: start < 0 ? 0 : start,
        locals: _local,
      ),
      transitionsBuilder: (_, a, __, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 1.06, end: 1.0).animate(CurvedAnimation(parent: a, curve: Tokens.ease)), child: child),
      ),
    ));
    if (!mounted) return;
    await _loadState();
    Library.instance.refresh();
  }

  /// Lets you choose fansub, server and quality, then plays it.
  Future<void> _pickAndPlay(int index) async {
    final an = _opened, eps = _eps;
    if (an == null || eps == null) return;
    final r = await pickSource(context, an, eps[index]);
    if (r == null || !mounted) return;
    await _play(index, chosen: r.play);
  }

  Future<void> _markWatched(Episode e) async {
    final an = _opened;
    if (an == null) return;
    await Core.instance.progress(an, _catalog, e, 1, 1, 0);
    HapticFeedback.lightImpact();
    await _loadState();
    Library.instance.refresh();
  }

  void _episodeActions(int i) {
    final e = _eps![i];
    final local = _local[e.key];
    final job = Downloads.instance.jobFor(_opened!.key, e.season, e.number);
    final watched = _hist.watched[e.key] == true;
    HapticFeedback.mediumImpact();
    showGlassSheet(
      context,
      (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 6),
          child: Text('${e.label}. bölüm${e.title.isNotEmpty ? ' · ${e.title}' : ''}',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(ctx).textTheme.titleMedium),
        ),
        SheetRow(
          label: local != null ? 'İndirilenden oynat' : 'Oynat',
          icon: Icons.play_arrow_rounded,
          onTap: () {
            Navigator.pop(ctx);
            _play(i);
          },
        ),
        SheetRow(
          label: 'Fansub · sunucu · kalite seç',
          icon: Icons.tune_rounded,
          onTap: () {
            Navigator.pop(ctx);
            _pickAndPlay(i);
          },
        ),
        if (local == null && (job == null || job.isFailed || job.isCanceled))
          SheetRow(
            label: 'İndir',
            icon: Icons.download_rounded,
            onTap: () {
              Navigator.pop(ctx);
              _download([e]);
            },
          ),
        if (job != null && (job.isActive || job.isQueued))
          SheetRow(
            label: 'İndirmeyi durdur',
            icon: Icons.stop_circle_outlined,
            onTap: () {
              Navigator.pop(ctx);
              Downloads.instance.act('cancel', id: job.id);
            },
          ),
        if (!watched)
          SheetRow(
            label: 'İzlendi işaretle',
            icon: Icons.check_circle_outline_rounded,
            onTap: () {
              Navigator.pop(ctx);
              _markWatched(e);
            },
          ),
        SheetRow(
          label: 'Birden çok seç',
          icon: Icons.checklist_rounded,
          onTap: () {
            Navigator.pop(ctx);
            setState(() {
              _selecting = true;
              _picked.add(e.key);
            });
          },
        ),
        const SizedBox(height: 8),
      ]),
    );
  }

  // ---- library ----

  Future<void> _setStatus(String? status, {bool remove = false}) async {
    try {
      final it = await Core.instance.setLibrary(_catalog, status: status, remove: remove);
      if (!mounted) return;
      setState(() => _lib = it);
      HapticFeedback.lightImpact();
      Library.instance.refresh();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> _toggleFav() async {
    try {
      final it = await Core.instance.setLibrary(_catalog, fav: !(_lib?.fav ?? false));
      if (!mounted) return;
      setState(() => _lib = it);
      HapticFeedback.mediumImpact();
      Library.instance.refresh();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  void _statusSheet() {
    showGlassSheet(
      context,
      (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 6),
          child: Text('Listem', style: Theme.of(ctx).textTheme.titleMedium),
        ),
        for (final s in statuses)
          SheetRow(
            label: s.$2,
            icon: s.$3,
            selected: _lib?.status == s.$1,
            onTap: () {
              Navigator.pop(ctx);
              _setStatus(s.$1);
            },
          ),
        if (_lib != null)
          SheetRow(
            label: 'Listeden çıkar',
            icon: Icons.delete_outline_rounded,
            color: Tokens.bad,
            onTap: () {
              Navigator.pop(ctx);
              _setStatus(null, remove: true);
            },
          ),
        const SizedBox(height: 8),
      ]),
    );
  }

  // ---- downloads ----

  Future<void> _download(List<Episode> eps) async {
    final an = _opened;
    if (an == null || eps.isEmpty) return;
    final art = _catalog.poster.isNotEmpty ? _catalog.poster : an.poster;
    try {
      final n = await Downloads.instance.add(an.withPoster(art), eps);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      toast(context, n == 0 ? 'Bu bölümler zaten indiriliyor ya da inmiş.' : '$n bölüm indirme sırasına eklendi.');
      setState(() {
        _selecting = false;
        _picked.clear();
      });
    } catch (e) {
      if (mounted) toast(context, 'İndirilemedi: $e');
    }
  }

  void _downloadSheet() {
    final eps = _eps ?? const <Episode>[];
    final notDl = eps.where((e) => _local[e.key] == null).toList();
    final unwatched = notDl.where((e) => _hist.watched[e.key] != true).toList();
    final next5 = notDl.skip(_nextIndex.clamp(0, notDl.length)).take(5).toList();
    showGlassSheet(
      context,
      (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 2),
          child: Text('Bölüm indir', style: Theme.of(ctx).textTheme.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
          child: Text('${sourceName(_opened?.source ?? '')} · ayarlardaki kalitede', style: Theme.of(ctx).textTheme.bodySmall),
        ),
        SheetRow(
          label: 'Bu sezonun tamamı',
          detail: '${notDl.length} bölüm',
          icon: Icons.download_for_offline_rounded,
          onTap: notDl.isEmpty
              ? null
              : () {
                  Navigator.pop(ctx);
                  _download(notDl);
                },
        ),
        if (unwatched.length != notDl.length && unwatched.isNotEmpty)
          SheetRow(
            label: 'İzlemediklerim',
            detail: '${unwatched.length} bölüm',
            icon: Icons.visibility_off_outlined,
            onTap: () {
              Navigator.pop(ctx);
              _download(unwatched);
            },
          ),
        if (next5.isNotEmpty)
          SheetRow(
            label: 'Sıradaki ${next5.length} bölüm',
            icon: Icons.playlist_play_rounded,
            onTap: () {
              Navigator.pop(ctx);
              _download(next5);
            },
          ),
        SheetRow(
          label: 'Bölüm seç…',
          icon: Icons.checklist_rounded,
          onTap: () {
            Navigator.pop(ctx);
            setState(() => _selecting = true);
          },
        ),
        const SizedBox(height: 8),
      ]),
    );
  }

  // ---- build ----

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final item = widget.item;
    final a = _catalog;
    final tt = Theme.of(context).textTheme;
    final backdrop = item.banner.isNotEmpty ? item.banner : a.poster;
    final page = Ambient(
      color: parseHex(item.color),
      child: Stack(children: [
        // the banner: stretches on pull-down, drifts and fades on scroll
        ValueListenableBuilder<double>(
          valueListenable: _off,
          builder: (_, off, child) {
            final pull = (-off).clamp(0.0, 200.0).toDouble();
            final drift = off.clamp(0.0, 400.0).toDouble();
            return Positioned(
              top: -drift * 0.45,
              left: 0,
              right: 0,
              height: 400 + top + pull,
              child: Opacity(opacity: (1 - drift / 420).clamp(0.0, 1.0).toDouble(), child: child),
            );
          },
          child: RepaintBoundary(
            child: ShaderMask(
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.white, Color(0xAAFFFFFF), Colors.transparent],
                stops: [0, 0.55, 1],
              ).createShader(r),
              blendMode: BlendMode.dstIn,
              child: Opacity(opacity: 0.75, child: Poster(backdrop, radius: 0)),
            ),
          ),
        ),
        NotificationListener<ScrollUpdateNotification>(
          onNotification: _onScroll,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: CustomScrollView(
                controller: _scroll,
                physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                slivers: [
                  SliverToBoxAdapter(child: _header(top, tt)),
                  SliverToBoxAdapter(child: _actions()),
                  if (a.description.isNotEmpty) SliverToBoxAdapter(child: _description(tt)),
                  SliverToBoxAdapter(child: _tabSwitch()),
                  if (_tab == 0) ...[
                    SliverToBoxAdapter(child: _sourcePicker(tt)),
                    if (_opened != null && _opened!.seasons.length > 1) SliverToBoxAdapter(child: _seasonPicker()),
                    ..._episodeList(tt),
                  ] else if (_tab == 1)
                    ..._detailsTab(tt)
                  else
                    ..._relatedTab(tt),
                  SliverToBoxAdapter(child: SizedBox(height: 40 + bottom + (_selecting ? 80 : 0))),
                ],
              ),
            ),
          ),
        ),
        // a frosted title bar slides in once the header has scrolled away
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ValueListenableBuilder<double>(
            valueListenable: _off,
            builder: (_, off, __) {
              final t = ((off - 40) / 80).clamp(0.0, 1.0).toDouble();
              return _TopBar(t: t, top: top, title: a.title, color: parseHex(item.color));
            },
          ),
        ),
        if (_selecting) _selectionBar(bottom),
        if (_preparing != null) _preparingOverlay(tt),
      ]),
    );
    return Scaffold(
      backgroundColor: Colors.black,
      body: ValueListenableBuilder<double>(
        valueListenable: _off,
        child: page,
        builder: (_, off, child) {
          final shrink = ((-off).clamp(0.0, 220.0) / 220).toDouble();
          if (shrink == 0) return child!;
          return Transform.scale(
            scale: 1 - shrink * 0.12,
            child: ClipRRect(borderRadius: BorderRadius.circular(shrink * 38), child: child),
          );
        },
      ),
    );
  }

  // ---- the three tabs ----

  Widget _tabSwitch() {
    const labels = ['Bölümler', 'Detaylar', 'İlgili'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tokens.pad, 24, Tokens.pad, 0),
      child: Glass(
        radius: 100,
        padding: const EdgeInsets.all(4),
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth / labels.length;
          return SizedBox(
            height: 40,
            child: Stack(children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOutBack,
                left: w * _tab,
                width: w,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(100),
                    gradient: LinearGradient(colors: [Tokens.accent2.withValues(alpha: 0.5), Tokens.accent.withValues(alpha: 0.3)]),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                    boxShadow: [BoxShadow(color: Tokens.accent2.withValues(alpha: 0.3), blurRadius: 14)],
                  ),
                ),
              ),
              Row(children: [
                for (var i = 0; i < labels.length; i++)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (i == _tab) return;
                        HapticFeedback.selectionClick();
                        setState(() => _tab = i);
                        if (i > 0) _loadExtra();
                      },
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 250),
                          style: TextStyle(
                            color: i == _tab ? Tokens.ink : Tokens.sub,
                            fontWeight: i == _tab ? FontWeight.w700 : FontWeight.w500,
                            fontSize: 14,
                          ),
                          child: Text(labels[i]),
                        ),
                      ),
                    ),
                  ),
              ]),
            ]),
          );
        }),
      ),
    );
  }

  Future<void> _loadExtra() async {
    if (_extra != null || _extraBusy) return;
    setState(() {
      _extraBusy = true;
      _extraErr = null;
    });
    final c = _catalog;
    final id = c.source == 'anilist' ? int.tryParse(c.id) ?? 0 : 0;
    final mal = c.malId != 0 ? c.malId : (_opened?.malId ?? 0);
    try {
      final x = await Core.instance.extra(id: id, mal: mal, title: c.title);
      if (mounted) setState(() => _extra = x);
    } catch (e, st) {
      ErrorLog.instance.report(e, stack: st, where: 'Detaylar', quiet: true);
      if (mounted) setState(() => _extraErr = e);
    } finally {
      if (mounted) setState(() => _extraBusy = false);
    }
  }

  List<Widget> _extraState() {
    if (_extraErr != null) {
      return [SliverToBoxAdapter(child: Notice('$_extraErr', onRetry: _loadExtra))];
    }
    return const [
      SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(40), child: Center(child: Spinner(size: 20)))),
    ];
  }

  List<Widget> _detailsTab(TextTheme tt) {
    final item = widget.item;
    final a = _catalog;
    final facts = <(String, String)>[
      if (a.kind.isNotEmpty) ('Tür', a.kind),
      if (item.season.isNotEmpty) ('Sezon', item.season) else if (a.year > 0) ('Yıl', '${a.year}'),
      if (item.studio.isNotEmpty) ('Stüdyo', item.studio),
      if (a.epCount > 0) ('Bölüm', '${a.epCount}'),
      if (item.score > 0) ('Puan', (item.score / 10).toStringAsFixed(1)),
      if (a.genres.isNotEmpty) ('Türler', a.genres.join(', ')),
    ];
    final x = _extra;
    return [
      if (facts.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Tokens.pad, 20, Tokens.pad, 0),
            child: Glass(
              radius: 20,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(children: [
                for (var i = 0; i < facts.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: Color(0x1AFFFFFF)),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(width: 80, child: Text(facts[i].$1, style: tt.bodySmall)),
                      Expanded(child: Text(facts[i].$2, style: const TextStyle(color: Tokens.ink, fontSize: 14.5))),
                    ]),
                  ),
                ],
              ]),
            ),
          ),
        ),
      if (x == null)
        ..._extraState()
      else ...[
        if (x.trailer.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Tokens.pad, 14, Tokens.pad, 0),
              child: Pressable(
                scale: 0.97,
                onTap: () => Native.openUrl(x.trailer),
                child: Glass(
                  radius: 20,
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: Tokens.bad.withValues(alpha: 0.85)),
                      child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                        child: Text('Fragmanı izle', style: TextStyle(color: Tokens.ink, fontWeight: FontWeight.w700, fontSize: 16))),
                    const Icon(Icons.open_in_new_rounded, color: Tokens.faint, size: 18),
                  ]),
                ),
              ),
            ),
          ),
        if (x.characters.isNotEmpty) ...[
          sectionTitle(context, 'Karakterler ve seslendirenler'),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 262,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                itemCount: x.characters.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, i) => Appear(index: i, child: _CharacterCard(c: x.characters[i])),
              ),
            ),
          ),
        ] else
          const SliverToBoxAdapter(
            child: Padding(
                padding: EdgeInsets.only(top: 20), child: Notice('Karakter bilgisi bulunamadı.', icon: Icons.people_outline_rounded)),
          ),
      ],
    ];
  }

  List<Widget> _relatedTab(TextTheme tt) {
    final x = _extra;
    if (x == null) return _extraState();
    if (x.relations.isEmpty && x.recommendations.isEmpty) {
      return const [SliverToBoxAdapter(child: Notice('İlgili yapım bulunamadı.', icon: Icons.hub_outlined))];
    }
    final cols = MediaQuery.sizeOf(context).width >= 600 ? 5 : 3;
    return [
      if (x.relations.isNotEmpty) ...[
        sectionTitle(context, 'Serinin diğerleri'),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 250,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
              itemCount: x.relations.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) {
                final r = x.relations[i];
                return SizedBox(
                  width: 128,
                  child: Appear(
                    index: i,
                    child: PosterTile(
                      item: r.card,
                      tag: 'rel-${r.card.anime.key}',
                      badge: Glass(
                        radius: 100,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        child: Text(r.relation, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Tokens.ink)),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
      if (x.recommendations.isNotEmpty) ...[
        sectionTitle(context, 'Bunu sevenler bunları da izledi'),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              mainAxisSpacing: 18,
              crossAxisSpacing: 12,
              childAspectRatio: 0.52,
            ),
            delegate: SliverChildBuilderDelegate(
              (_, i) => Appear(
                index: i % 9,
                child: PosterTile(item: x.recommendations[i], tag: 'rec-${x.recommendations[i].anime.key}'),
              ),
              childCount: x.recommendations.length,
            ),
          ),
        ),
      ],
    ];
  }

  bool _onScroll(ScrollUpdateNotification n) {
    if (n.depth != 0) return false;
    final dragging = n.dragDetails != null;
    // let go while pulled far enough past the top: close
    if (_pulling && !dragging && n.metrics.pixels < -120 && !_closing) {
      _closing = true;
      HapticFeedback.mediumImpact();
      Navigator.of(context).maybePop();
    }
    if (dragging && n.metrics.pixels < -120 && !_pulling) HapticFeedback.selectionClick();
    _pulling = dragging;
    return false;
  }

  Widget _header(double top, TextTheme tt) {
    final item = widget.item;
    final a = _catalog;
    return Padding(
      padding: EdgeInsets.fromLTRB(Tokens.pad, top + 74, Tokens.pad, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Hero(
            tag: widget.heroTag,
            flightShuttleBuilder: posterShuttle,
            child: SizedBox(
              width: 122,
              height: 174,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Tokens.radiusSm),
                  boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 34, offset: Offset(0, 16))],
                ),
                child: Poster(a.poster),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Appear(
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
                    if (item.season.isNotEmpty) item.season else if (a.year > 0) '${a.year}',
                    if (item.studio.isNotEmpty) item.studio,
                  ].join('  ·  '),
                  style: tt.bodySmall,
                ),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        Appear(
          index: 1,
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            if (item.score > 0) Pill((item.score / 10).toStringAsFixed(1), icon: Icons.star_rounded, color: Tokens.warn),
            if (a.epCount > 0) Pill('${a.epCount} bölüm'),
            if (item.nextEp > 0) Pill('${item.nextEp}. bölüm ${_airsIn(item.nextAt)}', icon: Icons.schedule_rounded, color: Tokens.accent),
            for (final g in a.genres.take(4)) Pill(g),
          ]),
        ),
      ]),
    );
  }

  String _airsIn(int at) {
    if (at <= 0) return 'yolda';
    final d = DateTime.fromMillisecondsSinceEpoch(at * 1000).difference(DateTime.now());
    if (d.isNegative) return 'yayında';
    if (d.inDays >= 1) return '${d.inDays} gün sonra';
    if (d.inHours >= 1) return '${d.inHours} saat sonra';
    return '${d.inMinutes} dk sonra';
  }

  Widget _actions() {
    final ready = _eps != null && _eps!.isNotEmpty;
    final next = ready ? _eps![_nextIndex] : null;
    final cont = next != null && (_hist.episode != 0);
    final label = !ready
        ? (_sources != null && _sources!.isEmpty ? 'Kaynak bulunamadı' : 'Kaynaklar aranıyor…')
        : cont
            ? '${next.label}. bölümden devam et'
            : '${next?.label ?? 1}. bölümden izle';
    final inList = _lib != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tokens.pad, 22, Tokens.pad, 0),
      child: Appear(
        index: 2,
        child: Row(children: [
          Expanded(
            child: Pressable(
              onTap: ready ? () => _play(_nextIndex) : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                curve: Tokens.ease,
                height: 54,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: ready ? Tokens.ink : Tokens.ink.withValues(alpha: 0.35),
                  boxShadow: [BoxShadow(color: Colors.white.withValues(alpha: ready ? 0.16 : 0), blurRadius: 26)],
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (!ready && !(_sources != null && _sources!.isEmpty))
                    const Padding(padding: EdgeInsets.only(right: 8), child: Spinner())
                  else
                    const Icon(Icons.play_arrow_rounded, color: Tokens.bg, size: 26),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(label,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Tokens.bg, fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 10),
          _square(inList ? Icons.bookmark_rounded : Icons.bookmark_add_outlined, _statusSheet,
              active: inList, tip: inList ? statusName(_lib!.status) : null),
          const SizedBox(width: 10),
          _square((_lib?.fav ?? false) ? Icons.favorite_rounded : Icons.favorite_border_rounded, _toggleFav,
              active: _lib?.fav ?? false, activeColor: Tokens.bad),
          const SizedBox(width: 10),
          _square(Icons.download_rounded, ready ? _downloadSheet : null),
        ]),
      ),
    );
  }

  Widget _square(IconData icon, VoidCallback? onTap, {bool active = false, Color activeColor = Tokens.accent, String? tip}) {
    return Pressable(
      onTap: onTap,
      scale: 0.88,
      child: Glass(
        radius: 18,
        child: SizedBox(
          width: 54,
          height: 54,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            transitionBuilder: (c, a) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.elasticOut), child: c),
            child: Icon(icon, key: ValueKey(icon), color: active ? activeColor : (onTap == null ? Tokens.faint : Tokens.ink)),
          ),
        ),
      ),
    );
  }

  Widget _description(TextTheme tt) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tokens.pad, 20, Tokens.pad, 0),
      child: Appear(
        index: 3,
        child: GestureDetector(
          onTap: () => setState(() => _expanded = !_expanded),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 380),
            curve: Tokens.ease,
            alignment: Alignment.topCenter,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                _catalog.description,
                maxLines: _expanded ? null : 4,
                overflow: _expanded ? TextOverflow.visible : TextOverflow.fade,
                style: tt.bodyMedium,
              ),
              const SizedBox(height: 4),
              Text(_expanded ? 'Daha az' : 'Devamı', style: const TextStyle(color: Tokens.accent, fontWeight: FontWeight.w600)),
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
          child: Row(children: [
            Text('Kaynak', style: tt.titleMedium),
            const SizedBox(width: 8),
            if (s != null && s.isNotEmpty) Text('${s.length} sitede bulundu', style: tt.bodySmall),
          ]),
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
                      child: Text('Bu anime hiçbir kaynakta bulunamadı.', style: tt.bodySmall),
                    )
                  : ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                      itemCount: s.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) => Appear(
                        index: i,
                        child: Pill(sourceName(s[i].source), selected: i == _src, onTap: i == _src ? null : () => _openSource(i)),
                      ),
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
    final eps = _eps;
    final header = SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Tokens.pad, 26, Tokens.pad, 10),
        child: Row(children: [
          Expanded(child: Text('Bölümler', style: tt.titleMedium)),
          if (eps != null && eps.isNotEmpty)
            Text('${eps.where((e) => _hist.watched[e.key] == true).length}/${eps.length} izlendi', style: tt.bodySmall),
          if (_selecting) ...[
            const SizedBox(width: 10),
            Pill(
              _picked.length == eps?.length ? 'Hiçbiri' : 'Tümü',
              onTap: () => setState(() {
                if (_picked.length == eps?.length) {
                  _picked.clear();
                } else {
                  _picked
                    ..clear()
                    ..addAll(eps!.map((e) => e.key));
                }
              }),
            ),
          ],
        ]),
      ),
    );
    if (_error != null) {
      return [
        header,
        SliverToBoxAdapter(
          child: Notice('$_error', onRetry: _sources == null || _sources!.isEmpty ? _findSources : () => _openSource(_src)),
        ),
      ];
    }
    if (_sources != null && _sources!.isEmpty) return const [];
    if (eps == null) {
      return [
        header,
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
          sliver: SliverList.separated(
            itemCount: 6,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, __) => const Shimmer(height: 62),
          ),
        ),
      ];
    }
    if (eps.isEmpty) {
      return [header, const SliverToBoxAdapter(child: Notice('Bu sezonda bölüm yok.', icon: Icons.inbox_rounded))];
    }
    final next = _nextIndex;
    return [
      header,
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
        sliver: SliverList.separated(
          itemCount: eps.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (_, i) => Depth(child: Appear(index: i, child: _episodeRow(eps[i], i, i == next, tt))),
        ),
      ),
    ];
  }

  Widget _episodeRow(Episode e, int i, bool isNext, TextTheme tt) {
    final watched = _hist.watched[e.key] == true;
    final part = _hist.progress[e.key] ?? 0;
    final local = _local[e.key];
    final job = _opened == null ? null : Downloads.instance.jobFor(_opened!.key, e.season, e.number);
    final picked = _picked.contains(e.key);
    return Pressable(
      scale: 0.98,
      onTap: _selecting ? () => setState(() => picked ? _picked.remove(e.key) : _picked.add(e.key)) : () => _play(i),
      onLongPress: _selecting ? null : () => _episodeActions(i),
      child: Glass(
        radius: 18,
        tint: isNext ? 0.13 : 0.07,
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Column(children: [
          Row(children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: _selecting
                  ? Icon(picked ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                      key: ValueKey(picked), color: picked ? Tokens.accent : Tokens.faint)
                  : SizedBox(
                      key: const ValueKey('n'),
                      width: 30,
                      child: Text(e.label,
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: watched ? Tokens.faint : Tokens.ink)),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  e.title.isNotEmpty ? e.title : '${e.label}. bölüm',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodyMedium?.copyWith(color: watched ? Tokens.sub : Tokens.ink, fontWeight: FontWeight.w500),
                ),
                if (isNext || watched || local != null || e.filler)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      [
                        if (isNext && !watched) _hist.episode != 0 ? 'Sıradaki' : 'Buradan başla',
                        if (watched) 'İzlendi',
                        if (local != null) 'İndirildi',
                        if (e.filler) 'Dolgu',
                      ].join(' · '),
                      style: TextStyle(fontSize: 12, color: isNext && !watched ? Tokens.accent : Tokens.faint, fontWeight: FontWeight.w600),
                    ),
                  ),
              ]),
            ),
            if (watched) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.check_rounded, color: Tokens.good, size: 20)),
            if (!_selecting) _dlButton(e, local, job),
          ]),
          if (part > 0 && !watched) ...[const SizedBox(height: 10), Bar(value: part / 100, height: 3)],
        ]),
      ),
    );
  }

  Widget _dlButton(Episode e, Local? local, Job? job) {
    Widget child;
    VoidCallback? tap;
    if (local != null) {
      child = const Icon(Icons.offline_pin_rounded, key: ValueKey('ok'), color: Tokens.good, size: 24);
    } else if (job != null && (job.isActive || job.isQueued)) {
      child = Ring(
        key: const ValueKey('ring'),
        value: job.isQueued ? 0.02 : job.frac,
        size: 26,
        child: const Icon(Icons.stop_rounded, size: 12, color: Tokens.ink),
      );
      tap = () => Downloads.instance.act('cancel', id: job.id);
    } else if (job != null && job.isFailed) {
      child = const Icon(Icons.error_outline_rounded, key: ValueKey('err'), color: Tokens.bad, size: 22);
      tap = () => Downloads.instance.act('retry', id: job.id);
    } else {
      child = const Icon(Icons.download_rounded, key: ValueKey('dl'), color: Tokens.sub, size: 22);
      tap = () => _download([e]);
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              tap!();
            },
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          transitionBuilder: (c, a) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: c),
          child: child,
        ),
      ),
    );
  }

  Widget _selectionBar(double bottom) {
    final eps = _eps ?? const <Episode>[];
    final chosen = eps.where((e) => _picked.contains(e.key)).toList();
    return Positioned(
      left: 14,
      right: 14,
      bottom: bottom + 14,
      child: Appear(
        child: Glass(
          radius: 24,
          tint: 0.12,
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            Pill('Vazgeç',
                onTap: () => setState(() {
                      _selecting = false;
                      _picked.clear();
                    })),
            Expanded(
              child: Text('${chosen.length} bölüm seçildi',
                  textAlign: TextAlign.center, style: const TextStyle(color: Tokens.ink, fontWeight: FontWeight.w600)),
            ),
            Pill('İndir', icon: Icons.download_rounded, selected: true, onTap: chosen.isEmpty ? null : () => _download(chosen)),
          ]),
        ),
      ),
    );
  }

  Widget _preparingOverlay(TextTheme tt) {
    return Positioned.fill(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 260),
        builder: (_, t, child) => Opacity(opacity: t, child: child),
        child: GestureDetector(
          onTap: () {},
          child: ColoredBox(
            color: const Color(0x80000000),
            child: Center(
              child: Appear(
                child: Glass(
                  radius: 26,
                  tint: 0.12,
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Spinner(size: 22),
                    const SizedBox(height: 16),
                    Text('$_preparing. bölüm hazırlanıyor', style: tt.titleMedium),
                    const SizedBox(height: 2),
                    Text(sourceName(_sources![_src].source), style: tt.bodySmall),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CharacterCard extends StatelessWidget {
  const _CharacterCard({required this.c});
  final CharacterInfo c;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 132,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 170,
          width: 132,
          child: Stack(fit: StackFit.expand, children: [
            Poster(c.image, radius: 18),
            if (c.vaImage.isNotEmpty)
              Positioned(
                right: 6,
                bottom: 6,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.8), width: 1.5),
                    boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 10)],
                  ),
                  child: ClipOval(child: Poster(c.vaImage, radius: 0)),
                ),
              ),
            if (c.main)
              Positioned(
                left: 6,
                top: 6,
                child: Glass(
                  radius: 100,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  child: const Text('Ana', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Tokens.ink)),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(c.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Tokens.ink, fontWeight: FontWeight.w600, fontSize: 13.5)),
        if (c.va.isNotEmpty)
          Text(c.va, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Tokens.faint, fontSize: 12)),
      ]),
    );
  }
}

/// The detail page's top bar. At rest only the round back button floats over
/// the banner; scrolled past the header (t → 1) it grows into a frosted strip
/// tinted with the show's colour, and the title rises into it.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.t, required this.top, required this.title, required this.color});
  final double t;
  final double top;
  final String title;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final back = GlassIcon(Icons.arrow_back_ios_new_rounded, size: 18, onTap: () => Navigator.of(context).maybePop());
    final row = Padding(
      padding: EdgeInsets.fromLTRB(14, top + 8, 14, 8),
      child: Row(children: [
        back,
        const SizedBox(width: 12),
        Expanded(
          child: Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, 10 * (1 - t)),
              child: Text(title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
        ),
        const SizedBox(width: 52),
      ]),
    );
    if (t == 0) return row;
    return RepaintBoundary(
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 26 * t, sigmaY: 26 * t),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(Tokens.bg, color, 0.18)!.withValues(alpha: 0.78 * t),
                  Tokens.bg.withValues(alpha: 0.55 * t),
                ],
              ),
              border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.12 * t), width: 0.5)),
            ),
            child: row,
          ),
        ),
      ),
    );
  }
}
