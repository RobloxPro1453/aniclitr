import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';
import 'errors.dart';
import 'glass.dart';
import 'library.dart' show showErrorLog;
import 'updater.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Settings? _s;

  static const _qualities = ['best', '1080p', '720p', '480p'];
  static const _subScales = [0.8, 1.0, 1.25, 1.5];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await guard('Ayarlar', () => Core.instance.settings(), quiet: true);
    if (mounted && s != null) setState(() => _s = s);
  }

  Future<void> _save(String k, Object v) async {
    final s = _s;
    if (s == null) return;
    setState(() => _s = s.copy(k, v));
    final saved = await guard('Ayarlar', () => Core.instance.saveSettings(_s!));
    if (mounted && saved != null) setState(() => _s = saved);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return LargeTitlePage(
      title: 'Ayarlar',
      kicker: 'aniclitr',
      glow: Tokens.accent2,
      slivers: [
        const SliverToBoxAdapter(child: _AppCard()),
        if (s == null)
          const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(40), child: Center(child: Spinner(size: 20))))
        else ...[
          _group('İndirme', [
            _row(Icons.high_quality_rounded, const Color(0xFF5B8CFF), 'Kalite', 'Bölüm başına ${_size(s.dlQuality)}'),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: _Seg(
                labels: const ['En iyi', '1080p', '720p', '480p'],
                index: _qualities.indexOf(s.dlQuality).clamp(0, 3).toInt(),
                onChanged: (i) => _save('dlQuality', _qualities[i]),
              ),
            ),
          ]),
          _group('Oynatıcı', [
            _row(Icons.skip_next_rounded, const Color(0xFF34C77B), 'Sonraki bölüme geç', 'Bölüm bitince 6 sn sonra sıradaki başlar',
                trailing: _switch(s.autoNext, (v) => _save('autoNext', v))),
            _divider(),
            _row(Icons.fast_forward_rounded, const Color(0xFFFF9F43), 'Girişi atla', 'Kaynak giriş müziğinin yerini biliyorsa',
                trailing: _switch(s.skipIntro, (v) => _save('skipIntro', v))),
          ]),
          _group('Altyazı', [
            _row(Icons.closed_caption_rounded, const Color(0xFFB792FF), 'Yazı boyutu', null),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: _Seg(
                labels: const ['Küçük', 'Normal', 'Büyük', 'Çok büyük'],
                index: _subIndex(s.subScale),
                onChanged: (i) => _save('subScale', _subScales[i]),
              ),
            ),
            // a live sample of the chosen size over a dark frame
            Container(
              margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              height: 78,
              alignment: Alignment.bottomCenter,
              padding: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: const LinearGradient(colors: [Color(0xFF1B2036), Color(0xFF2B1F3D)]),
              ),
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 260),
                curve: Tokens.ease,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15 * s.subScale,
                  fontWeight: FontWeight.w600,
                  shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
                ),
                child: const Text('Altyazı böyle görünecek'),
              ),
            ),
          ]),
          _group('Uygulama', [
            ListenableBuilder(
              listenable: Updater.instance,
              builder: (_, __) {
                final i = Updater.instance.info;
                return _row(
                  Icons.system_update_rounded,
                  const Color(0xFF2DB7F5),
                  'Güncellemeleri denetle',
                  i == null ? null : (i.newer ? '${i.latest} indirilmeye hazır' : 'En güncel sürümdesin'),
                  trailing: const Icon(Icons.chevron_right_rounded, color: Tokens.faint),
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
            _divider(),
            ListenableBuilder(
              listenable: ErrorLog.instance,
              builder: (_, __) {
                final n = ErrorLog.instance.items.length;
                return _row(
                  Icons.bug_report_rounded,
                  const Color(0xFFFF6B7A),
                  'Hata günlüğü',
                  n == 0 ? 'Temiz' : '$n kayıt',
                  trailing: const Icon(Icons.chevron_right_rounded, color: Tokens.faint),
                  onTap: () => showErrorLog(context),
                );
              },
            ),
          ]),
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(Tokens.pad + 6, 22, Tokens.pad + 6, 0),
              child: Text(
                'aniclitr açık kaynaktır (GPL-3.0). Animeler AniList kataloğundan aranır, Türkçe kaynaklardan oynatılır; '
                'izleme geçmişin ve indirdiklerin yalnız bu cihazda tutulur.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Tokens.faint, fontSize: 12, height: 1.5),
              ),
            ),
          ),
        ],
      ],
    );
  }

  int _subIndex(double v) {
    var best = 1;
    for (var i = 0; i < _subScales.length; i++) {
      if ((_subScales[i] - v).abs() < (_subScales[best] - v).abs()) best = i;
    }
    return best;
  }

  String _size(String q) => switch (q) {
        '1080p' => '≈ 500 MB',
        '720p' => '≈ 250 MB',
        '480p' => '≈ 120 MB',
        _ => 'kaynağın en iyisi (≈ 500 MB)',
      };

  Widget _group(String title, List<Widget> children) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Tokens.pad, 22, Tokens.pad, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 8),
              child: Text(upperTr(title),
                  style: const TextStyle(color: Tokens.faint, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
            ),
            SizedBox(
              width: double.infinity,
              child: Glass(radius: 22, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children)),
            ),
          ]),
        ),
      );

  Widget _divider() => const Padding(
        padding: EdgeInsets.only(left: 64),
        child: Divider(height: 1, thickness: 0.5, color: Color(0x1FFFFFFF)),
      );

  Widget _switch(bool v, ValueChanged<bool> onChanged) =>
      Switch.adaptive(value: v, activeTrackColor: Tokens.accent2, onChanged: onChanged);

  Widget _row(IconData icon, Color color, String title, String? sub, {Widget? trailing, VoidCallback? onTap}) {
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(children: [
        _Tile(icon: icon, color: color),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: const TextStyle(color: Tokens.ink, fontSize: 15.5, fontWeight: FontWeight.w600)),
            if (sub != null) ...[
              const SizedBox(height: 2),
              Text(sub, style: const TextStyle(color: Tokens.faint, fontSize: 12.5)),
            ],
          ]),
        ),
        if (trailing != null) trailing,
      ]),
    );
    return onTap == null ? body : Pressable(scale: 0.98, onTap: onTap, child: body);
  }
}

/// A rounded square with a gradient and a white glyph, like iOS settings.
class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(color, Colors.white, 0.18)!, color],
          ),
          boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 3))],
        ),
        child: Icon(icon, size: 20, color: Colors.white),
      );
}

/// A segmented control with a sliding glass thumb.
class _Seg extends StatelessWidget {
  const _Seg({required this.labels, required this.index, required this.onChanged});
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(100),
        color: Colors.black.withValues(alpha: 0.25),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth / labels.length;
        return Stack(children: [
          AnimatedPositioned(
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutBack,
            left: w * index,
            width: w,
            top: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(100),
                gradient: LinearGradient(colors: [Tokens.accent2.withValues(alpha: 0.6), Tokens.accent.withValues(alpha: 0.4)]),
                border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                boxShadow: [BoxShadow(color: Tokens.accent2.withValues(alpha: 0.3), blurRadius: 12)],
              ),
            ),
          ),
          Row(children: [
            for (var i = 0; i < labels.length; i++)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (i == index) return;
                    HapticFeedback.selectionClick();
                    onChanged(i);
                  },
                  child: Center(
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 220),
                      style: TextStyle(
                        color: i == index ? Tokens.ink : Tokens.sub,
                        fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                        fontSize: 13,
                      ),
                      child: Text(labels[i], maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
                    ),
                  ),
                ),
              ),
          ]),
        ]);
      }),
    );
  }
}

/// The card on top: the app's mark, its version and what you have watched.
class _AppCard extends StatelessWidget {
  const _AppCard();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tokens.pad, 6, Tokens.pad, 0),
      child: ListenableBuilder(
        listenable: Listenable.merge([Library.instance, Updater.instance]),
        builder: (context, _) {
          final info = Library.instance.info;
          final version = Updater.instance.info?.current ?? '';
          final hours = info.seconds / 3600;
          return Glass(
            radius: 26,
            padding: const EdgeInsets.all(18),
            child: Column(children: [
              Row(children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Tokens.accent2, Tokens.accent],
                    ),
                    boxShadow: [BoxShadow(color: Tokens.accent2.withValues(alpha: 0.5), blurRadius: 20, offset: const Offset(0, 6))],
                  ),
                  alignment: Alignment.center,
                  child: const Text('A', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: Colors.white)),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('aniclitr', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 2),
                    Text(version.isEmpty ? 'Türkçe altyazılı anime' : 'Sürüm $version',
                        style: const TextStyle(color: Tokens.sub, fontSize: 13)),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              Row(children: [
                _stat('${info.episodes}', 'bölüm'),
                _stat(hours >= 10 ? hours.toStringAsFixed(0) : hours.toStringAsFixed(1), 'saat'),
                _stat('${info.items.length}', 'anime'),
                _stat('${info.streak}', 'gün seri'),
              ]),
            ]),
          );
        },
      ),
    );
  }

  Widget _stat(String v, String label) => Expanded(
        child: Column(children: [
          Text(v, style: const TextStyle(color: Tokens.ink, fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(color: Tokens.faint, fontSize: 11.5)),
        ]),
      );
}
