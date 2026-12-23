// ZG Tram/Bus – podaci: vozni red (GitHub Pages), uživo (GTFS-realtime preko Workera), obavijesti ZET-a.
// Logika je prenesena 1:1 iz web verzije (app/app.js).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kDataBase = 'https://sonics7.github.io/tramvaji/data/';
const String kRtUrl = 'https://zet-uzivo.damir-kevic.workers.dev/rt';
const String kNewsUrl = 'https://zet-uzivo.damir-kevic.workers.dev/vijesti';
const String kMapUrl = 'https://zet.skoljka.org/';
const String kPrefKey = 'tramvaji.v1';
const String kSeenKey = 'tramvaji.procitano';

String pad2(int n) => n.toString().padLeft(2, '0');

int numSort(String a, String b) {
  final x = int.tryParse(RegExp(r'^\d+').stringMatch(a) ?? '') ?? 9999;
  final y = int.tryParse(RegExp(r'^\d+').stringMatch(b) ?? '') ?? 9999;
  if (x != y) return x - y;
  return a.compareTo(b);
}

const _accents = {
  'č': 'c', 'ć': 'c', 'š': 's', 'ž': 'z', 'đ': 'd', 'á': 'a', 'à': 'a', 'é': 'e', 'è': 'e', 'í': 'i', 'ó': 'o', 'ö': 'o', 'ú': 'u', 'ü': 'u',
};
String norm(String? s) {
  final l = (s ?? '').toLowerCase();
  final b = StringBuffer();
  for (final ch in l.split('')) {
    b.write(_accents[ch] ?? ch);
  }
  return b.toString();
}

String ymd(DateTime d) => '${d.year}${pad2(d.month)}${pad2(d.day)}';
DateTime dayStart(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime atSec(DateTime day, int sec) => DateTime(day.year, day.month, day.day, 0, 0, sec);
String hmMs(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${pad2(d.hour)}:${pad2(d.minute)}';
}

String hmSec(int s) => '${pad2((s ~/ 3600) % 24)}:${pad2((s ~/ 60) % 60)}';

const dani = ['nedjelja', 'ponedjeljak', 'utorak', 'srijeda', 'četvrtak', 'petak', 'subota'];
const mjeseci = ['siječnja', 'veljače', 'ožujka', 'travnja', 'svibnja', 'lipnja', 'srpnja', 'kolovoza', 'rujna', 'listopada', 'studenoga', 'prosinca'];
int jsDow(DateTime d) => d.weekday % 7; // nedjelja = 0, kao u JavaScriptu

String fmtDist(double m) => m < 1000 ? '${(m / 10).round() * 10} m' : '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
double distM(double a, double b, double c, double d) {
  const r = math.pi / 180;
  final x = (d - b) * r * math.cos((a + c) / 2 * r), y = (c - a) * r;
  return math.sqrt(x * x + y * y) * 6371e3;
}

// ---------------- Postavke ----------------
class Item {
  String route;
  int dir;
  String stop;
  String head;
  int bus;
  Item({required this.route, required this.dir, required this.stop, required this.head, required this.bus});
  factory Item.fromJson(dynamic j) => Item(
        route: '${j['route']}',
        dir: (j['dir'] is num) ? (j['dir'] as num).toInt() : int.tryParse('${j['dir']}') ?? 0,
        stop: '${j['stop']}',
        head: '${j['head'] ?? ''}',
        bus: (j['bus'] == 1 || j['bus'] == true) ? 1 : 0,
      );
  Map<String, dynamic> toJson() => {'route': route, 'dir': dir, 'stop': stop, 'head': head, 'bus': bus};
  Item copy({int? dir, String? head}) => Item(route: route, dir: dir ?? this.dir, stop: stop, head: head ?? this.head, bus: bus);
  bool same(Item o) => route == o.route && dir == o.dir && stop == o.stop;
}

class Group {
  String name;
  List<Item> items;
  Group(this.name, this.items);
  Map<String, dynamic> toJson() => {'name': name, 'items': items.map((e) => e.toJson()).toList()};
}

class Settings {
  int cur = 0;
  String mode = 'live';
  List<Group> groups = [Group('Od kuće', []), Group('S posla', [])];
  List<Item> ttFav = [];
  Item? tt;
  String? stStop;
  List<String> stRecent = [];
  String stF = 'all';

  Group get group => groups[cur];

  static Settings fromJson(dynamic j) {
    final s = Settings();
    if (j is! Map) return s;
    final gs = j['groups'];
    if (gs is List && gs.isNotEmpty) {
      s.groups = gs.whereType<Map>().map((g) {
        final items = (g['items'] is List) ? (g['items'] as List).where((x) => x is Map && x['route'] != null && x['stop'] != null).map(Item.fromJson).toList() : <Item>[];
        return Group('${g['name'] ?? 'Grupa'}', items);
      }).toList();
      if (s.groups.isEmpty) s.groups = [Group('Od kuće', []), Group('S posla', [])];
    }
    final c = j['cur'];
    s.cur = (c is num && c >= 0 && c < s.groups.length) ? c.toInt() : 0;
    s.mode = (j['mode'] == 'tt' || j['mode'] == 'st') ? j['mode'] : 'live';
    if (j['ttFav'] is List) {
      s.ttFav = (j['ttFav'] as List).whereType<Map>().map(Item.fromJson).toList();
    } else if (j['tt'] is Map) {
      s.ttFav = [Item.fromJson(j['tt'])];
    }
    if (j['tt'] is Map) s.tt = Item.fromJson(j['tt']);
    final st = j['st'];
    if (st is Map) {
      s.stStop = st['stop'] is String ? st['stop'] : null;
      s.stRecent = (st['recent'] is List) ? (st['recent'] as List).map((e) => '$e').toList() : [];
      s.stF = (st['f'] == 'tram' || st['f'] == 'bus') ? st['f'] : 'all';
    }
    return s;
  }

  Map<String, dynamic> toJson() => {
        'cur': cur,
        'mode': mode,
        'groups': groups.map((g) => g.toJson()).toList(),
        'ttFav': ttFav.map((e) => e.toJson()).toList(),
        if (tt != null) 'tt': tt!.toJson(),
        'st': {'stop': stStop, 'recent': stRecent, 'f': stF},
      };
}

// ---------------- Vozni red ----------------
class StopInfo {
  final String n;
  final double? lat, lon;
  final List<String> r;
  StopInfo(this.n, this.lat, this.lon, this.r);
}

class LineDir {
  final int d;
  final String h;
  final List<int> s;
  LineDir(this.d, this.h, this.s);
}

class Line {
  final String r;
  final int bus;
  final String l;
  final List<LineDir> d;
  Line(this.r, this.bus, this.l, this.d);
}

class Service {
  final List<int> days;
  final String from, to;
  final Set<String> add, rem;
  Service(this.days, this.from, this.to, this.add, this.rem);
}

class StopTrip {
  final String id;
  final String route;
  final int dir, head, svc, sec, seq;
  StopTrip(this.id, this.route, this.dir, this.head, this.svc, this.sec, this.seq);
}

class StopFile {
  final List<String> h;
  final List<StopTrip> t;
  StopFile(this.h, this.t);
}

class RouteFile {
  final List<String> n;
  final List<List<List<int>>> p; // [nameIdx[], seq[]]
  final List<List<int>> f;
  final List<String> h;
  final Map<String, List<int>> t;
  RouteFile(this.n, this.p, this.f, this.h, this.t);
}

class Dep {
  final String key, head, trip, route;
  final int at, sched, day;
  final bool live;
  Dep({required this.key, required this.at, required this.sched, required this.live, required this.head, required this.trip, required this.route, required this.day});
}

// ---------------- Uživo ----------------
class RtUpd {
  int? seq;
  int? delay;
  int? time;
  bool skip = false;
}

class RtTrip {
  final bool canceled;
  final List<RtUpd> upd;
  RtTrip(this.canceled, this.upd);
}

class _F {
  final int f;
  final num? v;
  final int s, e;
  _F(this.f, {this.v, this.s = -1, this.e = -1});
  bool get isLen => s >= 0;
}

List<_F> _pb(Uint8List b, ByteData dv, int s, int e) {
  final out = <_F>[];
  var i = s;
  int varint() {
    var r = 0, shift = 0;
    while (true) {
      final c = b[i++];
      r |= (c & 127) << shift;
      shift += 7;
      if (c & 128 == 0 || i >= e + 10 || shift >= 70) break;
    }
    return r; // Dart int je 64-bitni, negativni brojevi (10 bajtova) ispadnu točno
  }

  while (i < e) {
    final key = varint(), f = key >> 3, t = key & 7;
    if (t == 0) {
      out.add(_F(f, v: varint()));
    } else if (t == 2) {
      final l = varint();
      out.add(_F(f, s: i, e: i + l));
      i += l;
    } else if (t == 1) {
      out.add(_F(f, v: dv.getFloat64(i, Endian.little)));
      i += 8;
    } else if (t == 5) {
      out.add(_F(f, v: dv.getFloat32(i, Endian.little)));
      i += 4;
    } else {
      throw FormatException('protobuf tip $t');
    }
  }
  return out;
}

Map<String, RtTrip> parseRt(Uint8List b) {
  final dv = ByteData.sublistView(b);
  final trips = <String, RtTrip>{};
  for (final ent in _pb(b, dv, 0, b.length).where((x) => x.f == 2 && x.isLen)) {
    final tus = _pb(b, dv, ent.s, ent.e).where((x) => x.f == 3 && x.isLen);
    if (tus.isEmpty) continue;
    final tu = tus.first;
    var id = '';
    var canceled = false;
    final upd = <RtUpd>[];
    for (final x in _pb(b, dv, tu.s, tu.e)) {
      if (x.f == 1 && x.isLen) {
        for (final y in _pb(b, dv, x.s, x.e)) {
          if (y.f == 1 && y.isLen) id = utf8.decode(b.sublist(y.s, y.e), allowMalformed: true);
          if (y.f == 4 && y.v == 3) canceled = true;
        }
      }
      if (x.f == 2 && x.isLen) {
        final u = RtUpd();
        for (final y in _pb(b, dv, x.s, x.e)) {
          if (y.f == 1 && !y.isLen) {
            u.seq = y.v!.toInt();
          } else if (y.f == 5 && y.v == 1) {
            u.skip = true;
          } else if ((y.f == 2 || y.f == 3) && y.isLen) {
            for (final z in _pb(b, dv, y.s, y.e)) {
              if (z.f == 1 && !z.isLen && u.delay == null) u.delay = z.v!.toInt();
              if (z.f == 2 && !z.isLen && u.time == null) u.time = z.v!.toInt();
            }
          }
        }
        upd.add(u);
      }
    }
    upd.sort((a, c) => (a.seq ?? 0) - (c.seq ?? 0));
    if (id.isNotEmpty) trips[id] = RtTrip(canceled, upd);
  }
  return trips;
}

// ---------------- Obavijesti ----------------
class News {
  final String id, title, text, link;
  final bool urgent;
  final List<String> lines;
  final int at;
  List<String> mineLines = [];
  bool relevant = false;
  News({required this.id, required this.title, required this.text, required this.link, required this.urgent, required this.lines, required this.at});
}

final _boiler = RegExp(r'servisne informacije pratite|doznajte pozivom na broj|072\s*500\s*400', caseSensitive: false);

News? _newsFrom(dynamic j) {
  if (j is! Map) return null;
  var title = '${j['title'] ?? ''}';
  var text = '${j['text'] ?? ''}';
  final urgent = j['urgent'] == true;
  if (urgent) {
    final ls = (text.isNotEmpty ? text : title).split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty && !_boiler.hasMatch(s)).toList();
    if (ls.isEmpty) return null;
    title = ls.first.length > 140 ? ls.first.substring(0, 140) : ls.first;
    text = ls.join('\n');
  }
  if (title.isEmpty) return null;
  final at = j['at'];
  return News(
    id: '${j['id'] ?? title}',
    title: title,
    text: text,
    link: '${j['link'] ?? 'https://www.zet.hr/'}',
    urgent: urgent,
    lines: (j['lines'] is List) ? (j['lines'] as List).map((e) => '$e').toList() : [],
    at: at is num ? at.toInt() : 0,
  );
}

// ---------------- Glavni model ----------------
class AppModel extends ChangeNotifier {
  late SharedPreferences _prefs;
  Settings S = Settings();
  List<String> seen = [];

  Map<String, dynamic>? meta;
  List<StopInfo>? stops;
  Map<String, int> stopIdx = {};
  List<Service>? services;
  List<Line>? lines;
  String _ver = '';
  final Map<String, Future<StopFile?>> _stopFiles = {};
  final Map<String, Future<RouteFile>> _routeFiles = {};
  Directory? _cacheDir;

  Map<String, RtTrip> rtTrips = {};
  int rtAt = 0;
  String rtErr = '';
  Future<void>? _rtBusy;

  List<News> news = [];
  int _newsAt = 0;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    try {
      final raw = _prefs.getString(kPrefKey);
      if (raw != null) S = Settings.fromJson(jsonDecode(raw));
    } catch (_) {}
    try {
      final raw = _prefs.getString(kSeenKey);
      if (raw != null) seen = (jsonDecode(raw) as List).map((e) => '$e').toList();
    } catch (_) {}
    try {
      _cacheDir = Directory('${(await getApplicationSupportDirectory()).path}/data');
      await _cacheDir!.create(recursive: true);
    } catch (_) {}
  }

  void save() {
    _prefs.setString(kPrefKey, jsonEncode(S.toJson()));
    notifyListeners();
  }

  void touch() => notifyListeners();

  // --- dohvat JSON-a s predmemorijom na uređaju (radi i bez interneta) ---
  File? _cacheFile(String p) => _cacheDir == null ? null : File('${_cacheDir!.path}/${p.replaceAll('/', '_')}');

  Future<dynamic> getJson(String p, {bool fresh = false}) async {
    final url = '$kDataBase$p?${fresh ? 't=${DateTime.now().millisecondsSinceEpoch}' : 'v=${Uri.encodeComponent(_ver)}'}';
    try {
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode} $p');
      final body = utf8.decode(r.bodyBytes);
      final j = jsonDecode(body);
      final f = _cacheFile(p);
      if (f != null) unawaited(f.writeAsString(body).catchError((_) => f));
      return j;
    } catch (e) {
      final f = _cacheFile(p);
      if (f != null && await f.exists()) {
        final cached = await f.readAsString();
        if (fresh || p == 'meta.json' || await _cachedVerOk()) return jsonDecode(cached);
      }
      rethrow;
    }
  }

  // stara predmemorija smije se koristiti samo ako je iste verzije kao meta
  Future<bool> _cachedVerOk() async {
    final f = _cacheFile('meta.json');
    if (f == null || !await f.exists()) return false;
    try {
      final m = jsonDecode(await f.readAsString());
      return '${m['version']}|${m['built']}' == _ver;
    } catch (_) {
      return false;
    }
  }

  int _metaAt = 0;
  Future<void> loadBase() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (meta == null || now - _metaAt > 60000) {
      try {
        meta = Map<String, dynamic>.from(await getJson('meta.json', fresh: true));
        _metaAt = now;
      } catch (_) {}
    }
    final nv = meta != null ? '${meta!['version']}|${meta!['built']}' : 'x';
    if (nv != _ver) {
      _ver = nv;
      stops = null;
      services = null;
      lines = null;
      _stopFiles.clear();
      _routeFiles.clear();
    }
    if (stops == null) {
      final j = await getJson('stops.json') as List;
      stops = j.map((s) => StopInfo('${s['n']}', (s['lat'] as num?)?.toDouble(), (s['lon'] as num?)?.toDouble(), (s['r'] is List) ? (s['r'] as List).map((e) => '$e').toList() : <String>[])).toList();
      stopIdx = {};
      for (var i = 0; i < stops!.length; i++) {
        stopIdx[stops![i].n] = i;
      }
    }
    if (services == null) {
      final j = await getJson('services.json') as List;
      services = j.map((x) => Service(
            ((x['days'] as List?) ?? const [0, 0, 0, 0, 0, 0, 0]).map((e) => (e as num).toInt()).toList(),
            '${x['from'] ?? ''}',
            '${x['to'] ?? ''}',
            ((x['add'] as List?) ?? const []).map((e) => '$e').toSet(),
            ((x['rem'] as List?) ?? const []).map((e) => '$e').toSet(),
          )).toList();
    }
  }

  Future<List<Line>> getLines() async {
    if (lines == null) {
      final j = await getJson('lines.json') as List;
      lines = j.map((l) => Line('${l['r']}', (l['bus'] == 1 || l['bus'] == true) ? 1 : 0, '${l['l'] ?? ''}',
          ((l['d'] as List?) ?? const []).map((d) => LineDir((d['d'] as num).toInt(), '${d['h'] ?? ''}', ((d['s'] as List?) ?? const []).map((e) => (e as num).toInt()).toList())).toList())).toList();
    }
    return lines!;
  }

  Line? line(String r) {
    for (final l in lines ?? const <Line>[]) {
      if (l.r == r) return l;
    }
    return null;
  }

  Future<StopFile?> stopFile(String name) {
    final i = stopIdx[name];
    if (i == null) return Future.value(null);
    return _stopFiles.putIfAbsent(name, () async {
      try {
        final j = await getJson('s/$i.json');
        final h = ((j['h'] as List?) ?? const []).map((e) => '$e').toList();
        final t = ((j['t'] as List?) ?? const []).map((x) {
          final a = x as List;
          return StopTrip('${a[0]}', '${a[1]}', (a[2] as num).toInt(), (a[3] as num).toInt(), (a[4] as num).toInt(), (a[5] as num).toInt(), (a[6] as num).toInt());
        }).toList();
        return StopFile(h, t);
      } catch (e) {
        _stopFiles.remove(name);
        rethrow;
      }
    });
  }

  static String routeFileName(String r) => r.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_');
  Future<RouteFile> getRoute(String r) {
    return _routeFiles.putIfAbsent(r, () async {
      try {
        final j = await getJson('r/${routeFileName(r)}.json');
        List<int> ints(dynamic l) => (l as List).map((e) => (e as num).toInt()).toList();
        return RouteFile(
          (j['n'] as List).map((e) => '$e').toList(),
          (j['p'] as List).map((p) => [ints((p as List)[0]), ints(p[1])]).toList(),
          (j['f'] as List).map(ints).toList(),
          (j['h'] as List).map((e) => '$e').toList(),
          (j['t'] as Map).map((k, v) => MapEntry('$k', ints(v))),
        );
      } catch (e) {
        _routeFiles.remove(r);
        rethrow;
      }
    });
  }

  bool svcOn(int i, String date8, int dow) {
    final s = services;
    if (s == null || i < 0 || i >= s.length) return false;
    final x = s[i];
    if (x.rem.contains(date8)) return false;
    if (x.add.contains(date8)) return true;
    return x.days[dow] != 0 && (x.from.isEmpty || date8.compareTo(x.from) >= 0) && (x.to.isEmpty || date8.compareTo(x.to) <= 0);
  }

  // --- uživo ---
  Future<void> loadRt() {
    return _rtBusy ??= () async {
      try {
        final r = await http.get(Uri.parse(kRtUrl)).timeout(const Duration(seconds: 12));
        if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
        rtTrips = parseRt(r.bodyBytes);
        rtAt = DateTime.now().millisecondsSinceEpoch;
        rtErr = '';
      } on TimeoutException {
        rtErr = 'isteklo vrijeme';
      } catch (e) {
        rtErr = e is HttpException ? e.message : 'nema veze';
      } finally {
        _rtBusy = null;
        notifyListeners();
      }
    }();
  }

  bool get rtFresh => DateTime.now().millisecondsSinceEpoch - rtAt < 3 * 60000;

  // --- polasci ---
  List<Dep> departures(StopFile f, Item it, int now) => depList(f, now, (t) => t.route == it.route && t.dir == it.dir, 14 * 3600000).take(3).toList();

  List<Dep> depList(StopFile file, int now, bool Function(StopTrip) want, int ahead) {
    final live = rtFresh;
    final base = DateTime.fromMillisecondsSinceEpoch(now);
    final days = [-1, 0, 1].map((k) => DateTime(base.year, base.month, base.day + k)).toList();
    final list = <Dep>[];
    final keys = <String>{};
    for (final t in file.t) {
      if (!want(t)) continue;
      for (final d in days) {
        final sched = atSec(d, t.sec).millisecondsSinceEpoch;
        if (sched < now - 30 * 60000 || sched > now + ahead) continue;
        if (!svcOn(t.svc, ymd(d), jsDow(d))) continue;
        var at = sched;
        var isLive = false;
        final r = live ? rtTrips[t.id] : null;
        if (r != null) {
          if (r.canceled) continue;
          RtUpd? exact;
          for (final u in r.upd) {
            if (u.seq == t.seq) {
              exact = u;
              break;
            }
          }
          if (exact != null && exact.skip) continue;
          RtUpd? best;
          for (final u in r.upd) {
            if (u.seq != null && u.seq! <= t.seq && u.delay != null) best = u;
          }
          if (exact != null && exact.time != null && exact.time != 0) {
            at = exact.time! * 1000;
          } else if (best != null) {
            at = sched + best.delay! * 1000;
          } else if (r.upd.isNotEmpty && r.upd[0].delay != null && r.upd[0].delay! > 0) {
            at = sched + r.upd[0].delay! * 1000;
          }
          isLive = true;
        }
        if (at < now - 20000) continue;
        final key = '${t.id}@${d.millisecondsSinceEpoch}';
        if (keys.contains(key)) continue;
        keys.add(key);
        list.add(Dep(key: key, at: at, sched: sched, live: isLive, head: file.h[t.head], trip: t.id, route: t.route, day: d.millisecondsSinceEpoch));
      }
    }
    list.sort((a, b) => a.at - b.at);
    return list;
  }

  // --- obavijesti ---
  Future<void> loadNews({bool force = false}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && now - _newsAt < 5 * 60000 - 5000) return;
    _newsAt = now;
    try {
      final r = await http.get(Uri.parse(kNewsUrl)).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      news = ((j['items'] as List?) ?? const []).map(_newsFrom).whereType<News>().toList();
    } catch (_) {
      _newsAt = now - 5 * 60000 + 60000; // novi pokušaj za minutu
    }
    classify();
    notifyListeners();
  }

  void classify() {
    final mine = <String>{};
    for (final g in S.groups) {
      for (final it in g.items) {
        mine.add(it.route.toUpperCase());
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final n in news) {
      n.mineLines = n.lines.where(mine.contains).toList();
      n.relevant = n.urgent || n.mineLines.isNotEmpty || (n.lines.isEmpty && n.at > 0 && now - n.at < 4 * 86400000);
    }
    int b(bool x) => x ? 1 : 0;
    news.sort((a, c) {
      final u = b(c.urgent) - b(a.urgent);
      if (u != 0) return u;
      final r = b(c.relevant) - b(a.relevant);
      if (r != 0) return r;
      return c.at - a.at;
    });
  }

  List<News> get unread => news.where((n) => n.relevant && !seen.contains(n.id)).toList();

  void markRead(Iterable<News> list) {
    for (final n in list) {
      if (!seen.contains(n.id)) seen.add(n.id);
    }
    if (seen.length > 200) seen = seen.sublist(seen.length - 200);
    _prefs.setString(kSeenKey, jsonEncode(seen));
    notifyListeners();
  }

  // --- grupe, favoriti, stanica ---
  String? addItem(Item it, {required bool toFav}) {
    if (toFav) {
      if (S.ttFav.any((f) => f.route == it.route && f.stop == it.stop)) return 'Već je među favoritima';
      S.ttFav.add(it);
      save();
      return 'Dodano u favorite: ${it.route} ${it.stop}';
    }
    final g = S.group;
    if (g.items.any((x) => x.same(it))) return 'Već je u grupi';
    g.items.add(it);
    save();
    return 'Dodano: ${it.route} ${it.stop} → ${it.head}';
  }

  void chooseStop(String name) {
    S.stStop = name;
    S.stRecent = [name, ...S.stRecent.where((n) => n != name)].take(6).toList();
    save();
  }

  List<Item> ttPicks() {
    final seenK = <String>{};
    final out = <Item>[];
    for (final g in S.groups) {
      for (final it in g.items) {
        final k = '${it.route}|${it.dir}|${it.stop}';
        if (seenK.add(k)) out.add(it);
      }
    }
    return out;
  }

  // --- prijenos postavki (isti kod kao u web verziji) ---
  String exportCode() => 'TRAM1:${base64.encode(utf8.encode(jsonEncode(S.groups.map((g) => g.toJson()).toList())))}';

  int importCode(String code) {
    final m = RegExp(r'TRAM1:([A-Za-z0-9+/=]+)').firstMatch(code);
    if (m == null) throw const FormatException('Kod nije ispravan');
    dynamic gs;
    try {
      gs = jsonDecode(utf8.decode(base64.decode(m.group(1)!)));
    } catch (_) {
      throw const FormatException('Kod nije ispravan');
    }
    if (gs is! List) throw const FormatException('Kod nije ispravan');
    var n = 0;
    for (final g in gs) {
      if (g is! Map || g['items'] is! List) continue;
      final items = (g['items'] as List).where((x) => x is Map && x['route'] != null && x['stop'] != null).map(Item.fromJson).toList();
      final name = '${g['name'] ?? 'Grupa'}';
      Group? ex;
      for (final x in S.groups) {
        if (x.name == name) ex = x;
      }
      if (ex != null) {
        for (final it in items) {
          if (!ex.items.any((y) => y.same(it))) ex.items.add(it);
        }
      } else {
        S.groups.add(Group(name.length > 30 ? name.substring(0, 30) : name, items));
      }
      n++;
    }
    save();
    return n;
  }
}
