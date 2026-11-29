// Self-update: on start (and from Settings) ask GitHub for a newer release;
// download its APK in the background, then hand it to Android's installer.
import 'dart:async';

import 'package:flutter/material.dart';

import 'core.dart';
import 'errors.dart';
import 'glass.dart';

class Updater extends ChangeNotifier {
  Updater._();
  static final Updater instance = Updater._();

  UpdateInfo? info;
  bool dismissed = false;
  Timer? _poll;

  void dismiss() {
    dismissed = true;
    notifyListeners();
  }

  Future<void> check({bool force = false, bool loud = false}) async {
    try {
      info = await Core.instance.checkUpdate(force: force);
      notifyListeners();
      if (loud && !(info?.newer ?? false)) {
        final e = info?.error ?? '';
        _say(e.isNotEmpty ? 'Denetlenemedi: $e' : 'Güncelsin (${info?.current})');
      }
    } catch (e, st) {
      ErrorLog.instance.report(e, stack: st, where: 'Güncelleme', quiet: !loud);
    }
  }

  Future<void> start() async {
    try {
      info = await Core.instance.startUpdate();
      notifyListeners();
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(milliseconds: 600), (_) => _tick());
    } catch (e, st) {
      ErrorLog.instance.report(e, stack: st, where: 'Güncelleme');
    }
  }

  Future<void> _tick() async {
    try {
      info = await Core.instance.updateStatus();
      notifyListeners();
      final s = info!.state;
      if (s == 'hazir') {
        _poll?.cancel();
        await install();
      } else if (s == 'hata') {
        _poll?.cancel();
        ErrorLog.instance.report(info!.error, where: 'Güncelleme indirme');
      }
    } catch (e, st) {
      _poll?.cancel();
      ErrorLog.instance.report(e, stack: st, where: 'Güncelleme');
    }
  }

  Future<void> install() async {
    final path = info?.path ?? '';
    if (path.isEmpty) return;
    try {
      final r = await Native.installApk(path);
      if (r == 'izin') {
        _say('aniclitr\'a "bilinmeyen uygulamaları yükle" izni ver, sonra tekrar Güncelle\'ye dokun.');
      }
    } catch (e, st) {
      ErrorLog.instance.report(e, stack: st, where: 'Güncelleme kurulumu');
    }
  }

  void _say(String t) => messengerKey.currentState?.showSnackBar(SnackBar(
        content: Text(t),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 104),
      ));
}

/// The card on the home screen while a newer version waits.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Updater.instance,
      builder: (context, _) {
        final u = Updater.instance;
        final i = u.info;
        final show = i != null && i.newer && !u.dismissed;
        return AnimatedSize(
          duration: const Duration(milliseconds: 400),
          curve: Tokens.ease,
          child: !show
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(Tokens.pad, 0, Tokens.pad, 18),
                  child: Appear(
                    child: Glass(
                      radius: 22,
                      tint: 0.12,
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          const Icon(Icons.system_update_rounded, color: Tokens.accent),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text('Yeni sürüm: ${i.latest}',
                                style: const TextStyle(color: Tokens.ink, fontWeight: FontWeight.w700, fontSize: 16)),
                          ),
                          if (i.state != 'indiriliyor')
                            GestureDetector(
                              onTap: u.dismiss,
                              child: const Icon(Icons.close_rounded, color: Tokens.faint, size: 20),
                            ),
                        ]),
                        const SizedBox(height: 4),
                        Text('Şu an ${i.current} kullanıyorsun.', style: Theme.of(context).textTheme.bodySmall),
                        const SizedBox(height: 12),
                        if (i.state == 'indiriliyor') ...[
                          Bar(value: i.total > 0 ? i.done / i.total : 0, height: 5),
                          const SizedBox(height: 6),
                          Text('${fmtBytes(i.done)} / ${fmtBytes(i.total)}', style: Theme.of(context).textTheme.bodySmall),
                        ] else
                          Row(children: [
                            Pill(i.state == 'hazir' ? 'Kur' : 'Güncelle',
                                icon: Icons.download_rounded, selected: true, onTap: i.state == 'hazir' ? u.install : u.start),
                            if (i.state == 'hata') ...[
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(i.error,
                                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Tokens.bad, fontSize: 12)),
                              ),
                            ],
                          ]),
                      ]),
                    ),
                  ),
                ),
        );
      },
    );
  }
}
