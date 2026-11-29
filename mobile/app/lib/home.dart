import 'package:flutter/material.dart';

import 'core.dart';
import 'detail.dart';
import 'glass.dart';

void openDetail(BuildContext context, CatalogItem item, String heroTag) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => DetailPage(item: item, heroTag: heroTag)));
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Future<List<CatalogItem>> _load = Core.instance.trending();
  final _page = PageController(viewportFraction: 0.88);
  double _pageAt = 0;
  Color _glow = Tokens.accent;

  @override
  void initState() {
    super.initState();
    _page.addListener(() => setState(() => _pageAt = _page.page ?? 0));
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _retry() => setState(() => _load = Core.instance.trending());

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Ambient(
      color: _glow,
      child: FutureBuilder<List<CatalogItem>>(
        future: _load,
        builder: (context, snap) {
          if (snap.hasError) {
            return Notice('Katalog yüklenemedi.\n${snap.error}', onRetry: _retry);
          }
          final items = snap.data;
          final hero = items?.where((c) => c.banner.isNotEmpty).take(6).toList() ?? const <CatalogItem>[];
          final row = items?.skip(6).take(20).toList() ?? const <CatalogItem>[];
          final rest = items?.skip(26).toList() ?? const <CatalogItem>[];
          return RefreshIndicator.adaptive(
            onRefresh: () async {
              _retry();
              await _load;
            },
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(Tokens.pad, top + 18, Tokens.pad, 14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('BU SEZON', style: Theme.of(context).textTheme.bodySmall?.copyWith(letterSpacing: 1.4)),
                      const SizedBox(height: 2),
                      Text('Keşfet', style: Theme.of(context).textTheme.displaySmall),
                    ]),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 230,
                    child: items == null
                        ? const Padding(
                            padding: EdgeInsets.symmetric(horizontal: Tokens.pad),
                            child: Shimmer(radius: Tokens.radius),
                          )
                        : PageView.builder(
                            controller: _page,
                            itemCount: hero.length,
                            onPageChanged: (i) => setState(() => _glow = parseHex(hero[i].color)),
                            itemBuilder: (_, i) => _HeroCard(item: hero[i], offset: i - _pageAt),
                          ),
                  ),
                ),
                _sectionTitle(context, 'Şu an popüler'),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 236,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                      itemCount: items == null ? 6 : row.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 14),
                      itemBuilder: (_, i) => SizedBox(
                        width: 128,
                        child: items == null
                            ? const Shimmer()
                            : PosterTile(item: row[i], tag: 'row-${row[i].anime.key}'),
                      ),
                    ),
                  ),
                ),
                _sectionTitle(context, 'Sezonun tamamı'),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(Tokens.pad, 0, Tokens.pad, 120),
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
                          : PosterTile(item: rest[i], tag: 'grid-${rest[i].anime.key}'),
                      childCount: items == null ? 9 : rest.length,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Tokens.pad, 28, Tokens.pad, 12),
          child: Text(text, style: Theme.of(context).textTheme.titleLarge),
        ),
      );
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.item, required this.offset});
  final CatalogItem item;
  final double offset;

  @override
  Widget build(BuildContext context) {
    final scale = 1 - (offset.abs() * 0.06).clamp(0.0, 0.06);
    final tag = 'hero-${item.anime.key}';
    return Transform.scale(
      scale: scale,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Pressable(
          scale: 0.98,
          onTap: () => openDetail(context, item, tag),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Tokens.radius + 4),
            child: Stack(fit: StackFit.expand, children: [
              // parallax: the banner drifts slower than the card
              Transform.translate(
                offset: Offset(offset * 60, 0),
                child: Transform.scale(scale: 1.15, child: Poster(item.banner, radius: 0)),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0xCC000000)],
                    stops: [0.35, 1],
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 14,
                child: Glass(
                  radius: 18,
                  padding: const EdgeInsets.all(10),
                  child: Row(children: [
                    Hero(
                      tag: tag,
                      child: SizedBox(width: 44, height: 62, child: Poster(item.anime.poster, radius: 10)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(item.anime.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 2),
                        Text(_meta(item), maxLines: 1, style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                    const Icon(Icons.play_circle_fill_rounded, size: 34, color: Tokens.ink),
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
  const PosterTile({super.key, required this.item, required this.tag});
  final CatalogItem item;
  final String tag;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () => openDetail(context, item, tag),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            Hero(tag: tag, child: Poster(item.anime.poster)),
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
