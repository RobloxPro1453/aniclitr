import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';
import 'detail.dart';
import 'errors.dart';
import 'glass.dart';
import 'home.dart';
import 'motion.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  int _seg = 0;
  bool _searching = false;
  String _q = '';
  final _field = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    HapticFeedback.selectionClick();
    setState(() {
      _searching = !_searching;
      if (!_searching) {
        _q = '';
        _field.clear();
        _focus.unfocus();
      }
    });
    if (_searching) Future.delayed(const Duration(milliseconds: 60), _focus.requestFocus);
  }

  static const _segs = [
    ('izliyor', 'İzliyorum'),
    ('planlanan', 'Planlıyorum'),
    ('tamamlandı', 'Tamamladım'),
    ('fav', 'Favoriler'),
    ('', 'Tümü'),
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Library.instance,
      builder: (context, _) {
        final info = Library.instance.info;
        final f = _segs[_seg].$1;
        final q = _q.trim().toLowerCase();
        final items = info.items.where((i) {
          if (q.isNotEmpty && !i.title.toLowerCase().contains(q)) return false;
          if (f.isEmpty) return true;
          if (f == 'fav') return i.fav;
          return i.status == f;
        }).toList();
        final hours = info.seconds / 3600;
        return LargeTitlePage(
          title: 'Kitaplık',
          kicker: info.episodes > 0
              ? '${info.episodes} bölüm · ${hours >= 10 ? hours.toStringAsFixed(0) : hours.toStringAsFixed(1)} saat${info.streak > 1 ? ' · ${info.streak} gün seri' : ''}'
              : 'Senin köşen',
          glow: Tokens.accent2,
          onRefresh: Library.instance.refresh,
          trailing: GlassIcon(_searching ? Icons.close_rounded : Icons.search_rounded, onTap: _toggleSearch),
          below: Column(children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 380),
              curve: Tokens.ease,
              child: !_searching
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Glass(
                        radius: 100,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(children: [
                          const Icon(Icons.search_rounded, color: Tokens.sub, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _field,
                              focusNode: _focus,
                              onChanged: (v) => setState(() => _q = v),
                              textInputAction: TextInputAction.search,
                              style: const TextStyle(color: Tokens.ink, fontSize: 15),
                              cursorColor: Tokens.accent2,
                              decoration: const InputDecoration(
                                hintText: 'Kitaplıkta ara',
                                hintStyle: TextStyle(color: Tokens.faint),
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(vertical: 13),
                              ),
                            ),
                          ),
                        ]),
                      ),
                    ),
            ),
            _Segments(
              labels: [for (final s in _segs) s.$2],
              index: _seg,
              onChanged: (i) => setState(() => _seg = i),
            ),
          ]),
          slivers: [
            if (items.isEmpty)
              SliverToBoxAdapter(
                child: Notice(
                  q.isNotEmpty
                      ? '"${_q.trim()}" kitaplığında yok.'
                      : info.items.isEmpty
                      ? 'Listen boş.\nBir animenin sayfasındaki yer imi düğmesiyle ekle; izledikçe kendiliğinden güncellenir.'
                      : 'Bu bölümde anime yok.',
                  icon: Icons.collections_bookmark_outlined,
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(Tokens.pad, 4, Tokens.pad, 0),
                sliver: SliverList.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => Depth(child: Appear(index: i, child: _LibRow(item: items[i]))),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A segmented control whose selection is a glowing glass pill.
class _Segments extends StatelessWidget {
  const _Segments({required this.labels, required this.index, required this.onChanged});
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: labels.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final on = i == index;
          return Pressable(
            scale: 0.92,
            onTap: () {
              HapticFeedback.selectionClick();
              onChanged(i);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeOutBack,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(100),
                gradient:
                    on ? LinearGradient(colors: [Tokens.accent2.withValues(alpha: 0.55), Tokens.accent.withValues(alpha: 0.35)]) : null,
                color: on ? null : Colors.white.withValues(alpha: 0.07),
                border: Border.all(color: Colors.white.withValues(alpha: on ? 0.35 : 0.1)),
                boxShadow: on ? [BoxShadow(color: Tokens.accent2.withValues(alpha: 0.35), blurRadius: 16)] : null,
              ),
              child: Text(labels[i],
                  style: TextStyle(color: on ? Tokens.ink : Tokens.sub, fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
            ),
          );
        },
      ),
    );
  }
}

class _LibRow extends StatelessWidget {
  const _LibRow({required this.item});
  final LibItem item;

  @override
  Widget build(BuildContext context) {
    final tag = 'lib-${item.key}';
    final frac = item.epCount > 0 ? (item.watched / item.epCount).clamp(0.0, 1.0).toDouble() : 0.0;
    final progress =
        item.epCount > 0 ? '${item.watched} / ${item.epCount}' : (item.watched > 0 ? '${item.watched} / ?' : statusName(item.status));
    return Pressable(
      scale: 0.97,
      onTap: () => openDetail(context, CatalogItem.of(item.anime), tag),
      child: Glass(
        radius: 22,
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          Hero(
              tag: tag,
              flightShuttleBuilder: posterShuttle,
              child: SizedBox(width: 62, height: 88, child: Poster(item.poster, radius: 12))),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                    child: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium)),
                if (item.fav) const Icon(Icons.favorite_rounded, color: Tokens.bad, size: 16),
              ]),
              const SizedBox(height: 4),
              Text(progress, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 10),
              Bar(value: frac, height: 4, color: Tokens.accent2),
            ]),
          ),
          const SizedBox(width: 12),
          const Glass(radius: 100, padding: EdgeInsets.all(9), child: Icon(Icons.play_arrow_rounded, color: Tokens.ink)),
        ]),
      ),
    );
  }
}

/// Every error the app met, newest first; copy them to share.
void showErrorLog(BuildContext context) {
  showGlassSheet(
    context,
    (ctx) => ListenableBuilder(
      listenable: ErrorLog.instance,
      builder: (ctx, _) {
        final items = ErrorLog.instance.items;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 14, 6),
              child: Row(children: [
                Expanded(child: Text('Hata günlüğü', style: Theme.of(ctx).textTheme.titleMedium)),
                Pill('Kopyala',
                    icon: Icons.copy_rounded,
                    onTap: items.isEmpty
                        ? null
                        : () {
                            Clipboard.setData(ClipboardData(text: ErrorLog.instance.dump()));
                            toast(ctx, 'Kopyalandı');
                          }),
                const SizedBox(width: 8),
                Pill('Temizle', onTap: items.isEmpty ? null : ErrorLog.instance.clear),
              ]),
            ),
            if (items.isEmpty)
              const Notice('Hata yok.', icon: Icons.check_circle_outline_rounded)
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(color: Color(0x22FFFFFF), height: 18),
                  itemBuilder: (_, i) {
                    final e = items[i];
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${e.where} · ${e.when.hour.toString().padLeft(2, '0')}:${e.when.minute.toString().padLeft(2, '0')}',
                          style: const TextStyle(color: Tokens.faint, fontSize: 12)),
                      const SizedBox(height: 2),
                      SelectableText(e.message, style: const TextStyle(color: Tokens.ink, fontSize: 13.5)),
                    ]);
                  },
                ),
              ),
          ]),
        );
      },
    ),
  );
}
