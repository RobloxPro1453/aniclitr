import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';
import 'detail.dart';
import 'glass.dart';
import 'motion.dart';
import 'player.dart';

class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Downloads.instance,
      builder: (context, _) {
        final info = Downloads.instance.info;
        final active = info.jobs.where((j) => j.isActive || j.isQueued).toList()
          ..sort((a, b) => (b.isActive ? 1 : 0) - (a.isActive ? 1 : 0));
        final failed = info.jobs.where((j) => j.isFailed).toList();
        final groups = <String, List<Job>>{};
        for (final j in info.jobs.where((j) => j.isDone)) {
          groups.putIfAbsent(j.animeKey, () => []).add(j);
        }
        final shows = groups.values.toList()..sort((a, b) => _latest(b).compareTo(_latest(a)));
        final empty = active.isEmpty && failed.isEmpty && shows.isEmpty;
        return LargeTitlePage(
          title: 'İndirilenler',
          kicker: info.total > 0 ? '${fmtBytes(info.free)} boş alan' : 'İnternetsiz izle',
          glow: Tokens.good,
          onRefresh: Downloads.instance.refresh,
          slivers: [
            if (info.total > 0) SliverToBoxAdapter(child: _StorageCard(info: info)),
            if (empty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: Notice(
                    'Henüz indirme yok.\nBir animenin sayfasında ↓ düğmesine dokun ya da bölüme uzun bas; '
                    'inenler burada, internet olmadan da oynar.',
                    icon: Icons.download_for_offline_outlined,
                  ),
                ),
              ),
            if (active.isNotEmpty) ...[
              sectionTitle(context, 'İniyor', trailing: Text('${active.length} bölüm', style: Theme.of(context).textTheme.bodySmall)),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                sliver: SliverList.separated(
                  itemCount: active.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => Depth(child: Appear(index: i, child: _ActiveRow(job: active[i]))),
                ),
              ),
            ],
            if (failed.isNotEmpty) ...[
              sectionTitle(context, 'İnemeyenler',
                  trailing: Pill('Hepsini dene', icon: Icons.refresh_rounded, onTap: () {
                    for (final j in failed) {
                      Downloads.instance.act('retry', id: j.id);
                    }
                  })),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                sliver: SliverList.separated(
                  itemCount: failed.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => Appear(index: i, child: _FailedRow(job: failed[i])),
                ),
              ),
            ],
            if (shows.isNotEmpty) ...[
              sectionTitle(context, 'Telefonumda'),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 14,
                    childAspectRatio: 0.66,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => Appear(index: i, child: _ShowCard(jobs: shows[i])),
                    childCount: shows.length,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  static DateTime _latest(List<Job> js) => js.map((j) => j.finished).reduce((a, b) => a.isAfter(b) ? a : b);
}

class _StorageCard extends StatelessWidget {
  const _StorageCard({required this.info});
  final DownloadsInfo info;

  @override
  Widget build(BuildContext context) {
    final total = info.total.toDouble();
    final usedAll = (total - info.free).clamp(0, total);
    final mine = info.used.toDouble().clamp(0, usedAll);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tokens.pad, 4, Tokens.pad, 0),
      child: Appear(
        child: Glass(
          radius: 22,
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.sd_storage_rounded, color: Tokens.sub, size: 20),
              const SizedBox(width: 8),
              const Expanded(child: Text('Depolama', style: TextStyle(color: Tokens.ink, fontWeight: FontWeight.w600))),
              Text('${fmtBytes(info.free)} boş / ${fmtBytes(info.total)}', style: Theme.of(context).textTheme.bodySmall),
            ]),
            const SizedBox(height: 14),
            LayoutBuilder(builder: (_, c) {
              final w = c.maxWidth;
              return ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  height: 10,
                  child: Stack(children: [
                    const Positioned.fill(child: ColoredBox(color: Color(0x1FFFFFFF))),
                    TweenAnimationBuilder<double>(
                      tween: Tween(end: total <= 0 ? 0.0 : usedAll / total),
                      duration: const Duration(milliseconds: 900),
                      curve: Tokens.ease,
                      builder: (_, v, __) => Container(width: w * v, color: Colors.white.withValues(alpha: 0.28)),
                    ),
                    TweenAnimationBuilder<double>(
                      tween: Tween(end: total <= 0 ? 0.0 : mine / total),
                      duration: const Duration(milliseconds: 1100),
                      curve: Tokens.ease,
                      builder: (_, v, __) => Container(
                        width: w * v,
                        decoration: const BoxDecoration(gradient: LinearGradient(colors: [Tokens.good, Tokens.accent])),
                      ),
                    ),
                  ]),
                ),
              );
            }),
            const SizedBox(height: 10),
            Row(children: [
              _dot(Tokens.good),
              Text('aniclitr ${fmtBytes(info.used)}', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(width: 14),
              _dot(Colors.white.withValues(alpha: 0.4)),
              Text('diğer', style: Theme.of(context).textTheme.bodySmall),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _dot(Color c) => Container(
        width: 8,
        height: 8,
        margin: const EdgeInsets.only(right: 6),
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
      );
}

String _epLine(Job j) => '${j.season > 1 ? '${j.season}. sezon · ' : ''}${j.epLabelText}. bölüm';

class _ActiveRow extends StatelessWidget {
  const _ActiveRow({required this.job});
  final Job job;

  @override
  Widget build(BuildContext context) {
    final status = job.isQueued
        ? 'Sırada'
        : job.state == 'hazırlanıyor'
            ? 'Bağlantı hazırlanıyor…'
            : [
                '%${(job.frac * 100).round()}',
                if (job.total > 0) '${fmtBytes(job.done)} / ${fmtBytes(job.total)}',
                if (job.speed > 0) '${fmtBytes(job.speed)}/sn',
                if (job.eta > 0) fmtEta(job.eta),
              ].join('  ·  ');
    return Glass(
      radius: 20,
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        SizedBox(width: 46, height: 64, child: Poster(job.poster, radius: 10)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(job.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
            Text(_epLine(job), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            Bar(value: job.isQueued ? 0 : job.frac, height: 4, color: Tokens.good),
            const SizedBox(height: 6),
            Text(status, style: const TextStyle(fontSize: 12, color: Tokens.sub)),
          ]),
        ),
        const SizedBox(width: 6),
        GlassIcon(Icons.close_rounded, size: 18, pad: 8, onTap: () => Downloads.instance.act('cancel', id: job.id)),
      ]),
    );
  }
}

class _FailedRow extends StatelessWidget {
  const _FailedRow({required this.job});
  final Job job;

  @override
  Widget build(BuildContext context) {
    return Glass(
      radius: 20,
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        SizedBox(width: 46, height: 64, child: Poster(job.poster, radius: 10)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(job.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
            Text(_epLine(job), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            Text(job.error, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Tokens.bad)),
          ]),
        ),
        GlassIcon(Icons.refresh_rounded, size: 18, pad: 8, onTap: () => Downloads.instance.act('retry', id: job.id)),
        const SizedBox(width: 6),
        GlassIcon(Icons.delete_outline_rounded,
            size: 18, pad: 8, color: Tokens.bad, onTap: () => Downloads.instance.act('remove', id: job.id)),
      ]),
    );
  }
}

class _ShowCard extends StatelessWidget {
  const _ShowCard({required this.jobs});
  final List<Job> jobs;

  @override
  Widget build(BuildContext context) {
    final j = jobs.first;
    final size = jobs.fold<int>(0, (s, x) => s + x.total);
    final tag = 'dl-${j.animeKey}';
    return Pressable(
      onTap: () => Navigator.of(context)
          .push(ElasticRoute(origin: rectOf(context), builder: (_) => ShowDownloadsPage(animeKey: j.animeKey, heroTag: tag))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            Hero(tag: tag, flightShuttleBuilder: posterShuttle, child: Poster(j.poster, radius: 18)),
            Positioned(
              left: 8,
              bottom: 8,
              child: Glass(
                radius: 100,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.offline_pin_rounded, size: 14, color: Tokens.good),
                  const SizedBox(width: 5),
                  Text('${jobs.length} bölüm', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Tokens.ink)),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(j.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, color: Tokens.ink)),
        Text(fmtBytes(size), style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}

/// One anime's downloaded episodes: play offline, swipe to delete.
class ShowDownloadsPage extends StatelessWidget {
  const ShowDownloadsPage({super.key, required this.animeKey, required this.heroTag});
  final String animeKey;
  final String heroTag;

  Future<bool> _confirm(BuildContext context, String what) async {
    final ok = await showGlassSheet<bool>(
      context,
      (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 4),
          child: Text('$what silinsin mi?', style: Theme.of(ctx).textTheme.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
          child: Text('Dosya telefondan kalıcı olarak silinir; tekrar izlemek için yeniden indirmen gerekir.',
              style: Theme.of(ctx).textTheme.bodySmall, textAlign: TextAlign.center),
        ),
        SheetRow(label: 'Sil', icon: Icons.delete_rounded, color: Tokens.bad, onTap: () => Navigator.pop(ctx, true)),
        SheetRow(label: 'Vazgeç', icon: Icons.close_rounded, onTap: () => Navigator.pop(ctx, false)),
        const SizedBox(height: 8),
      ]),
    );
    return ok ?? false;
  }

  void _play(BuildContext context, List<Job> jobs, int i) {
    final first = jobs.first;
    final eps = [for (final j in jobs) j.ep];
    final locals = {for (final j in jobs) j.ep.key: j.local};
    Navigator.of(context)
        .push(PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 400),
          pageBuilder: (_, __, ___) => PlayerPage(
            anime: first.anime,
            catalog: first.anime,
            title: first.title,
            episodes: eps,
            index: i,
            first: Play.local(jobs[i].local),
            locals: locals,
          ),
          transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
        ))
        .then((_) => Library.instance.refresh());
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: ListenableBuilder(
        listenable: Downloads.instance,
        builder: (context, _) {
          final jobs = Downloads.instance.info.jobs.where((j) => j.animeKey == animeKey && j.isDone).toList()
            ..sort((a, b) => a.season != b.season ? a.season - b.season : a.episode.abs() - b.episode.abs());
          if (jobs.isEmpty) {
            return Ambient(
              child: Stack(children: [
                const Notice('Bu animeden indirilmiş bölüm kalmadı.', icon: Icons.inbox_rounded),
                Positioned(
                    top: top + 8,
                    left: 14,
                    child: GlassIcon(Icons.arrow_back_ios_new_rounded, size: 18, onTap: () => Navigator.pop(context))),
              ]),
            );
          }
          final j = jobs.first;
          final size = jobs.fold<int>(0, (s, x) => s + x.total);
          return Ambient(
            color: Tokens.good,
            child: Stack(children: [
              CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(Tokens.pad, top + 70, Tokens.pad, 18),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Hero(
                            tag: heroTag,
                            flightShuttleBuilder: posterShuttle,
                            child: SizedBox(width: 104, height: 148, child: Poster(j.poster))),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(j.title, style: Theme.of(context).textTheme.titleLarge, maxLines: 3, overflow: TextOverflow.ellipsis),
                            const SizedBox(height: 6),
                            Text('${jobs.length} bölüm · ${fmtBytes(size)} · ${sourceName(j.source)}',
                                style: Theme.of(context).textTheme.bodySmall),
                            const SizedBox(height: 12),
                            Row(children: [
                              Pill('Oynat', icon: Icons.play_arrow_rounded, selected: true, onTap: () => _play(context, jobs, 0)),
                              const SizedBox(width: 8),
                              Pill('Tümünü sil', icon: Icons.delete_outline_rounded, color: Tokens.bad, onTap: () async {
                                if (await _confirm(context, 'Bu animenin ${jobs.length} bölümü')) {
                                  await Downloads.instance.act('removeAnime', key: animeKey);
                                }
                              }),
                            ]),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: Tokens.pad),
                    sliver: SliverList.separated(
                      itemCount: jobs.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final x = jobs[i];
                        return Appear(
                          index: i,
                          child: Dismissible(
                            key: ValueKey(x.id),
                            direction: DismissDirection.endToStart,
                            confirmDismiss: (_) => _confirm(context, '${x.epLabelText}. bölüm'),
                            onDismissed: (_) {
                              HapticFeedback.mediumImpact();
                              Downloads.instance.act('remove', id: x.id);
                            },
                            background: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 24),
                              decoration: BoxDecoration(color: Tokens.bad.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(18)),
                              child: const Icon(Icons.delete_rounded, color: Colors.white),
                            ),
                            child: Pressable(
                              scale: 0.98,
                              onTap: () => _play(context, jobs, i),
                              child: Glass(
                                radius: 18,
                                padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                                child: Row(children: [
                                  SizedBox(
                                    width: 34,
                                    child: Text(x.epLabelText,
                                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Tokens.ink)),
                                  ),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(x.epTitle.isNotEmpty ? x.epTitle : _epLine(x),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(color: Tokens.ink, fontWeight: FontWeight.w500)),
                                      Text(
                                        [
                                          fmtBytes(x.total),
                                          if (x.quality.isNotEmpty) x.quality,
                                          if (x.fansub.isNotEmpty) x.fansub,
                                          if (x.subs.isNotEmpty) 'altyazılı'
                                        ].join(' · '),
                                        style: Theme.of(context).textTheme.bodySmall,
                                      ),
                                    ]),
                                  ),
                                  const Icon(Icons.play_circle_fill_rounded, color: Tokens.ink, size: 30),
                                ]),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 60)),
                ],
              ),
              Positioned(
                top: top + 8,
                left: 14,
                child: GlassIcon(Icons.arrow_back_ios_new_rounded, size: 18, onTap: () => Navigator.pop(context)),
              ),
            ]),
          );
        },
      ),
    );
  }
}
