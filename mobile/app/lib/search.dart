import 'dart:async';

import 'package:flutter/material.dart';

import 'core.dart';
import 'glass.dart';
import 'home.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _text = TextEditingController();
  Timer? _debounce;
  List<CatalogItem>? _items;
  Object? _error;
  bool _busy = false;
  int _gen = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(q));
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

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final items = _items;
    return Ambient(
      color: Tokens.accent2,
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(Tokens.pad, top + 18, Tokens.pad, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Ara', style: Theme.of(context).textTheme.displaySmall),
                  const SizedBox(height: 14),
                  Glass(
                    radius: 16,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(children: [
                      const Icon(Icons.search_rounded, color: Tokens.faint, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _text,
                          onChanged: _changed,
                          onSubmitted: _run,
                          textInputAction: TextInputAction.search,
                          cursorColor: Tokens.accent,
                          style: const TextStyle(fontSize: 17, color: Tokens.ink),
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            hintText: 'Anime adı',
                            hintStyle: TextStyle(color: Tokens.faint),
                            contentPadding: EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                      ),
                      AnimatedOpacity(
                        opacity: _busy ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                        ),
                      ),
                    ]),
                  ),
                ]),
              ),
            ),
            if (_error != null)
              SliverFillRemaining(hasScrollBody: false, child: Notice('$_error', onRetry: () => _run(_text.text)))
            else if (items == null)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Notice('Bütün animeler AniList kataloğundan aranır;\nizlerken en iyi Türkçe kaynak seçilir.',
                    icon: Icons.travel_explore_rounded),
              )
            else if (items.isEmpty)
              const SliverFillRemaining(
                  hasScrollBody: false, child: Notice('Sonuç yok.', icon: Icons.search_off_rounded))
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(Tokens.pad, 0, Tokens.pad, 120),
                sliver: SliverList.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => _ResultRow(item: items[i], index: i),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.item, required this.index});
  final CatalogItem item;
  final int index;

  @override
  Widget build(BuildContext context) {
    final tag = 'search-${item.anime.key}';
    final a = item.anime;
    final meta = [
      if (a.kind.isNotEmpty) a.kind,
      if (a.year > 0) '${a.year}',
      if (a.epCount > 0) '${a.epCount} bölüm',
      if (item.score > 0) '★ ${(item.score / 10).toStringAsFixed(1)}',
    ].join('  ·  ');
    // rows rise in one after another
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + (index.clamp(0, 8) * 45)),
      curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 18 * (1 - t)), child: child),
      ),
      child: Pressable(
        scale: 0.98,
        onTap: () => openDetail(context, item, tag),
        child: Glass(
          radius: 18,
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            Hero(tag: tag, child: SizedBox(width: 58, height: 82, child: Poster(a.poster, radius: 10))),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                if (a.altTitle.isNotEmpty)
                  Text(a.altTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 6),
                Text(meta, style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: Tokens.faint),
          ]),
        ),
      ),
    );
  }
}
