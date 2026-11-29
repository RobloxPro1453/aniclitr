// The phone's link to the Go engine: start it once over a platform channel,
// then talk JSON to it on its loopback port.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

import 'errors.dart';

int _int(Object? v) => (v as num?)?.toInt() ?? 0;
double _dbl(Object? v) => (v as num?)?.toDouble() ?? 0;
String _str(Object? v) => v as String? ?? '';
Map<String, dynamic> _map(Object? v) => (v as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
List<dynamic> _list(Object? v) => (v as List?) ?? const [];

/// "s:e", the key the engine uses for an episode.
String epKey(int season, int ep) => '$season:$ep';

/// 12 → "12", -1250 → "12.5" (in-between episodes are stored negative).
String epLabel(int n) {
  if (n >= 0) return '$n';
  final v = -n / 100;
  return v == v.roundToDouble() ? '${v.toInt()}' : '$v';
}

String fmtBytes(num b) {
  if (b <= 0) return '0 MB';
  if (b < 1 << 20) return '< 1 MB';
  if (b < 1 << 30) return '${(b / (1 << 20)).toStringAsFixed(0)} MB';
  return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
}

String fmtDuration(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

String fmtEta(int secs) {
  if (secs <= 0) return '';
  if (secs < 60) return '$secs sn';
  if (secs < 3600) return '${secs ~/ 60} dk';
  return '${secs ~/ 3600} sa ${(secs % 3600) ~/ 60} dk';
}

class Anime {
  Anime(this.raw);
  final Map<String, dynamic> raw;

  String get source => _str(raw['Source']);
  String get id => _str(raw['ID']);
  String get title => _str(raw['Title']);
  String get altTitle => _str(raw['AltTitle']);
  String get poster => _str(raw['Poster']);
  String get description => _str(raw['Description']);
  String get kind => _str(raw['Kind']);
  int get year => _int(raw['Year']);
  int get malId => _int(raw['MalID']);
  int get epCount => _int(raw['EpCount']);
  List<String> get genres => _list(raw['Genres']).cast<String>();
  List<Season> get seasons => _list(raw['Seasons']).map((e) => Season(_map(e))).toList();
  String get key => '$source:$id';

  /// A copy carrying [poster] (the catalog art is nicer than most sites').
  Anime withPoster(String poster) => poster.isEmpty ? this : Anime({...raw, 'Poster': poster});
}

class Season {
  Season(this.raw);
  final Map<String, dynamic> raw;
  int get number => raw['Number'] == null ? 1 : _int(raw['Number']);
  String get name => _str(raw['Name']);
}

class CatalogItem {
  CatalogItem(this.raw) : anime = Anime(_map(raw['anime']));
  final Map<String, dynamic> raw;
  final Anime anime;

  /// A catalog-less entry (from history or downloads), shown with its own art.
  factory CatalogItem.of(Anime a) => CatalogItem({'anime': a.raw});

  String get banner => _str(raw['banner']);
  String get color => _str(raw['color']);
  int get score => _int(raw['score']);
  String get studio => _str(raw['studio']);
  String get season => _str(raw['season']);
  int get nextEp => _int(raw['nextEp']);
  int get nextAt => _int(raw['nextAt']);
}

class Episode {
  Episode(this.raw);
  final Map<String, dynamic> raw;
  int get season => raw['Season'] == null ? 1 : _int(raw['Season']);
  int get number => _int(raw['Number']);
  String get title => _str(raw['Title']);
  bool get filler => raw['Filler'] as bool? ?? false;
  String get label => epLabel(number);
  String get key => epKey(season, number);
}

class Subtitle {
  Subtitle(this.label, this.url);
  final String label;
  final String url;
}

class Range {
  Range(Object? v)
      : start = _dbl(_map(v)['Start']),
        end = _dbl(_map(v)['End']);
  final double start;
  final double end;
  bool get valid => start >= 0 && end > start;
}

class Play {
  Play({
    required this.url,
    this.headers = const {},
    this.quality = '',
    this.fansub = '',
    this.subtitles = const [],
    Range? intro,
    Range? outro,
    this.offline = false,
  })  : intro = intro ?? Range(null),
        outro = outro ?? Range(null);

  factory Play.fromJson(Map<String, dynamic> m) => Play(
        url: _str(m['url']),
        headers: _map(m['headers']).cast<String, String>(),
        quality: _str(m['quality']),
        fansub: _str(m['fansub']),
        subtitles: _list(m['subtitles']).map((e) => Subtitle(_str(_map(e)['Label']), _str(_map(e)['URL']))).toList(),
        intro: Range(m['intro']),
        outro: Range(m['outro']),
      );

  /// A downloaded file: plays with no network at all.
  factory Play.local(Local l) => Play(
        url: l.path,
        quality: 'İndirildi',
        subtitles: [for (final s in l.subs) Subtitle(_subLabel(s), s)],
        offline: true,
      );

  final String url;
  final Map<String, String> headers;
  final String quality;
  final String fansub;
  final List<Subtitle> subtitles;
  final Range intro;
  final Range outro;
  final bool offline;
}

String _subLabel(String path) {
  final name = path.split('/').last;
  final parts = name.split('.');
  if (parts.length >= 3) return parts[parts.length - 2];
  return 'Altyazı';
}

class Local {
  Local(Map<String, dynamic> m)
      : path = _str(m['path']),
        subs = _list(m['subs']).cast<String>(),
        id = _int(m['id']);
  final String path;
  final List<String> subs;
  final int id;
}

class Job {
  Job(this.raw);
  final Map<String, dynamic> raw;
  int get id => _int(raw['id']);
  String get source => _str(raw['source']);
  String get animeId => _str(raw['anime_id']);
  String get title => _str(raw['title']);
  String get poster => _str(raw['poster']);
  String get kind => _str(raw['kind']);
  int get season => _int(raw['season']);
  int get episode => _int(raw['episode']);
  String get epId => _str(raw['ep_id']);
  String get epTitle => _str(raw['ep_title']);
  String get fansub => _str(raw['fansub']);
  String get quality => _str(raw['quality']);
  String get path => _str(raw['path']);
  String get state => _str(raw['state']);
  String get error => _str(raw['err']);
  int get done => _int(raw['done']);
  int get total => _int(raw['total']);
  double get speed => _dbl(raw['speed']);
  int get eta => _int(raw['eta']);
  double get frac => _dbl(raw['frac']).clamp(0, 1).toDouble();
  List<String> get subs => _list(raw['subs']).cast<String>();
  DateTime get added => DateTime.tryParse(_str(raw['added'])) ?? DateTime(2000);
  DateTime get finished => DateTime.tryParse(_str(raw['finished'])) ?? DateTime(2000);
  String get animeKey => '$source:$animeId';
  String get epLabelText => epLabel(episode);

  bool get isDone => state == 'bitti';
  bool get isFailed => state == 'hata';
  bool get isCanceled => state == 'iptal';
  bool get isActive => state == 'iniyor' || state == 'hazırlanıyor';
  bool get isQueued => state == 'sırada';

  Anime get anime => Anime({'Source': source, 'ID': animeId, 'Title': title, 'Poster': poster, 'Kind': kind});
  Episode get ep => Episode({'ID': epId, 'Season': season, 'Number': episode, 'Title': epTitle});
  Local get local => Local({'path': path, 'subs': subs, 'id': id});
}

class DownloadsInfo {
  DownloadsInfo(Map<String, dynamic> m)
      : jobs = _list(m['jobs']).map((e) => Job(_map(e))).toList(),
        free = _int(m['free']),
        total = _int(m['total']),
        used = _int(m['used']),
        active = _int(m['active']);
  DownloadsInfo.empty()
      : jobs = const [],
        free = 0,
        total = 0,
        used = 0,
        active = 0;
  final List<Job> jobs;
  final int free;
  final int total;
  final int used;
  final int active;
}

class ContinueItem {
  ContinueItem(Map<String, dynamic> m)
      : anime = Anime(_map(m['anime'])),
        season = _int(m['season']),
        episode = _int(m['episode']),
        epTitle = _str(m['epTitle']),
        position = _dbl(m['position']),
        duration = _dbl(m['duration']),
        percent = _int(m['percent']),
        watched = _int(m['watched']);
  final Anime anime;
  final int season;
  final int episode;
  final String epTitle;
  final double position;
  final double duration;
  final int percent;
  final int watched;
}

class LibItem {
  LibItem(this.raw);
  final Map<String, dynamic> raw;
  String get source => _str(raw['source']);
  String get id => _str(raw['anime_id']);
  String get title => _str(raw['title']);
  String get poster => _str(raw['poster']);
  String get status => _str(raw['status']);
  bool get fav => raw['fav'] as bool? ?? false;
  int get watched => _int(raw['watched']);
  int get epCount => _int(raw['ep_count']);
  String get key => '$source:$id';
  Anime get anime => Anime({
        'Source': source,
        'ID': id,
        'Title': title,
        'Poster': poster,
        'Kind': _str(raw['kind']),
        'Year': _int(raw['year']),
        'MalID': _int(raw['mal_id']),
        'EpCount': epCount,
        'Genres': _list(raw['genres']),
      });
}

class LibraryInfo {
  LibraryInfo(Map<String, dynamic> m)
      : cont = _list(m['continue']).map((e) => ContinueItem(_map(e))).toList(),
        items = _list(m['items']).map((e) => LibItem(_map(e))).toList(),
        episodes = _int(_map(m['stats'])['episodes']),
        seconds = _dbl(_map(m['stats'])['seconds']),
        streak = _int(_map(m['stats'])['streak']),
        today = _dbl(_map(m['stats'])['today']);
  LibraryInfo.empty()
      : cont = const [],
        items = const [],
        episodes = 0,
        seconds = 0,
        streak = 0,
        today = 0;
  final List<ContinueItem> cont;
  final List<LibItem> items;
  final int episodes;
  final double seconds;
  final int streak;
  final double today;
}

/// Watch marks for one source title.
class History {
  History(Map<String, dynamic> m)
      : watched = _map(m['watched']).map((k, v) => MapEntry(k, v == true)),
        progress = _map(m['progress']).map((k, v) => MapEntry(k, _int(v))),
        season = _int(m['season']),
        episode = _int(m['episode']),
        position = _dbl(m['position']);
  History.empty()
      : watched = const {},
        progress = const {},
        season = 0,
        episode = 0,
        position = 0;
  final Map<String, bool> watched;
  final Map<String, int> progress;
  final int season;
  final int episode;
  final double position;
}

class Settings {
  Settings(this.raw);
  final Map<String, dynamic> raw;
  bool get autoNext => raw['autoNext'] as bool? ?? true;
  bool get skipIntro => raw['skipIntro'] as bool? ?? false;
  bool get resume => raw['resume'] as bool? ?? true;
  String get dlQuality => _str(raw['dlQuality']).isEmpty ? '720p' : _str(raw['dlQuality']);
  double get subScale => _dbl(raw['subScale']) <= 0 ? 1 : _dbl(raw['subScale']);
  Settings copy(String k, Object v) => Settings({...raw, k: v});
}

class CharacterInfo {
  CharacterInfo(Map<String, dynamic> m)
      : name = _str(_map(m['name'])['full']),
        image = _str(_map(m['image'])['large']),
        main = _str(m['role']) == 'MAIN',
        va = _list(m['voiceActors']).isEmpty ? '' : _str(_map(_map(_list(m['voiceActors']).first)['name'])['full']),
        vaImage = _list(m['voiceActors']).isEmpty ? '' : _str(_map(_map(_list(m['voiceActors']).first)['image'])['large']);
  final String name;
  final String image;
  final bool main;
  final String va;
  final String vaImage;
}

class RelationInfo {
  RelationInfo(Map<String, dynamic> m)
      : relation = _str(m['relation']),
        card = CatalogItem(_map(m['card']));
  final String relation;
  final CatalogItem card;
}

class Extra {
  Extra(Map<String, dynamic> m)
      : characters = _list(m['characters']).map((e) => CharacterInfo(_map(e))).toList(),
        relations = _list(m['relations']).map((e) => RelationInfo(_map(e))).toList(),
        recommendations = _list(m['recommendations']).map((e) => CatalogItem(_map(e))).toList(),
        trailer = _str(m['trailer']);
  final List<CharacterInfo> characters;
  final List<RelationInfo> relations;
  final List<CatalogItem> recommendations;
  final String trailer;
}

class VariantChoice {
  VariantChoice(this.raw);
  final Map<String, dynamic> raw;
  Map<String, dynamic> get variant => _map(raw['variant']);
  String get fansub => _str(raw['fansub']).isEmpty ? 'Bilinmeyen çeviri' : _str(raw['fansub']);
  String get host => _str(raw['host']).isEmpty ? 'sunucu' : _str(raw['host']);
  String get lang => _str(raw['lang']);
  bool get dub => raw['dub'] as bool? ?? false;
}

class UpdateInfo {
  UpdateInfo(this.raw);
  final Map<String, dynamic> raw;
  String get current => _str(raw['current']);
  String get latest => _str(raw['latest']);
  String get notes => _str(raw['notes']);
  bool get newer => raw['newer'] as bool? ?? false;
  String get state => _str(raw['state']);
  String get error => _str(raw['error']);
  String get path => _str(raw['path']);
  int get done => _int(raw['done']);
  int get total => _int(raw['total']) > 0 ? _int(raw['total']) : _int(raw['size']);
}

class CoreError implements Exception {
  CoreError(this.message);
  final String message;
  @override
  String toString() => message;
}

class Core {
  Core._();
  static final Core instance = Core._();
  static const _channel = MethodChannel('aniclitr/core');

  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  int _port = 0;
  String _token = '';
  Future<void>? _starting;

  Future<void> start() {
    final f = _starting ??= _start();
    // a failed start may be retried later
    return f.catchError((Object e) {
      _starting = null;
      throw e;
    });
  }

  Future<void> _start() async {
    final info = await _channel.invokeMethod<String>('start');
    final m = jsonDecode(info!) as Map<String, dynamic>;
    _port = (m['port'] as num).toInt();
    _token = m['token'] as String;
  }

  Future<dynamic> _call(String method, String path, [Object? body]) async {
    await start();
    final req = await _http.openUrl(method, Uri.parse('http://127.0.0.1:$_port$path'));
    req.headers.set('X-Token', _token);
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
    }
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    final data = text.isEmpty ? null : jsonDecode(text);
    if (res.statusCode != 200) {
      final msg = data is Map ? data['error'] as String? : null;
      throw CoreError(msg ?? 'Bağlantı hatası (${res.statusCode})');
    }
    return data;
  }

  Future<List<CatalogItem>> trending() async => _list(await _call('GET', '/api/trending')).map((e) => CatalogItem(_map(e))).toList();

  Future<List<CatalogItem>> search(String q) async =>
      _list(await _call('GET', '/api/search?q=${Uri.encodeQueryComponent(q)}')).map((e) => CatalogItem(_map(e))).toList();

  Future<List<Anime>> sources(Anime a) async => _list(await _call('POST', '/api/sources', a.raw)).map((e) => Anime(_map(e))).toList();

  Future<(Anime, int, List<Episode>)> open(Anime a) async {
    final m = _map(await _call('POST', '/api/open', a.raw));
    return (
      Anime(_map(m['anime'])),
      m['season'] == null ? 1 : _int(m['season']),
      _list(m['episodes']).map((e) => Episode(_map(e))).toList(),
    );
  }

  Future<List<Episode>> episodes(Anime a, int season) async =>
      _list(await _call('POST', '/api/episodes', {'anime': a.raw, 'season': season})).map((e) => Episode(_map(e))).toList();

  Future<Play> play(Anime a, Episode e, {String fansub = ''}) async =>
      Play.fromJson(_map(await _call('POST', '/api/play', {'anime': a.raw, 'episode': e.raw, 'fansub': fansub})));

  /// Every fansub/host of an episode, best first.
  Future<List<VariantChoice>> variants(Anime a, Episode e) async =>
      _list(await _call('POST', '/api/variants', {'anime': a.raw, 'episode': e.raw})).map((x) => VariantChoice(_map(x))).toList();

  /// Opens one chosen variant: its qualities, and the Play for [quality]
  /// (or the best one).
  Future<(List<String>, Play)> resolve(Anime a, VariantChoice v, {String quality = ''}) async {
    final m = _map(await _call('POST', '/api/resolve', {'anime': a.raw, 'variant': v.variant, 'quality': quality}));
    return (
      _list(m['qualities']).map((q) => _str(_map(q)['label'])).toList(),
      Play.fromJson(_map(m['play'])),
    );
  }

  Future<Extra> extra({int id = 0, int mal = 0, String title = ''}) async =>
      Extra(_map(await _call('GET', '/api/extra?id=$id&mal=$mal&title=${Uri.encodeQueryComponent(title)}')));

  Future<UpdateInfo> checkUpdate({bool force = false}) async =>
      UpdateInfo(_map(await _call('GET', '/api/update${force ? '?force=1' : ''}')));
  Future<UpdateInfo> startUpdate() async => UpdateInfo(_map(await _call('POST', '/api/update/download')));
  Future<UpdateInfo> updateStatus() async => UpdateInfo(_map(await _call('GET', '/api/update/status')));

  // ---- library & history ----

  Future<LibraryInfo> library() async => LibraryInfo(_map(await _call('GET', '/api/library')));

  Future<LibItem?> setLibrary(Anime catalog, {String? status, bool? fav, bool remove = false}) async {
    final m = _map(await _call('POST', '/api/library/set', {
      'anime': catalog.raw,
      if (status != null) 'status': status,
      if (fav != null) 'fav': fav,
      'remove': remove,
    }));
    return m['item'] == null ? null : LibItem(_map(m['item']));
  }

  Future<void> forget(Anime a) async => _call('POST', '/api/library/forget', a.raw);

  Future<(LibItem?, Map<String, History>)> state(String catalogKey, List<String> sourceKeys) async {
    final m = _map(await _call('POST', '/api/state', {'catalog': catalogKey, 'sources': sourceKeys}));
    return (
      m['item'] == null ? null : LibItem(_map(m['item'])),
      _map(m['history']).map((k, v) => MapEntry(k, History(_map(v)))),
    );
  }

  Future<void> progress(Anime a, Anime? catalog, Episode e, double pos, double dur, double watched, {String fansub = ''}) async {
    try {
      await _call('POST', '/api/progress', {
        'anime': a.raw,
        if (catalog != null && catalog.source == 'anilist') 'catalog': catalog.raw,
        'episode': e.raw,
        'position': pos,
        'duration': dur,
        'watched': watched,
        'fansub': fansub,
      });
    } catch (err, st) {
      ErrorLog.instance.report(err, stack: st, where: 'İlerleme kaydı', quiet: true);
    }
  }

  Future<Settings> settings() async => Settings(_map(await _call('GET', '/api/settings')));
  Future<Settings> saveSettings(Settings s) async => Settings(_map(await _call('POST', '/api/settings', s.raw)));

  // ---- downloads ----

  Future<int> download(Anime a, List<Episode> eps) async => _int(_map(await _call('POST', '/api/download', {
        'anime': a.raw,
        'episodes': [for (final e in eps) e.raw]
      }))['added']);

  Future<DownloadsInfo> downloads() async => DownloadsInfo(_map(await _call('GET', '/api/downloads')));

  Future<void> downloadAction(String action, {int id = 0, String key = ''}) async =>
      _call('POST', '/api/downloads/action', {'action': action, 'id': id, 'key': key});

  Future<(Map<String, Local>, Map<String, Job>)> local(Anime a) async {
    final m = _map(await _call('POST', '/api/local', a.raw));
    return (
      _map(m['done']).map((k, v) => MapEntry(k, Local(_map(v)))),
      _map(m['queue']).map((k, v) => MapEntry(k, Job(_map(v)))),
    );
  }
}

/// Phone-level helpers implemented in MainActivity.
class Native {
  static const _ch = MethodChannel('aniclitr/native');

  static Future<void> keepAlive(bool on, {String text = '', int pct = -1}) async {
    try {
      await _ch.invokeMethod('keepAlive', {'on': on, 'text': text, 'pct': pct});
    } catch (e) {
      ErrorLog.instance.report(e, where: 'Telefon', quiet: true);
    }
  }

  /// Hands a downloaded APK to Android's installer: "ok" or "izin" (the
  /// user must first allow installs from aniclitr).
  static Future<String> installApk(String path) async => (await _ch.invokeMethod<String>('installApk', {'path': path})) ?? '';

  static Future<void> openUrl(String url) async {
    try {
      await _ch.invokeMethod('openUrl', {'url': url});
    } catch (e) {
      ErrorLog.instance.report(e, where: 'Bağlantı açılamadı');
    }
  }

  static Future<void> askNotifications() async {
    try {
      await _ch.invokeMethod('askNotifications');
    } catch (e) {
      ErrorLog.instance.report(e, where: 'Telefon', quiet: true);
    }
  }

  static Future<double> brightness() async {
    try {
      return (await _ch.invokeMethod<double>('getBrightness')) ?? 0.5;
    } catch (e) {
      ErrorLog.instance.report(e, where: 'Telefon', quiet: true);
      return 0.5;
    }
  }

  static Future<void> setBrightness(double v) async {
    try {
      await _ch.invokeMethod('setBrightness', {'value': v});
    } catch (e) {
      ErrorLog.instance.report(e, where: 'Telefon', quiet: true);
    }
  }

  static Future<double> volume() async {
    try {
      return (await _ch.invokeMethod<double>('getVolume')) ?? 0.5;
    } catch (e) {
      ErrorLog.instance.report(e, where: 'Telefon', quiet: true);
      return 0.5;
    }
  }

  static Future<void> setVolume(double v) async {
    try {
      await _ch.invokeMethod('setVolume', {'value': v});
    } catch (e) {
      ErrorLog.instance.report(e, where: 'Telefon', quiet: true);
    }
  }
}

/// Shared, live download state: polls the engine while anything is moving
/// and keeps the app alive (foreground service) meanwhile.
class Downloads extends ChangeNotifier {
  Downloads._();
  static final Downloads instance = Downloads._();

  DownloadsInfo info = DownloadsInfo.empty();
  Timer? _timer;
  bool _alive = false;

  void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    refresh();
  }

  int _idle = 0;
  Future<void> _tick() async {
    final busy = info.active > 0 || info.jobs.any((j) => j.isQueued);
    if (!busy && WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    // quick while busy, every 5 s when idle
    if (info.active == 0 && !info.jobs.any((j) => j.isQueued) && (_idle++ % 5) != 0) return;
    await refresh();
  }

  Future<void> refresh() async {
    try {
      info = await Core.instance.downloads();
      notifyListeners();
      final busy = info.jobs.where((j) => j.isActive || j.isQueued).toList();
      if (busy.isNotEmpty) {
        final run = busy.where((j) => j.isActive).toList();
        final pct = run.isEmpty ? 0 : (run.map((j) => j.frac).reduce((a, b) => a + b) / run.length * 100).round();
        final text = '${busy.length} bölüm · %$pct';
        _alive = true;
        await Native.keepAlive(true, text: text, pct: run.isEmpty ? -1 : pct);
      } else if (_alive) {
        _alive = false;
        await Native.keepAlive(false);
      }
    } catch (e, st) {
      ErrorLog.instance.report(e, stack: st, where: 'İndirilenler', quiet: true);
    }
  }

  Future<int> add(Anime a, List<Episode> eps) async {
    final n = await Core.instance.download(a, eps);
    await Native.askNotifications();
    await refresh();
    return n;
  }

  Future<void> act(String action, {int id = 0, String key = ''}) async {
    await Core.instance.downloadAction(action, id: id, key: key);
    await refresh();
  }

  /// The job for an episode of [animeKey], if any (latest wins).
  Job? jobFor(String animeKey, int season, int ep) {
    Job? out;
    for (final j in info.jobs) {
      if (j.animeKey == animeKey && j.season == season && j.episode == ep && !j.isCanceled) out = j;
    }
    return out;
  }
}

/// Shared library state; screens listen and refresh after changes.
class Library extends ChangeNotifier {
  Library._();
  static final Library instance = Library._();

  LibraryInfo info = LibraryInfo.empty();
  bool loaded = false;

  Future<void> refresh() async {
    try {
      info = await Core.instance.library();
      loaded = true;
      notifyListeners();
    } catch (e, st) {
      ErrorLog.instance.report(e, stack: st, where: 'Kitaplık', quiet: true);
    }
  }

  LibItem? item(String key) {
    for (final i in info.items) {
      if (i.key == key) return i;
    }
    return null;
  }
}
