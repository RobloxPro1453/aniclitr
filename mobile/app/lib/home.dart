import 'package:flutter/material.dart';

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
              sectionTitle(context, 'Şu an popüler'),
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
              sectionTitle(context, 'Sezonun tamamı'),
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
