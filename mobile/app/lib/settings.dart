import 'package:flutter/material.dart';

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
      glow: Tokens.accent,
      slivers: [
        if (s == null)
          const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(40), child: Center(child: Spinner(size: 20))))
        else ...[
          _group('İndirme kalitesi', [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final q in [('best', 'En iyi'), ('1080p', '1080p'), ('720p', '720p'), ('480p', '480p')])
                  Pill(q.$2, selected: s.dlQuality == q.$1, onTap: () => _save('dlQuality', q.$1)),
              ]),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text('Bir bölüm yaklaşık: 1080p ≈ 500 MB · 720p ≈ 250 MB · 480p ≈ 120 MB',
                  style: TextStyle(color: Tokens.faint, fontSize: 12)),
            ),
          ]),
          _group('Oynatıcı', [
            _toggle('Sonraki bölüme geç', 'Bölüm bitince 6 sn sonra sıradaki başlar', s.autoNext, (v) => _save('autoNext', v)),
            _toggle('Girişi kendiliğinden atla', 'Kaynak giriş müziğinin yerini biliyorsa', s.skipIntro, (v) => _save('skipIntro', v)),
          ]),
          _group('Altyazı boyutu', [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Wrap(spacing: 8, children: [
                for (final x in [(0.8, 'Küçük'), (1.0, 'Normal'), (1.25, 'Büyük'), (1.5, 'Çok büyük')])
                  Pill(x.$2, selected: (s.subScale - x.$1).abs() < 0.01, onTap: () => _save('subScale', x.$1)),
              ]),
            ),
          ]),
          _group('Uygulama', [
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
                onTap: () => showErrorLog(context),
              ),
            ),
          ]),
          _group('Hakkında', [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'aniclitr — açık kaynak (GPL-3.0). Animeler AniList kataloğundan aranır, Türkçe kaynaklardan oynatılır; '
                'izleme geçmişin ve indirdiklerin yalnız bu cihazda tutulur.',
                style: TextStyle(color: Tokens.sub, fontSize: 13, height: 1.45),
              ),
            ),
          ]),
        ],
      ],
    );
  }

  Widget _group(String title, List<Widget> children) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Tokens.pad, 18, Tokens.pad, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 8),
              child: Text(title.toUpperCase(),
                  style: const TextStyle(color: Tokens.faint, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1)),
            ),
            SizedBox(
              width: double.infinity,
              child: Glass(radius: 20, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children)),
            ),
          ]),
        ),
      );

  Widget _toggle(String t, String sub, bool v, ValueChanged<bool> onChanged) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t, style: const TextStyle(color: Tokens.ink, fontSize: 15.5)),
              Text(sub, style: const TextStyle(color: Tokens.faint, fontSize: 12)),
            ]),
          ),
          Switch.adaptive(value: v, activeTrackColor: Tokens.accent2, onChanged: onChanged),
        ]),
      );
}
