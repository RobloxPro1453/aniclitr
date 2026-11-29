// Choose the fansub, the server and the quality of an episode by hand.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';
import 'errors.dart';
import 'glass.dart';

class PickResult {
  PickResult(this.play, this.fansub);
  final Play play;
  final String fansub;
}

/// Opens the picker; resolves to the chosen stream, or null if dismissed.
Future<PickResult?> pickSource(BuildContext context, Anime anime, Episode ep, {String current = ''}) {
  return showGlassSheet<PickResult>(context, (ctx) => _Picker(anime: anime, ep: ep, current: current));
}

class _Picker extends StatefulWidget {
  const _Picker({required this.anime, required this.ep, required this.current});
  final Anime anime;
  final Episode ep;
  final String current;

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  List<VariantChoice>? _vs;
  Object? _error;
  int _busy = -1; // variant being opened
  int _open = -1; // variant whose qualities are shown
  List<String> _qualities = const [];
  final Map<int, String> _failed = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _vs = null;
      _error = null;
    });
    try {
      final vs = await Core.instance.variants(widget.anime, widget.ep);
      if (mounted) setState(() => _vs = vs);
    } catch (e, st) {
      ErrorLog.instance.report(e, stack: st, where: 'Kaynak listesi', quiet: true);
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _choose(int i, {String quality = ''}) async {
    final v = _vs![i];
    setState(() => _busy = i);
    try {
      final (qs, play) = await Core.instance.resolve(widget.anime, v, quality: quality);
      if (!mounted) return;
      // several qualities and none chosen yet: show them first
      if (qs.length > 1 && quality.isEmpty) {
        HapticFeedback.selectionClick();
        setState(() {
          _busy = -1;
          _open = i;
          _qualities = qs;
        });
        return;
      }
      Navigator.pop(context, PickResult(play, v.fansub));
    } catch (e) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      setState(() {
        _busy = -1;
        _failed[i] = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final vs = _vs;
    final groups = <String, List<int>>{};
    if (vs != null) {
      for (var i = 0; i < vs.length; i++) {
        groups.putIfAbsent(vs[i].fansub, () => []).add(i);
      }
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.78),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 2),
          child: Text('${widget.ep.label}. bölüm · kaynak seç', style: tt.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
          child: Text('Çeviri grubunu, sunucuyu ve kaliteyi sen seç', style: tt.bodySmall),
        ),
        if (_error != null)
          Notice('$_error', onRetry: _load)
        else if (vs == null)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: Spinner(size: 22)))
        else if (vs.isEmpty)
          const Notice('Bu bölüm için kaynak yok.', icon: Icons.inbox_rounded)
        else
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
              children: [
                for (final g in groups.entries) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
                    child: Row(children: [
                      Expanded(
                        child: Text(g.key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: g.key == widget.current ? Tokens.accent : Tokens.ink, fontWeight: FontWeight.w700, fontSize: 15)),
                      ),
                      if (g.key == widget.current) const Pill('şu an', color: Tokens.accent),
                      const SizedBox(width: 6),
                      _langPill(vs[g.value.first]),
                    ]),
                  ),
                  for (final i in g.value) _row(i, vs[i]),
                ],
              ],
            ),
          ),
      ]),
    );
  }

  Widget _langPill(VariantChoice v) {
    final lang = v.lang == 'tr'
        ? 'Türkçe'
        : v.lang == 'en'
            ? 'İngilizce'
            : v.lang.isEmpty
                ? 'altyazı'
                : v.lang;
    return Pill(v.dub ? '$lang dublaj' : lang, color: v.lang == 'tr' ? Tokens.good : null);
  }

  Widget _row(int i, VariantChoice v) {
    final failed = _failed[i];
    final open = _open == i;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Pressable(
        scale: 0.98,
        onTap: _busy >= 0 ? null : () => _choose(i),
        child: Glass(
          radius: 16,
          tint: open ? 0.14 : 0.07,
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.dns_rounded, size: 18, color: failed != null ? Tokens.bad : Tokens.sub),
              const SizedBox(width: 10),
              Expanded(child: Text(v.host, style: const TextStyle(color: Tokens.ink, fontWeight: FontWeight.w600))),
              if (_busy == i)
                const Spinner()
              else
                Icon(failed != null ? Icons.refresh_rounded : Icons.play_arrow_rounded, color: Tokens.sub),
            ]),
            if (failed != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(failed, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Tokens.bad, fontSize: 12)),
              ),
            AnimatedSize(
              duration: const Duration(milliseconds: 280),
              curve: Tokens.ease,
              child: open
                  ? Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final q in _qualities)
                          Pill(q.isEmpty ? 'otomatik' : q, icon: Icons.hd_rounded, onTap: () => _choose(i, quality: q)),
                      ]),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ]),
        ),
      ),
    );
  }
}
