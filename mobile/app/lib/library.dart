import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';
import 'errors.dart';
import 'detail.dart';
import 'glass.dart';
import 'home.dart';
import 'updater.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  String _filter = '';

  static const _filters = [
    ('', 'Tümü'),
    ('izliyor', 'İzliyorum'),
    ('planlanan', 'Planlıyorum'),
    ('tamamlandı', 'Tamamladım'),
    ('fav', 'Favoriler'),
    ('beklemede', 'Beklemede'),
    ('bırakıldı', 'Bıraktım'),
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Library.instance,
      builder: (context, _) {
        final info = Library.instance.info;
        final items = info.items.where((i) {
          if (_filter.isEmpty) return true;
          if (_filter == 'fav') return i.fav;
          return i.status == _filter;
        }).toList();
        return LargeTitlePage(
          title: 'Kitaplık',
          kicker: info.streak > 1 ? '${info.streak} gündür izliyorsun' : 'Senin köşen',
          glow: Tokens.accent2,
          onRefresh: Library.instance.refresh,
          trailing: GlassIcon(Icons.settings_rounded, onTap: () => showSettings(context)),
          slivers: [
            SliverToBoxAdapter(child: _Stats(info: info)),
            if (info.cont.isNotEmpty) ...[
              sectionTitle(context, 'Devam et'),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 150,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                    itemCount: info.cont.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (_, i) => Appear(index: i, child: ContinueCard(c: info.cont[i], width: 240)),
                  ),
                ),
              ),
            ],
            sectionTitle(context, 'Listem', trailing: Text('${info.items.length} anime', style: Theme.of(context).textTheme.bodySmall)),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                  itemCount: _filters.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final f = _filters[i];
                    final n = f.$1.isEmpty
                        ? info.items.length
                        : f.$1 == 'fav'
                            ? info.items.where((x) => x.fav).length
                            : info.items.where((x) => x.status == f.$1).length;
                    return Pill(n > 0 ? '${f.$2}  $n' : f.$2, selected: _filter == f.$1, onTap: () => setState(() => _filter = f.$1));
                  },
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
            if (items.isEmpty)
              SliverToBoxAdapter(
                child: Notice(
                  info.items.isEmpty
                      ? 'Listen boş.\nBir animenin sayfasındaki 🔖 ile ekle; izledikçe kendiliğinden güncellenir.'
                      : 'Bu bölümde anime yok.',
                  icon: Icons.collections_bookmark_outlined,
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 18,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.5,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => Appear(index: i % 9, child: _LibTile(item: items[i])),
                    childCount: items.length,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.info});
  final LibraryInfo info;

  @override
  Widget build(BuildContext context) {
    final hours = info.seconds / 3600;
    final tiles = [
      (Icons.movie_filter_rounded, '${info.episodes}', 'bölüm'),
      (Icons.schedule_rounded, hours >= 10 ? hours.toStringAsFixed(0) : hours.toStringAsFixed(1), 'saat'),
      (Icons.local_fire_department_rounded, '${info.streak}', 'gün seri'),
      (Icons.today_rounded, '${(info.today / 60).round()}', 'dk bugün'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tokens.pad, 4, Tokens.pad, 0),
      child: Row(children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Appear(
              index: i,
              child: Glass(
                radius: 18,
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
                child: Column(children: [
                  Icon(tiles[i].$1, size: 18, color: i == 2 && info.streak > 0 ? Tokens.warn : Tokens.sub),
                  const SizedBox(height: 6),
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: double.tryParse(tiles[i].$2) ?? 0.0),
                    duration: const Duration(milliseconds: 900),
                    curve: Tokens.ease,
                    builder: (_, v, __) => Text(
                      tiles[i].$2.contains('.') ? v.toStringAsFixed(1) : v.round().toString(),
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Tokens.ink),
                    ),
                  ),
                  Text(tiles[i].$3, style: const TextStyle(fontSize: 11, color: Tokens.faint)),
                ]),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}

class _LibTile extends StatelessWidget {
  const _LibTile({required this.item});
  final LibItem item;

  @override
  Widget build(BuildContext context) {
    final tag = 'lib-${item.key}';
    final frac = item.epCount > 0 ? item.watched / item.epCount : 0.0;
    return Pressable(
      onTap: () => openDetail(context, CatalogItem.of(item.anime), tag),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            Hero(tag: tag, child: Poster(item.poster)),
            if (item.fav)
              const Positioned(
                  top: 6, right: 6, child: Icon(Icons.favorite_rounded, color: Tokens.bad, size: 18, shadows: [Shadow(blurRadius: 8)])),
            Positioned(
              left: 6,
              bottom: 6,
              child: Glass(
                radius: 100,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child:
                    Text(statusName(item.status), style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Tokens.ink)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 6),
        if (item.epCount > 0) ...[Bar(value: frac, height: 3), const SizedBox(height: 6)],
        Text(item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Tokens.ink, height: 1.2)),
        if (item.epCount > 0) Text('${item.watched}/${item.epCount}', style: const TextStyle(fontSize: 11, color: Tokens.faint)),
      ]),
    );
  }
}

/// App settings in a glass sheet.
Future<void> showSettings(BuildContext context) async {
  Settings s;
  try {
    s = await Core.instance.settings();
  } catch (e) {
    if (context.mounted) toast(context, '$e');
    return;
  }
  if (!context.mounted) return;
  await showGlassSheet(
    context,
    (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
      Future<void> save(String k, Object v) async {
        setSheet(() => s = s.copy(k, v));
        try {
          s = await Core.instance.saveSettings(s);
        } catch (e, st) {
          ErrorLog.instance.report(e, stack: st, where: 'Ayarlar');
        }
      }

      Widget label(String t) => Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 10),
            child: Text(t, style: const TextStyle(color: Tokens.faint, fontWeight: FontWeight.w600, fontSize: 13)),
          );
      Widget toggle(String t, String sub, bool v, String k) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 4),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t, style: const TextStyle(color: Tokens.ink, fontSize: 15.5)),
                  Text(sub, style: const TextStyle(color: Tokens.faint, fontSize: 12)),
                ]),
              ),
              Switch.adaptive(value: v, activeTrackColor: Tokens.accent, onChanged: (x) => save(k, x)),
            ]),
          );
      return SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 0),
            child: Text('Ayarlar', style: Theme.of(ctx).textTheme.titleLarge),
          ),
          label('İNDİRME KALİTESİ'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final q in [('best', 'En iyi'), ('1080p', '1080p'), ('720p', '720p'), ('480p', '480p')])
                Pill(q.$2, selected: s.dlQuality == q.$1, onTap: () => save('dlQuality', q.$1)),
            ]),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(22, 8, 22, 0),
            child: Text('Bir bölüm yaklaşık: 1080p ≈ 500 MB · 720p ≈ 250 MB · 480p ≈ 120 MB',
                style: TextStyle(color: Tokens.faint, fontSize: 12)),
          ),
          label('OYNATICI'),
          toggle('Sonraki bölüme geç', 'Bölüm bitince 6 sn sonra sıradaki başlar', s.autoNext, 'autoNext'),
          toggle('Girişi kendiliğinden atla', 'Kaynak giriş müziğinin yerini biliyorsa', s.skipIntro, 'skipIntro'),
          label('ALTYAZI BOYUTU'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Wrap(spacing: 8, children: [
              for (final x in [(0.8, 'Küçük'), (1.0, 'Normal'), (1.25, 'Büyük'), (1.5, 'Çok büyük')])
                Pill(x.$2, selected: (s.subScale - x.$1).abs() < 0.01, onTap: () => save('subScale', x.$1)),
            ]),
          ),
          label('UYGULAMA'),
          ListenableBuilder(
            listenable: Updater.instance,
            builder: (_, __) {
              final i = Updater.instance.info;
              return SheetRow(
                label: 'Güncellemeleri denetle',
                icon: Icons.system_update_rounded,
                detail: i == null ? '' : (i.newer ? '${i.latest} hazır' : 'sürüm ${i.current}'),
                onTap: () async {
                  await Updater.instance.check(force: true, loud: true);
                  if (Updater.instance.info?.newer ?? false) {
                    Updater.instance.dismissed = false;
                    Updater.instance.start();
                  }
                },
              );
            },
          ),
          ListenableBuilder(
            listenable: ErrorLog.instance,
            builder: (_, __) => SheetRow(
              label: 'Hata günlüğü',
              icon: Icons.bug_report_outlined,
              detail: '${ErrorLog.instance.items.length}',
              onTap: () => showErrorLog(ctx),
            ),
          ),
          label('HAKKINDA'),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 22),
            child: Text(
              'aniclitr — açık kaynak (GPL-3.0). Animeler AniList kataloğundan aranır, Türkçe kaynaklardan oynatılır; '
              'izleme geçmişin ve indirdiklerin yalnız bu telefonda tutulur.',
              style: TextStyle(color: Tokens.sub, fontSize: 13, height: 1.4),
            ),
          ),
        ]),
      );
    }),
  );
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
