import 'dart:async';

import 'package:flutter/material.dart';

import 'core.dart';
import 'glass.dart';
import 'home.dart';
import 'motion.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  List<CatalogItem>? _items;
  Object? _error;
  bool _busy = false;
  int _gen = 0;

  static const _ideas = ['Frieren', 'One Piece', 'Jujutsu Kaisen', 'Dandadan', 'Spy x Family', 'Vinland Saga', 'Mushishi', 'Monster'];

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String q) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () => _run(q));
  }

  Future<void> _run(String q) async {
    final gen = ++_gen;
    if (q.trim().isEmpty) {
      setState(() {
        _items = null;
        _error = null;
        _busy = false;
      });
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await Core.instance.search(q);
      if (gen == _gen) {
        setState(() {
          _items = r;
          _error = null;
          _busy = false;
        });
      }
    } catch (e) {
      if (gen == _gen) {
        setState(() {
          _error = e;
          _busy = false;
        });
      }
    }
  }

  void _use(String q) {
    _text.text = q;
    _text.selection = TextSelection.collapsed(offset: q.length);
    _run(q);
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final field = Glass(
      radius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(children: [
        const Icon(Icons.search_rounded, color: Tokens.faint, size: 21),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: _text,
            focusNode: _focus,
            onChanged: _changed,
            onSubmitted: _run,
            textInputAction: TextInputAction.search,
            cursorColor: Tokens.accent,
            style: const TextStyle(fontSize: 17, color: Tokens.ink),
            decoration: const InputDecoration(
              border: InputBorder.none,
              hintText: 'Anime, film, OVA…',
              hintStyle: TextStyle(color: Tokens.faint),
              contentPadding: EdgeInsets.symmetric(vertical: 15),
            ),
          ),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
          child: _busy
              ? const Spinner(key: ValueKey('b'))
              : _text.text.isNotEmpty
                  ? GestureDetector(
                      key: const ValueKey('x'),
                      onTap: () {
                        _text.clear();
                        _run('');
                      },
                      child: const Icon(Icons.cancel_rounded, color: Tokens.faint, size: 20),
                    )
                  : const SizedBox(key: ValueKey('e')),
        ),
      ]),
    );
    return GestureDetector(
      onTap: () => _focus.unfocus(),
      child: LargeTitlePage(
        title: 'Ara',
        kicker: 'AniList kataloğu',
        glow: Tokens.accent2,
        below: field,
        slivers: [
          if (_error != null)
            SliverToBoxAdapter(child: Notice('$_error', onRetry: () => _run(_text.text)))
          else if (items == null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Tokens.pad, 10, Tokens.pad, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Popüler aramalar', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 10, children: [
                    for (var i = 0; i < _ideas.length; i++)
                      Appear(index: i, child: Pill(_ideas[i], icon: Icons.north_east_rounded, onTap: () => _use(_ideas[i]))),
                  ]),
                  const SizedBox(height: 40),
                  const Notice('Bütün animeler AniList kataloğundan aranır;\nizlerken en iyi Türkçe kaynak kendiliğinden seçilir.',
                      icon: Icons.travel_explore_rounded),
                ]),
              ),
            )
          else if (items.isEmpty)
            const SliverToBoxAdapter(child: Notice('Sonuç yok. Başka bir yazımla dene.', icon: Icons.search_off_rounded))
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
              sliver: SliverList.separated(
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) => Depth(child: Appear(index: i, child: _ResultRow(item: items[i]))),
              ),
            ),
        ],
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.item});
  final CatalogItem item;

  @override
  Widget build(BuildContext context) {
    final tag = 'search-${item.anime.key}';
    final a = item.anime;
    final meta = [
      if (a.kind.isNotEmpty) a.kind,
      if (a.year > 0) '${a.year}',
      if (a.epCount > 0) '${a.epCount} bölüm',
    ].join('  ·  ');
    return Pressable(
      scale: 0.97,
      onTap: () => openDetail(context, item, tag),
      child: Glass(
        radius: 20,
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          Hero(tag: tag, flightShuttleBuilder: posterShuttle, child: SizedBox(width: 60, height: 86, child: Poster(a.poster, radius: 11))),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
              if (a.altTitle.isNotEmpty)
                Text(a.altTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 6),
              Row(children: [
                if (item.score > 0) ...[
                  const Icon(Icons.star_rounded, size: 14, color: Tokens.warn),
                  const SizedBox(width: 3),
                  Text((item.score / 10).toStringAsFixed(1),
                      style: const TextStyle(fontSize: 13, color: Tokens.ink, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 10),
                ],
                Flexible(child: Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall)),
              ]),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: Tokens.faint),
        ]),
      ),
    );
  }
}
