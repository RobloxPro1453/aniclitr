import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';
import 'detail.dart';
import 'glass.dart';
import 'motion.dart';
import 'updater.dart';

void openDetail(BuildContext context, CatalogItem item, String heroTag, {ContinueItem? resume}) {
  Navigator.of(context)
      .push(ElasticRoute(origin: rectOf(context), builder: (_) => DetailPage(item: item, heroTag: heroTag, resume: resume)));
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Future<List<CatalogItem>> _load = Core.instance.trending();
  final _page = PageController(viewportFraction: 0.86);
  final _pageAt = ValueNotifier<double>(0);
  Color _glow = Tokens.accent;

  @override
  void initState() {
    super.initState();
    _page.addListener(() => _pageAt.value = _page.page ?? 0);
  }

  @override
  void dispose() {
    _page.dispose();
    _pageAt.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _load = Core.instance.trending());
    await Future.wait([_load.catchError((_) => <CatalogItem>[]), Library.instance.refresh()]);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<CatalogItem>>(
      future: _load,
      builder: (context, snap) {
        final items = snap.data;
        final hero = items?.where((c) => c.banner.isNotEmpty).take(7).toList() ?? const <CatalogItem>[];
        final row = items?.skip(7).take(20).toList() ?? const <CatalogItem>[];
        final rest = items?.skip(27).toList() ?? const <CatalogItem>[];
        return LargeTitlePage(
          title: 'Keşfet',
          kicker: _greeting(),
          glow: _glow,
          onRefresh: _refresh,
          trailing: _Bell(items: items ?? const []),
          slivers: [
            const SliverToBoxAdapter(child: UpdateBanner()),
            const SliverToBoxAdapter(child: _ContinueRow()),
            if (snap.hasError)
              SliverToBoxAdapter(child: Notice('Katalog yüklenemedi.\n${snap.error}', onRetry: _refresh))
            else ...[
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 236,
                  child: items == null
                      ? const Padding(
                          padding: EdgeInsets.symmetric(horizontal: Tokens.pad),
                          child: Shimmer(radius: Tokens.radius),
                        )
                      : PageView.builder(
                          controller: _page,
                          itemCount: hero.length,
                          onPageChanged: (i) => setState(() => _glow = parseHex(hero[i].color)),
                          itemBuilder: (_, i) => ValueListenableBuilder<double>(
                            valueListenable: _pageAt,
                            builder: (_, at, __) => _HeroCard(item: hero[i], offset: i - at),
                          ),
                        ),
                ),
              ),
              if (items != null && hero.length > 1)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: ValueListenableBuilder<double>(
                      valueListenable: _pageAt,
                      builder: (_, at, __) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        for (var i = 0; i < hero.length; i++)
                          Container(
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: 6 + 14 * (1 - (at - i).abs()).clamp(0.0, 1.0),
                            height: 6,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              color: Color.lerp(Tokens.faint, Tokens.ink, (1 - (at - i).abs()).clamp(0.0, 1.0)),
                            ),
                          ),
                      ]),
                    ),
                  ),
                ),
              sectionTitle(context, 'Şu an popüler',
                  trailing: items == null ? null : _SeeAll(title: 'Şu an popüler', items: row, ranked: true)),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 240,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                    itemCount: items == null ? 6 : row.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (_, i) => SizedBox(
                      width: 130,
                      child: items == null
                          ? const Shimmer()
                          : Appear(index: i, child: PosterTile(item: row[i], tag: 'row-${row[i].anime.key}', rank: i + 1)),
                    ),
                  ),
                ),
              ),
              sectionTitle(context, 'Sezonun tamamı',
                  trailing: items == null ? null : _SeeAll(title: 'Sezonun tamamı', items: rest)),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 18,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.52,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => items == null
                        ? const Shimmer()
                        : Appear(index: i % 9, child: PosterTile(item: rest[i], tag: 'grid-${rest[i].anime.key}')),
                    childCount: items == null ? 9 : rest.length,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 6) return 'İyi geceler';
    if (h < 12) return 'Günaydın';
    if (h < 18) return 'İyi günler';
    return 'İyi akşamlar';
  }
}

/// "Keep watching": the last episodes with how far you got.
class _ContinueRow extends StatelessWidget {
  const _ContinueRow();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Library.instance,
      builder: (context, _) {
        final cont = Library.instance.info.cont;
        return AnimatedSize(
          duration: const Duration(milliseconds: 420),
          curve: Tokens.ease,
          child: cont.isEmpty
              ? const SizedBox(width: double.infinity)
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Tokens.pad, 6, Tokens.pad, 12),
                    child: Text('İzlemeye devam et', style: Theme.of(context).textTheme.titleLarge),
                  ),
                  SizedBox(
                    height: 150,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                      itemCount: cont.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 12),
                      itemBuilder: (_, i) => Appear(index: i, child: ContinueCard(c: cont[i])),
                    ),
                  ),
                  const SizedBox(height: 22),
                ]),
        );
      },
    );
  }
}

class ContinueCard extends StatelessWidget {
  const ContinueCard({super.key, required this.c, this.width = 250});
  final ContinueItem c;
  final double width;

  @override
  Widget build(BuildContext context) {
    final tag = 'cont-${c.anime.key}';
    final frac = c.duration > 0 ? c.position / c.duration : c.percent / 100;
    final left = c.duration > 0 ? Duration(seconds: (c.duration - c.position).round()) : Duration.zero;
    return Pressable(
      scale: 0.96,
      onTap: () => openDetail(context, CatalogItem.of(c.anime), tag, resume: c),
      onLongPress: () => showGlassSheet(
        context,
        (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 8),
            child: Text(c.anime.title, style: Theme.of(ctx).textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          SheetRow(
            label: 'Listeden kaldır',
            icon: Icons.remove_circle_outline_rounded,
            color: Tokens.bad,
            onTap: () async {
              Navigator.pop(ctx);
              await Core.instance.forget(c.anime);
              await Library.instance.refresh();
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
      child: SizedBox(
        width: width,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(fit: StackFit.expand, children: [
            Hero(tag: tag, flightShuttleBuilder: posterShuttle, child: Poster(c.anime.poster, radius: 0)),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x1A000000), Color(0xE6000000)],
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.anime.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  '${c.season > 1 ? '${c.season}. sezon · ' : ''}${epLabel(c.episode)}. bölüm${left.inMinutes > 0 ? ' · ${left.inMinutes} dk kaldı' : ''}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Tokens.sub),
                ),
                const SizedBox(height: 8),
                Bar(value: frac, height: 3.5),
              ]),
            ),
            const Positioned(
              top: 10,
              right: 10,
              child: Glass(radius: 100, padding: EdgeInsets.all(7), child: Icon(Icons.play_arrow_rounded, size: 20, color: Tokens.ink)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.item, required this.offset});
  final CatalogItem item;
  final double offset;

  @override
  Widget build(BuildContext context) {
    final o = offset.clamp(-1.0, 1.0);
    final tag = 'hero-${item.anime.key}';
    return Transform(
      alignment: Alignment.center,
      // a little 3D turn and shrink as the card leaves the centre
      transform: Matrix4.identity()
        ..setEntry(3, 2, 0.0012)
        ..rotateY(-o * 0.28)
        ..multiply(Matrix4.diagonal3Values(1 - o.abs() * 0.07, 1 - o.abs() * 0.07, 1)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Pressable(
          scale: 0.97,
          onTap: () => openDetail(context, item, tag),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Tokens.radius + 4),
            child: Stack(fit: StackFit.expand, children: [
              // parallax: the banner drifts slower than the card
              Transform.translate(
                offset: Offset(o * 70, 0),
                child: Transform.scale(scale: 1.2, child: Poster(item.banner, radius: 0)),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0xD0000000)],
                    stops: [0.3, 1],
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Glass(
                  radius: 20,
                  padding: const EdgeInsets.all(10),
                  child: Row(children: [
                    Hero(
                        tag: tag,
                        flightShuttleBuilder: posterShuttle,
                        child: SizedBox(width: 46, height: 64, child: Poster(item.anime.poster, radius: 10))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(item.anime.title,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 2),
                        Text(_meta(item), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                    const Icon(Icons.play_circle_fill_rounded, size: 36, color: Tokens.ink),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

String _meta(CatalogItem c) {
  final parts = <String>[
    if (c.anime.kind.isNotEmpty) c.anime.kind,
    if (c.score > 0) '★ ${(c.score / 10).toStringAsFixed(1)}',
    if (c.nextEp > 0) '${c.nextEp}. bölüm yolda' else if (c.anime.epCount > 0) '${c.anime.epCount} bölüm',
  ];
  return parts.join('  ·  ');
}

class PosterTile extends StatelessWidget {
  const PosterTile({super.key, required this.item, required this.tag, this.rank = 0, this.badge});
  final CatalogItem item;
  final String tag;
  final int rank;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () => openDetail(context, item, tag),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            Hero(
              tag: tag,
              flightShuttleBuilder: posterShuttle,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Tokens.radiusSm),
                  boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 16, offset: Offset(0, 8))],
                ),
                child: Poster(item.anime.poster),
              ),
            ),
            if (item.score > 0)
              Positioned(
                top: 6,
                right: 6,
                child: Glass(
                  radius: 100,
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  child: Text('★ ${(item.score / 10).toStringAsFixed(1)}',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Tokens.ink)),
                ),
              ),
            if (rank > 0)
              Positioned(
                left: 6,
                bottom: 2,
                child: Text('$rank',
                    style: const TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w900,
                      height: 1,
                      color: Tokens.ink,
                      shadows: [Shadow(color: Color(0xCC000000), blurRadius: 12)],
                    )),
              ),
            if (badge != null) Positioned(left: 6, top: 6, child: badge!),
          ]),
        ),
        const SizedBox(height: 8),
        Text(item.anime.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Tokens.ink, height: 1.2)),
      ]),
    );
  }
}

/// When the next episode lands, in plain words ("2 gün sonra", "5 sa sonra").
String airsIn(int unix) {
  if (unix <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(unix * 1000).difference(DateTime.now());
  if (d.isNegative) return 'yayında';
  if (d.inDays >= 1) return '${d.inDays} gün sonra';
  if (d.inHours >= 1) return '${d.inHours} sa sonra';
  return '${d.inMinutes.clamp(1, 59)} dk sonra';
}

/// The bell on the home title: shows the followed shows (in your library)
/// whose next episode is on the way. A dot marks that there is something.
class _Bell extends StatelessWidget {
  const _Bell({required this.items});
  final List<CatalogItem> items;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Library.instance,
      builder: (context, _) {
        final lib = Library.instance.info.items;
        final mals = {for (final i in lib) if (i.anime.malId > 0) i.anime.malId};
        final titles = {for (final i in lib) i.title.toLowerCase()};
        bool followed(Anime a) =>
            Library.instance.item(a.key) != null || (a.malId > 0 && mals.contains(a.malId)) || titles.contains(a.title.toLowerCase());
        final mine = items.where((c) => c.nextEp > 0 && followed(c.anime)).toList()
          ..sort((a, b) => a.nextAt.compareTo(b.nextAt));
        return Stack(clipBehavior: Clip.none, children: [
          GlassIcon(Icons.notifications_none_rounded, size: 22, onTap: () => _open(context, mine)),
          if (mine.isNotEmpty)
            Positioned(
              right: 2,
              top: 2,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Tokens.accent2,
                  border: Border.all(color: Tokens.bg, width: 1.5),
                  boxShadow: [BoxShadow(color: Tokens.accent2.withValues(alpha: 0.7), blurRadius: 8)],
                ),
              ),
            ),
        ]);
      },
    );
  }

  void _open(BuildContext context, List<CatalogItem> mine) {
    HapticFeedback.selectionClick();
    showGlassSheet(
      context,
      (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 4),
          child: Text('Yolda olan bölümler', style: Theme.of(ctx).textTheme.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
          child: Text('Kitaplığındaki ve bu sezon yayında olan seriler.', style: Theme.of(ctx).textTheme.bodySmall),
        ),
        if (mine.isEmpty)
          const Notice('Takip ettiğin serilerde yakında yeni bölüm yok.', icon: Icons.notifications_off_outlined)
        else
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
              itemCount: mine.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final c = mine[i];
                return Pressable(
                  scale: 0.97,
                  onTap: () {
                    Navigator.pop(ctx);
                    openDetail(context, c, 'bell-${c.anime.key}');
                  },
                  child: Glass(
                    radius: 18,
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      Hero(
                        tag: 'bell-${c.anime.key}',
                        flightShuttleBuilder: posterShuttle,
                        child: SizedBox(width: 44, height: 62, child: Poster(c.anime.poster, radius: 10)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(c.anime.title,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(ctx).textTheme.titleSmall),
                          const SizedBox(height: 2),
                          Text('${c.nextEp}. bölüm', style: Theme.of(ctx).textTheme.bodySmall),
                        ]),
                      ),
                      Pill(airsIn(c.nextAt), icon: Icons.schedule_rounded, color: Tokens.accent2),
                    ]),
                  ),
                );
              },
            ),
          ),
      ]),
    );
  }
}

/// "Tümü ›" beside a section title: opens the whole list as a grid.
class _SeeAll extends StatelessWidget {
  const _SeeAll({required this.title, required this.items, this.ranked = false});
  final String title;
  final List<CatalogItem> items;
  final bool ranked;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.9,
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.of(context).push(ElasticRoute(
          origin: rectOf(context),
          builder: (_) => GridPage(title: title, items: items, ranked: ranked),
        ));
      },
      child: const Glass(
        radius: 100,
        padding: EdgeInsets.fromLTRB(12, 6, 8, 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('Tümü', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Tokens.ink)),
          SizedBox(width: 2),
          Icon(Icons.chevron_right_rounded, size: 18, color: Tokens.ink),
        ]),
      ),
    );
  }
}

/// A full-screen poster grid for one home section.
class GridPage extends StatelessWidget {
  const GridPage({super.key, required this.title, required this.items, this.ranked = false});
  final String title;
  final List<CatalogItem> items;
  final bool ranked;

  @override
  Widget build(BuildContext context) {
    final cols = (MediaQuery.sizeOf(context).width / 150).floor().clamp(3, 6).toInt();
    return Scaffold(
      backgroundColor: Tokens.bg,
      body: Stack(children: [
        LargeTitlePage(
          title: title,
          kicker: '${items.length} anime',
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(Tokens.pad, 8, Tokens.pad, 0),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 18,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.52,
                ),
                delegate: SliverChildBuilderDelegate(
                  (_, i) => Appear(
                    index: i % 12,
                    child: PosterTile(item: items[i], tag: 'all-${items[i].anime.key}', rank: ranked ? i + 1 : 0),
                  ),
                  childCount: items.length,
                ),
              ),
            ),
          ],
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + 8,
          right: 14,
          child: GlassIcon(Icons.close_rounded, onTap: () => Navigator.of(context).maybePop()),
        ),
      ]),
    );
  }
}
