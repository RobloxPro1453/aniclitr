// The phone's link to the Go engine: start it once over a platform channel,
// then talk JSON to it on its loopback port.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

class Anime {
  Anime(this.raw);
  final Map<String, dynamic> raw;

  String get source => raw['Source'] as String? ?? '';
  String get id => raw['ID'] as String? ?? '';
  String get title => raw['Title'] as String? ?? '';
  String get altTitle => raw['AltTitle'] as String? ?? '';
  String get poster => raw['Poster'] as String? ?? '';
  String get description => raw['Description'] as String? ?? '';
  String get kind => raw['Kind'] as String? ?? '';
  int get year => (raw['Year'] as num?)?.toInt() ?? 0;
  int get epCount => (raw['EpCount'] as num?)?.toInt() ?? 0;
  List<String> get genres => ((raw['Genres'] as List?) ?? const []).cast<String>();
  List<Season> get seasons =>
      ((raw['Seasons'] as List?) ?? const []).map((e) => Season(e as Map<String, dynamic>)).toList();
  String get key => '$source:$id';
}

class Season {
  Season(this.raw);
  final Map<String, dynamic> raw;
  int get number => (raw['Number'] as num?)?.toInt() ?? 1;
  String get name => raw['Name'] as String? ?? '';
}

class CatalogItem {
  CatalogItem(this.raw) : anime = Anime(raw['anime'] as Map<String, dynamic>);
  final Map<String, dynamic> raw;
  final Anime anime;

  String get banner => raw['banner'] as String? ?? '';
  String get color => raw['color'] as String? ?? '';
  int get score => (raw['score'] as num?)?.toInt() ?? 0;
  String get studio => raw['studio'] as String? ?? '';
  String get season => raw['season'] as String? ?? '';
  int get nextEp => (raw['nextEp'] as num?)?.toInt() ?? 0;
  int get nextAt => (raw['nextAt'] as num?)?.toInt() ?? 0;
}

class Episode {
  Episode(this.raw);
  final Map<String, dynamic> raw;
  int get number => (raw['Number'] as num?)?.toInt() ?? 0;
  String get title => raw['Title'] as String? ?? '';
  bool get filler => raw['Filler'] as bool? ?? false;

  /// "12", or "12.5" for an in-between episode (stored as -1250).
  String get label {
    final n = number;
    if (n >= 0) return '$n';
    final v = -n / 100;
    return v == v.roundToDouble() ? '${v.toInt()}' : '$v';
  }
}

class Subtitle {
  Subtitle(this.label, this.url);
  final String label;
  final String url;
}

class Play {
  Play(Map<String, dynamic> m)
      : url = m['url'] as String,
        headers = ((m['headers'] as Map?) ?? const {}).cast<String, String>(),
        quality = m['quality'] as String? ?? '',
        fansub = m['fansub'] as String? ?? '',
        subtitles = ((m['subtitles'] as List?) ?? const [])
            .map((e) => Subtitle(e['Label'] as String? ?? '', e['URL'] as String? ?? ''))
            .toList();
  final String url;
  final Map<String, String> headers;
  final String quality;
  final String fansub;
  final List<Subtitle> subtitles;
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

  Future<void> start() => _starting ??= _start();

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
    final data = jsonDecode(text);
    if (res.statusCode != 200) {
      final msg = data is Map ? data['error'] as String? : null;
      throw CoreError(msg ?? 'Bağlantı hatası (${res.statusCode})');
    }
    return data;
  }

  Future<List<CatalogItem>> trending() async =>
      ((await _call('GET', '/api/trending')) as List).map((e) => CatalogItem(e as Map<String, dynamic>)).toList();

  Future<List<CatalogItem>> search(String q) async =>
      ((await _call('GET', '/api/search?q=${Uri.encodeQueryComponent(q)}')) as List)
          .map((e) => CatalogItem(e as Map<String, dynamic>))
          .toList();

  Future<List<Anime>> sources(Anime a) async =>
      ((await _call('POST', '/api/sources', a.raw)) as List).map((e) => Anime(e as Map<String, dynamic>)).toList();

  Future<(Anime, int, List<Episode>)> open(Anime a) async {
    final m = (await _call('POST', '/api/open', a.raw)) as Map<String, dynamic>;
    return (
      Anime(m['anime'] as Map<String, dynamic>),
      (m['season'] as num).toInt(),
      (m['episodes'] as List).map((e) => Episode(e as Map<String, dynamic>)).toList(),
    );
  }

  Future<List<Episode>> episodes(Anime a, int season) async =>
      ((await _call('POST', '/api/episodes', {'anime': a.raw, 'season': season})) as List)
          .map((e) => Episode(e as Map<String, dynamic>))
          .toList();

  Future<Play> play(Anime a, Episode e) async =>
      Play((await _call('POST', '/api/play', {'anime': a.raw, 'episode': e.raw})) as Map<String, dynamic>);
}
