// ZG Tram/Bus – polasci ZET-a uživo (Flutter verzija web aplikacije sonics7.github.io/tramvaji)
import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data.dart';
import 'sheet.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF10172C),
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  final m = AppModel();
  await m.init();
  runApp(ZgApp(m));
}

class ZgApp extends StatelessWidget {
  final AppModel m;
  const ZgApp(this.m, {super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ZG Tram/Bus',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: C.bg,
        colorScheme: const ColorScheme.dark(primary: C.accent, surface: C.sheet),
        textSelectionTheme: const TextSelectionThemeData(cursorColor: C.accent),
        useMaterial3: true,
      ),
      locale: const Locale('hr'),
      home: Home(m),
    );
  }
}

class Home extends StatefulWidget {
  final AppModel m;
  const Home(this.m, {super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  AppModel get m => widget.m;
  Timer? _draw, _rt, _news;
  bool sheetOpen = false;
  int tick = 0;

  // Red vožnje
  bool ttOpen = false, ttEdit = false;
  int ttIdx = -1;
  DateTime ttDay = dayStart(DateTime.now());
  bool _ttWantScroll = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    m.addListener(_changed);
    m.loadBase().then((_) => m.getLines()).catchError((_) => <Line>[]).whenComplete(() {
      if (mounted) setState(() {});
    });
    m.loadRt();
    m.loadNews(force: true);
    _draw = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!sheetOpen) setState(() => tick++);
    });
    _rt = Timer.periodic(const Duration(seconds: 30), (_) {
      if (sheetOpen) return;
      if ((m.S.mode == 'live' && m.S.group.items.isNotEmpty) || (m.S.mode == 'st' && m.S.stStop != null)) m.loadRt();
    });
    _news = Timer.periodic(const Duration(seconds: 60), (_) => m.loadNews());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    m.removeListener(_changed);
    _draw?.cancel();
    _rt?.cancel();
    _news?.cancel();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      m.loadNews();
      m.loadRt();
      setState(() => tick++);
    }
  }

  void setMode(String mode) {
    m.S.mode = mode;
    if (mode == 'tt') {
      ttOpen = false;
      ttEdit = false;
    }
    m.save();
    if (mode != 'tt') m.loadRt();
  }

  Future<void> sheet(SheetView v) async {
    setState(() => sheetOpen = true);
    final r = await openSheet(context, m, v);
    if (!mounted) return;
    sheetOpen = false;
    if (r is SheetResult && r.favAdded) ttOpen = false;
    m.classify();
    m.save();
    if (m.S.mode == 'tt') _ttWantScroll = true;
    m.loadRt();
    setState(() {});
  }

  void openNews() {
    m.markRead(m.news.where((n) => n.relevant));
    sheet(SheetView('news'));
  }

  @override
  Widget build(BuildContext context) {
    final mode = m.S.mode;
    final unread = m.unread;
    Widget body;
    if (mode == 'tt') {
      body = buildTT();
    } else if (mode == 'st') {
      body = StationView(m, tick: tick, onPick: () => sheet(SheetView('stpick')), onTrip: (d, stop) => sheet(SheetView('trip', trip: d.trip, route: d.route, stop: stop, day: DateTime.fromMillisecondsSinceEpoch(d.day))));
    } else {
      body = buildLive();
    }
    final showBanner = unread.isNotEmpty && !sheetOpen;
    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        bottom: false,
        child: Stack(children: [
          Positioned.fill(child: Padding(padding: EdgeInsets.only(bottom: showBanner ? 76 : 0), child: body)),
          if (showBanner)
            Positioned(left: 10, right: 10, bottom: 10, child: NewsBanner(m, unread, onOpen: openNews, onClose: () => m.markRead(m.news.where((n) => n.relevant)))),
        ]),
      ),
      bottomNavigationBar: TabBarZ(
        mode: mode,
        unread: unread.length,
        onMode: setMode,
        onMap: () => sheet(SheetView('map')),
        onNews: () => sheet(SheetView('news')),
      ),
    );
  }

  // ---------------- Uživo ----------------
  Widget buildLive() {
    final S = m.S;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Row(children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (var i = 0; i < S.groups.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: GestureDetector(
                      onTap: () {
                        S.cur = i;
                        m.save();
                        m.loadRt();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(color: i == S.cur ? C.accent : C.card, borderRadius: BorderRadius.circular(999)),
                        child: Text(S.groups[i].name, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: i == S.cur ? C.onAccent : C.muted)),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          RoundIcon(Icons.edit_outlined, () => sheet(SheetView('group'))),
        ]),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
          Board(child: LiveBoard(m, tick: tick, onAdd: () => sheet(SheetView('lines', tab: 'tram')))),
          const SizedBox(height: 12),
          Text(liveStatus(), textAlign: TextAlign.center, style: const TextStyle(color: C.sched, fontSize: 12)),
        ]),
      ),
    ]);
  }

  String liveStatus() {
    final parts = <String>[];
    if (m.rtErr.isNotEmpty) {
      parts.add('Uživo nedostupno (${m.rtErr}) – prikaz po voznom redu');
    } else if (m.rtAt > 0) {
      final d = DateTime.fromMillisecondsSinceEpoch(m.rtAt);
      parts.add('Uživo osvježeno u ${d.hour}:${pad2(d.minute)}:${pad2(d.second)}');
    }
    if (m.meta != null) parts.add('vozni red ${m.meta!['version']}');
    return parts.join(' · ');
  }

  // ---------------- Red vožnje ----------------
  Widget buildTT() {
    final t = m.S.tt;
    if (!ttOpen || t == null) {
      return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 24), children: [
        TTFavs(
          m,
          tick: tick,
          edit: ttEdit,
          onEdit: () => setState(() => ttEdit = !ttEdit),
          onOpen: (i) {
            m.S.tt = m.S.ttFav[i];
            ttIdx = i;
            ttOpen = true;
            ttDay = dayStart(DateTime.now());
            _ttWantScroll = true;
            m.save();
            m.getLines().catchError((_) => <Line>[]).then((_) {
              if (mounted) setState(() {});
            });
          },
          onPick: () => sheet(SheetView('lines', tab: 'tram', pickTT: true)),
        ),
      ]);
    }
    return TTDetail(
      m,
      key: ValueKey('tt-${t.route}-${t.dir}-${t.stop}-${ymd(ttDay)}'),
      tick: tick,
      day: ttDay,
      scrollToNext: _ttWantScroll,
      onScrolled: () => _ttWantScroll = false,
      onBack: () => setState(() => ttOpen = false),
      onDir: (LineDir d) {
        final cur = m.S.tt!;
        final upd = Item(route: cur.route, dir: d.d, stop: cur.stop, head: d.h, bus: cur.bus);
        m.S.tt = upd;
        if (ttIdx >= 0 && ttIdx < m.S.ttFav.length && m.S.ttFav[ttIdx].route == upd.route && m.S.ttFav[ttIdx].stop == upd.stop) m.S.ttFav[ttIdx] = upd;
        _ttWantScroll = true;
        m.save();
      },
      onDay: (DateTime d) {
        setState(() {
          ttDay = d;
          _ttWantScroll = true;
        });
      },
      onCal: () async {
        setState(() => sheetOpen = true);
        final d = await pickDate(context, m, ttDay);
        sheetOpen = false;
        if (!mounted) return;
        setState(() {
          if (d != null) ttDay = d;
          _ttWantScroll = true;
        });
      },
      onTrip: (id) => sheet(SheetView('trip', trip: id, route: t.route, stop: t.stop, day: ttDay)),
      ttIdxFix: (Item upd) {
        if (ttIdx >= 0 && ttIdx < m.S.ttFav.length && m.S.ttFav[ttIdx].route == upd.route && m.S.ttFav[ttIdx].stop == upd.stop) m.S.ttFav[ttIdx] = upd;
      },
    );
  }
}

class RoundIcon extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double size;
  const RoundIcon(this.icon, this.onTap, {super.key, this.size = 38});
  @override
  Widget build(BuildContext context) => Material(
        color: C.card,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: size, height: size, child: Icon(icon, size: 19, color: Colors.white)),
        ),
      );
}

// ---------------- Donji izbornik ----------------
class TabBarZ extends StatelessWidget {
  final String mode;
  final int unread;
  final ValueChanged<String> onMode;
  final VoidCallback onMap, onNews;
  const TabBarZ({super.key, required this.mode, required this.unread, required this.onMode, required this.onMap, required this.onNews});

  Widget _btn(IconData ic, IconData icOn, String label, bool on, VoidCallback tap, {int badge = 0}) {
    return Expanded(
      child: InkWell(
        onTap: tap,
        borderRadius: BorderRadius.circular(12),
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
          if (on) Positioned(top: -6, child: Container(width: 34, height: 3, decoration: const BoxDecoration(color: C.accent, borderRadius: BorderRadius.vertical(bottom: Radius.circular(3))))),
          Padding(
            padding: const EdgeInsets.fromLTRB(1, 5, 1, 3),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(on ? icOn : ic, size: 25, color: on ? C.accent : C.tabIdle),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label, maxLines: 1, softWrap: false, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: on ? C.accent : C.tabIdle)),
              ),
            ]),
          ),
          if (badge > 0)
            Positioned(
              top: 0,
              right: 14,
              child: Container(
                constraints: const BoxConstraints(minWidth: 18),
                height: 18,
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: C.orange, borderRadius: BorderRadius.circular(9)),
                child: Text('$badge', style: const TextStyle(color: Color(0xFF1A1300), fontSize: 11, fontWeight: FontWeight.w800)),
              ),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // veći font u postavkama mobitela ne smije razvući izbornik (kao u web verziji)
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Container(
      decoration: const BoxDecoration(color: C.tabbar, border: Border(top: BorderSide(color: Color(0xFF263257)))),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
          child: Row(children: [
            _btn(Icons.timer_outlined, Icons.timer, 'Uživo', mode == 'live', () => onMode('live')),
            _btn(Icons.location_on_outlined, Icons.location_on, 'Stanica', mode == 'st', () => onMode('st')),
            _btn(Icons.calendar_month_outlined, Icons.calendar_month, 'Red vožnje', mode == 'tt', () => onMode('tt')),
            _btn(Icons.map_outlined, Icons.map, 'Karta', false, onMap),
            _btn(Icons.notifications_none, Icons.notifications, 'Obavijesti', false, onNews, badge: unread),
          ]),
        ),
      ),
      ),
    );
  }
}

// ---------------- Traka s obavijesti ----------------
class NewsBanner extends StatelessWidget {
  final AppModel m;
  final List<News> unread;
  final VoidCallback onOpen, onClose;
  const NewsBanner(this.m, this.unread, {super.key, required this.onOpen, required this.onClose});
  @override
  Widget build(BuildContext context) {
    final n = unread.first;
    final fg = n.urgent ? Colors.white : const Color(0xFF1A1300);
    final more = (n.urgent
            ? 'Izvanredna obavijest'
            : n.mineLines.isNotEmpty
                ? 'Linij${n.mineLines.length > 1 ? 'e ' : 'a '}${n.mineLines.join(', ')}'
                : 'Izmjena u prometu') +
        (unread.length > 1 ? ' · još ${unread.length - 1}' : '') +
        ' · dodirni za cijelu vijest';
    return Material(
      color: n.urgent ? C.danger : C.orange,
      elevation: 8,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Row(children: [
            Icon(Icons.warning_amber_rounded, color: fg, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 15, height: 1.25)),
                const SizedBox(height: 2),
                Text(more, style: TextStyle(color: fg.withValues(alpha: 0.85), fontSize: 12)),
              ]),
            ),
            IconButton(onPressed: onClose, icon: Icon(Icons.close, size: 18, color: fg.withValues(alpha: 0.8))),
          ]),
        ),
      ),
    );
  }
}

// ---------------- Ploča Uživo ----------------
class LiveBoard extends StatefulWidget {
  final AppModel m;
  final int tick;
  final VoidCallback onAdd;
  const LiveBoard(this.m, {super.key, required this.tick, required this.onAdd});
  @override
  State<LiveBoard> createState() => _LiveBoardState();
}

class _LiveBoardState extends State<LiveBoard> {
  Map<String, StopFile?> files = {};
  String? err;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant LiveBoard old) {
    super.didUpdateWidget(old);
    _load();
  }

  Future<void> _load() async {
    final m = widget.m;
    final items = List<Item>.from(m.S.group.items);
    if (items.isEmpty) return;
    try {
      await m.loadBase();
    } catch (e) {
      if (mounted) {
        setState(() {
          err = '$e';
          loading = false;
        });
      }
      return;
    }
    final out = <String, StopFile?>{};
    for (final it in items) {
      if (out.containsKey(it.stop)) continue;
      try {
        out[it.stop] = await m.stopFile(it.stop);
      } catch (_) {
        out[it.stop] = files[it.stop];
      }
    }
    if (!mounted) return;
    setState(() {
      files = out;
      err = null;
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final g = m.S.group;
    final head = const Padding(
      padding: EdgeInsets.fromLTRB(0, 4, 0, 8),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('🚋 ZET', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 2, color: C.muted, fontSize: 15)),
        Text('MINUTA DO POLASKA', style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1.5, color: C.muted, fontSize: 12)),
      ]),
    );
    if (g.items.isEmpty) {
      return Column(children: [
        head,
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 20, 0, 16),
          child: Column(children: [
            Text('U grupi „${g.name}” još nema linija.', textAlign: TextAlign.center, style: const TextStyle(color: C.muted, height: 1.5)),
            const SizedBox(height: 10),
            Btn('＋ Dodaj liniju', widget.onAdd, wide: false),
          ]),
        ),
      ]);
    }
    if (err != null && files.isEmpty) {
      return Column(children: [head, Padding(padding: const EdgeInsets.all(16), child: Text('Vozni red nije dostupan.\n$err', textAlign: TextAlign.center, style: const TextStyle(color: C.muted)))]);
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final rows = <Widget>[];
    for (var i = 0; i < g.items.length; i++) {
      final it = g.items[i];
      final has = files.containsKey(it.stop);
      final f = files[it.stop];
      final next = f != null ? m.departures(f, it, now) : <Dep>[];
      final headTxt = next.isNotEmpty ? next.first.head : it.head;
      final live = next.any((x) => x.live);
      Widget mins;
      if (!has) {
        mins = Text(loading ? '…' : '', style: const TextStyle(color: C.muted, fontSize: 15));
      } else if (f == null) {
        mins = const Text('stanica nije u voznom redu', style: TextStyle(color: C.muted, fontSize: 15));
      } else if (next.isEmpty) {
        mins = const Text('nema polazaka', style: TextStyle(color: C.muted, fontSize: 15));
      } else {
        final parts = <Widget>[];
        for (var k = 0; k < next.length; k++) {
          if (k > 0) parts.add(const Padding(padding: EdgeInsets.symmetric(horizontal: 5), child: Text('·', style: TextStyle(color: C.sched, fontSize: 16))));
          parts.add(_min(next[k].at, now, k == 0));
        }
        mins = Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: parts);
      }
      rows.add(Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: C.line))),
        child: Row(children: [
          LineBadge(it.route, it.bus == 1),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${it.stop} →', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.muted, fontSize: 13, height: 1.2)),
              Text(headTxt, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17, height: 1.2)),
            ]),
          ),
          const SizedBox(width: 6),
          mins,
          Dot(live),
        ]),
      ));
    }
    return Column(children: [head, ...rows]);
  }

  Widget _min(int at, int now, bool first) {
    final mm = ((at - now) / 60000).floor();
    if (mm < 1) return first ? const Text('sada', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: C.live)) : const Text('0', style: TextStyle(color: C.muted, fontSize: 17));
    if (mm >= 60) {
      final d = DateTime.fromMillisecondsSinceEpoch(at);
      final t = '${d.hour}:${pad2(d.minute)}';
      return first ? Text(t, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)) : Text(t, style: const TextStyle(color: C.muted, fontSize: 17));
    }
    return first ? Text('$mm', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700)) : Text('$mm', style: const TextStyle(color: C.muted, fontSize: 17));
  }
}

// ---------------- Stanica: svi polasci u sljedeća 2 sata ----------------
class StationView extends StatefulWidget {
  final AppModel m;
  final int tick;
  final VoidCallback onPick;
  final void Function(Dep d, String stop) onTrip;
  const StationView(this.m, {super.key, required this.tick, required this.onPick, required this.onTrip});
  @override
  State<StationView> createState() => _StationViewState();
}

class _StationViewState extends State<StationView> {
  StopFile? file;
  String? fileFor;
  String? err;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant StationView old) {
    super.didUpdateWidget(old);
    _load();
  }

  Future<void> _load() async {
    final m = widget.m;
    final stop = m.S.stStop;
    if (stop == null) return;
    if (fileFor != stop) loading = true;
    try {
      await m.loadBase();
      await m.getLines();
      final f = await m.stopFile(stop);
      if (!mounted || m.S.stStop != stop) return;
      setState(() {
        file = f;
        fileFor = stop;
        err = null;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        err = '$e';
        loading = false;
      });
    }
  }

  Future<void> _near() async {
    final m = widget.m;
    try {
      await m.loadBase();
      if (!mounted) return;
      toast(context, 'Tražim lokaciju…');
      final c = await locate();
      String? best;
      double bd = 1e18;
      for (final s in m.stops!) {
        if (s.lat == null || s.lon == null) continue;
        final d = distM(c.$1, c.$2, s.lat!, s.lon!);
        if (d < bd) {
          bd = d;
          best = s.n;
        }
      }
      if (best != null) {
        m.chooseStop(best);
        if (mounted) toast(context, 'Najbliža: $best (${fmtDist(bd)})');
        m.loadRt();
      }
    } catch (e) {
      if (mounted) toast(context, errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final stop = m.S.stStop;
    final recent = m.S.stRecent;
    Widget? chips;
    if (recent.length > 1 || (recent.isNotEmpty && stop == null)) {
      chips = Padding(
        padding: const EdgeInsets.only(top: 12),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final n in recent)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: GestureDetector(
                  onTap: () {
                    m.chooseStop(n);
                    m.loadRt();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(color: n == stop ? C.accent : C.field, borderRadius: BorderRadius.circular(999)),
                    child: Text(n, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: n == stop ? C.onAccent : C.muted)),
                  ),
                ),
              ),
          ]),
        ),
      );
    }
    if (stop == null) {
      return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 24), children: [
        Board(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Svi polasci s jedne stanice', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('Odaberi stanicu i vidjet ćeš sve tramvaje i autobuse koji kroz nju prolaze u sljedeća 2 sata, u oba smjera.', style: TextStyle(color: C.muted, fontSize: 14, height: 1.45)),
            const SizedBox(height: 4),
            Btn('🔍 Odaberi stanicu', widget.onPick),
            Padding(padding: const EdgeInsets.only(top: 0), child: Btn('📍 Najbliža stanica', _near, kind: 'ghost')),
            if (chips != null) chips,
          ]),
        ),
      ]);
    }
    final f = m.S.stF;
    final children = <Widget>[
      Board(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('STANICA', style: TextStyle(color: C.muted, fontSize: 11, letterSpacing: 1.3, fontWeight: FontWeight.w700)),
                Text(stop, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700, height: 1.2)),
              ]),
            ),
            Btn('Promijeni', widget.onPick, wide: false, pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), font: 14),
          ]),
          if (chips != null) chips,
          Seg(
            margin: const EdgeInsets.only(top: 12),
            items: const [('all', 'Sve'), ('tram', 'Tramvaji'), ('bus', 'Autobusi')],
            value: f,
            onChanged: (v) {
              m.S.stF = v;
              m.save();
            },
          ),
        ]),
      ),
      const SizedBox(height: 12),
    ];
    String note = '';
    if (err != null && file == null) {
      children.add(Board(child: Padding(padding: const EdgeInsets.all(16), child: Text('Vozni red nije dostupan.\n$err', textAlign: TextAlign.center, style: const TextStyle(color: C.muted)))));
    } else if (loading || fileFor != stop) {
      children.add(const Board(child: Padding(padding: EdgeInsets.all(16), child: Text('Učitavam…', textAlign: TextAlign.center, style: TextStyle(color: C.muted)))));
    } else if (file == null) {
      children.add(const Board(child: Padding(padding: EdgeInsets.all(16), child: Text('Ova stanica više nije u voznom redu.', textAlign: TextAlign.center, style: TextStyle(color: C.muted)))));
    } else {
      final isBus = <String, bool>{for (final l in m.lines ?? const <Line>[]) l.r: l.bus == 1};
      final now = DateTime.now().millisecondsSinceEpoch;
      const ahead = 2 * 3600000;
      final all = m.depList(file!, now, (t) => f == 'all' || (f == 'bus') == (isBus[t.route] ?? false), ahead + 30 * 60000).where((x) => x.at <= now + ahead).toList();
      if (all.isEmpty) {
        children.add(Board(
            child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 20, 14, 16),
                child: Text('U sljedeća 2 sata nema polazaka${f == 'all' ? '' : f == 'bus' ? ' autobusa' : ' tramvaja'} s ove stanice.', textAlign: TextAlign.center, style: const TextStyle(color: C.muted)))));
      } else {
        children.add(Board(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            for (var i = 0; i < all.length; i++) _row(all[i], i, now, isBus[all[i].route] ?? false, stop),
          ]),
        ));
      }
      final n = all.length;
      final parts = ['Sljedeća 2 sata · $n ${(n % 10 == 1 && n % 100 != 11) ? 'polazak' : 'polazaka'}'];
      if (m.rtErr.isNotEmpty) {
        parts.add('uživo nedostupno – po voznom redu');
      } else if (m.rtAt > 0) {
        final d = DateTime.fromMillisecondsSinceEpoch(m.rtAt);
        parts.add('uživo ${d.hour}:${pad2(d.minute)}:${pad2(d.second)}');
      }
      note = '${parts.join(' · ')}. Dodirni polazak za cijelu vožnju.';
    }
    if (note.isNotEmpty) children.add(Padding(padding: const EdgeInsets.only(top: 12), child: Text(note, textAlign: TextAlign.center, style: const TextStyle(color: C.sched, fontSize: 12))));
    return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 24), children: children);
  }

  Widget _row(Dep x, int i, int now, bool bus, String stop) {
    final mm = ((x.at - now) / 60000).floor();
    final dl = x.live ? ((x.at - x.sched) / 60000).round() : 0;
    return InkWell(
      onTap: () => widget.onTrip(x, stop),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: C.line))),
        child: Row(children: [
          SizedBox(
            width: 64,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(hmMs(x.at), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
              Text(mm < 1 ? 'sada' : 'za $mm min', style: TextStyle(fontSize: 12, color: mm < 1 ? C.live : C.muted, fontWeight: mm < 1 ? FontWeight.w700 : FontWeight.w400)),
            ]),
          ),
          const SizedBox(width: 10),
          LineBadge.small(x.route, bus),
          const SizedBox(width: 10),
          Expanded(child: Text('→ ${x.head}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
          if (dl != 0) Padding(padding: const EdgeInsets.only(left: 6), child: DelayTag(dl)),
          Dot(x.live),
        ]),
      ),
    );
  }
}

// ---------------- Red vožnje: favoriti ----------------
class TTFavs extends StatefulWidget {
  final AppModel m;
  final int tick;
  final bool edit;
  final VoidCallback onEdit, onPick;
  final ValueChanged<int> onOpen;
  const TTFavs(this.m, {super.key, required this.tick, required this.edit, required this.onEdit, required this.onOpen, required this.onPick});
  @override
  State<TTFavs> createState() => _TTFavsState();
}

class _TTFavsState extends State<TTFavs> {
  final Map<String, StopFile?> files = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant TTFavs old) {
    super.didUpdateWidget(old);
    _load();
  }

  Future<void> _load() async {
    final m = widget.m;
    try {
      await m.loadBase();
    } catch (_) {
      return;
    }
    var changed = false;
    for (final f in List<Item>.from(m.S.ttFav)) {
      try {
        final sf = await m.stopFile(f.stop);
        if (!files.containsKey(f.stop) || files[f.stop] != sf) {
          files[f.stop] = sf;
          changed = true;
        }
      } catch (_) {}
    }
    if (changed && mounted) setState(() {});
  }

  String? _next(Item f) {
    final m = widget.m;
    final fl = files[f.stop];
    if (fl == null || m.services == null) return null;
    final d = dayStart(DateTime.now());
    final date8 = ymd(d), nowSec = (DateTime.now().millisecondsSinceEpoch - d.millisecondsSinceEpoch) / 1000;
    int? best;
    for (final t in fl.t) {
      if (t.route != f.route || t.dir != f.dir || t.sec < nowSec - 30) continue;
      if (best != null && t.sec >= best) continue;
      if (m.svcOn(t.svc, date8, jsDow(d))) best = t.sec;
    }
    return best == null ? '' : hmSec(best);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final favs = m.S.ttFav;
    final picks = m.ttPicks().where((it) => !favs.any((f) => f.route == it.route && f.stop == it.stop)).toList();
    final rows = <Widget>[];
    for (var i = 0; i < favs.length; i++) {
      final f = favs[i];
      final where = Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${f.stop} →', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.muted, fontSize: 13, height: 1.2)),
          Text(f.head, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17, height: 1.2)),
        ]),
      );
      Widget row;
      if (widget.edit) {
        row = Row(children: [
          LineBadge(f.route, f.bus == 1),
          const SizedBox(width: 10),
          where,
          CtlBtn('▲', () {
            if (i > 0) {
              favs.insert(i - 1, favs.removeAt(i));
              m.save();
            }
          }),
          CtlBtn('▼', () {
            if (i < favs.length - 1) {
              favs.insert(i + 1, favs.removeAt(i));
              m.save();
            }
          }),
          CtlBtn('✕', () {
            favs.removeAt(i);
            if (favs.isEmpty && widget.edit) widget.onEdit();
            m.save();
          }, danger: true),
        ]);
      } else {
        final nx = _next(f);
        row = InkWell(
          onTap: () => widget.onOpen(i),
          child: Row(children: [
            LineBadge(f.route, f.bus == 1),
            const SizedBox(width: 10),
            where,
            if (nx != null)
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(nx.isEmpty ? 'danas više' : 'sljedeći', style: const TextStyle(fontSize: 11, color: C.muted, fontWeight: FontWeight.w500)),
                Text(nx.isEmpty ? 'nema' : nx, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
              ]),
            const Padding(padding: EdgeInsets.only(left: 4), child: Text('›', style: TextStyle(color: C.muted, fontSize: 24))),
          ]),
        );
      }
      rows.add(Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: C.line))),
        child: row,
      ));
    }
    return Board(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 4, 0, 2),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('⭐ FAVORITI', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 2, color: C.muted, fontSize: 15)),
            if (favs.isNotEmpty) LinkBtn(widget.edit ? 'Gotovo' : 'Uredi', widget.onEdit),
          ]),
        ),
        if (favs.isEmpty)
          const Padding(padding: EdgeInsets.fromLTRB(0, 20, 0, 16), child: Center(child: Text('Još nema favorita. Dodaj linije čiji red vožnje često gledaš.', textAlign: TextAlign.center, style: TextStyle(color: C.muted, height: 1.5)))),
        ...rows,
        Padding(padding: const EdgeInsets.only(bottom: 10), child: Btn('＋ Dodaj liniju u favorite', widget.onPick)),
        if (picks.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(0, 4, 0, 10),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.line))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(padding: EdgeInsets.fromLTRB(0, 10, 0, 6), child: Text('BRZO DODAJ IZ SVOJIH GRUPA', style: TextStyle(color: C.muted, fontSize: 13, letterSpacing: 1))),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final it in picks)
                  GestureDetector(
                    onTap: () {
                      favs.add(Item(route: it.route, dir: it.dir, stop: it.stop, head: it.head, bus: it.bus));
                      m.save();
                      toast(context, 'Dodano u favorite');
                    },
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(5, 5, 9, 5),
                      decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(10)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Text('＋ ', style: TextStyle(color: C.muted, fontSize: 13)),
                        LineBadge.tiny(it.route, it.bus == 1),
                        const SizedBox(width: 6),
                        Flexible(child: Text('${it.stop} → ${it.head}', style: const TextStyle(color: C.muted, fontSize: 13))),
                      ]),
                    ),
                  ),
              ]),
            ]),
          ),
      ]),
    );
  }
}

class CtlBtn extends StatelessWidget {
  final String t;
  final VoidCallback onTap;
  final bool danger;
  const CtlBtn(this.t, this.onTap, {super.key, this.danger = false});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(width: 34, height: 34, child: Center(child: Text(t, style: TextStyle(color: danger ? C.danger : C.muted, fontSize: 16)))),
      );
}

// ---------------- Red vožnje: jedna linija ----------------
class TTDetail extends StatefulWidget {
  final AppModel m;
  final int tick;
  final DateTime day;
  final bool scrollToNext;
  final VoidCallback onScrolled, onBack, onCal;
  final ValueChanged<LineDir> onDir;
  final ValueChanged<DateTime> onDay;
  final ValueChanged<String> onTrip;
  final ValueChanged<Item> ttIdxFix;
  const TTDetail(this.m,
      {super.key, required this.tick, required this.day, required this.scrollToNext, required this.onScrolled, required this.onBack, required this.onDir, required this.onDay, required this.onCal, required this.onTrip, required this.ttIdxFix});
  @override
  State<TTDetail> createState() => _TTDetailState();
}

class _TTDetailState extends State<TTDetail> {
  StopFile? file;
  bool loaded = false;
  String? err;
  final nextKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final m = widget.m;
    final t = m.S.tt!;
    try {
      await m.loadBase();
      await m.getLines();
      final f = await m.stopFile(t.stop);
      if (!mounted) return;
      setState(() {
        file = f;
        loaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        err = '$e';
        loaded = true;
      });
    }
  }

  void _maybeScroll() {
    if (!widget.scrollToNext) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = nextKey.currentContext;
      if (c != null) {
        Scrollable.ensureVisible(c, alignment: 0.5, duration: const Duration(milliseconds: 250));
        widget.onScrolled();
      } else if (loaded) {
        widget.onScrolled();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final t = m.S.tt!;
    final L = m.line(t.route);
    final si = m.stopIdx[t.stop];
    bool okDir(LineDir d) {
      final k = si == null ? -1 : d.s.indexOf(si);
      return k >= 0 && k < d.s.length - 1;
    }

    // smjer u kojem linija s ove stanice ne polazi -> prebaci na drugi
    if (L != null && si != null && !L.d.any((d) => d.d == t.dir && okDir(d))) {
      LineDir? alt;
      for (final d in L.d) {
        if (okDir(d)) {
          alt = d;
          break;
        }
      }
      if (alt != null) {
        final a = alt;
        WidgetsBinding.instance.addPostFrameCallback((_) => widget.onDir(a));
      }
    }

    final dirs = L == null
        ? <Widget>[]
        : [
            for (final d in L.d)
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    if (!okDir(d)) {
                      toast(context, 'U tom smjeru linija s ove stanice ne polazi');
                      return;
                    }
                    widget.onDir(d);
                  },
                  child: Opacity(
                    opacity: okDir(d) ? 1 : 0.45,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: d.d == t.dir ? C.accent : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('→ ${d.h}', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.15, color: d.d == t.dir ? C.onAccent : C.muted)),
                        if (!okDir(d)) Text(si != null && d.s.indexOf(si) == d.s.length - 1 ? 'ovdje završava' : 'ne staje ovdje', style: const TextStyle(fontSize: 10, color: C.muted)),
                      ]),
                    ),
                  ),
                ),
              ),
          ];

    final d = widget.day;
    final today = dayStart(DateTime.now());
    final rel = (d.difference(today).inHours / 24).round();
    final dn = dani[jsDow(d)];
    final dayTxt = '${rel == 0 ? 'Danas, ' : rel == 1 ? 'Sutra, ' : rel == -1 ? 'Jučer, ' : '${dn[0].toUpperCase()}${dn.substring(1)}, '}${d.day}. ${mjeseci[d.month - 1]} ${d.year}.';

    final children = <Widget>[
      Board(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Flexible(child: Text.rich(TextSpan(children: [const TextSpan(text: 'Stanica: ', style: TextStyle(color: C.muted, fontSize: 14)), TextSpan(text: t.stop, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))]))),
            LinkBtn('‹ Favoriti', widget.onBack),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          RoundIcon(Icons.chevron_left, () => widget.onDay(DateTime(d.year, d.month, d.day - 1))),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              onTap: widget.onCal,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14)),
                child: Column(children: [
                  Text(dayTxt, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  const Text('dodirni za kalendar', style: TextStyle(fontSize: 11, color: C.muted)),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 8),
          RoundIcon(Icons.chevron_right, () => widget.onDay(DateTime(d.year, d.month, d.day + 1))),
        ]),
      ),
    ];

    if (!loaded) {
      children.add(const Note('Učitavam…'));
    } else if (err != null) {
      children.add(Note('Vozni red nije dostupan ($err).'));
    } else if (file == null) {
      children.add(Note('Stanica „${t.stop}” nije u trenutnom voznom redu.'));
    } else {
      children.addAll(_hours(file!, t, d, rel, today));
    }

    _maybeScroll();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.cardBorder)),
          child: Row(children: [
            InkWell(onTap: widget.onBack, child: const Padding(padding: EdgeInsets.fromLTRB(0, 0, 8, 4), child: Text('‹', style: TextStyle(fontSize: 28, height: 1, color: C.accent)))),
            LineBadge(t.route, t.bus == 1),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(12)),
                child: Row(children: dirs),
              ),
            ),
          ]),
        ),
      ),
      Expanded(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children))),
    ]);
  }

  List<Widget> _hours(StopFile f, Item tt, DateTime d, int rel, DateTime today) {
    final m = widget.m;
    final date8 = ymd(d);
    final seenTrip = <String>{};
    final list = <(int, String, String)>[]; // sec, head, id
    for (final t in f.t) {
      if (t.route != tt.route || t.dir != tt.dir || seenTrip.contains(t.id)) continue;
      if (!m.svcOn(t.svc, date8, jsDow(d))) continue;
      seenTrip.add(t.id);
      list.add((t.sec, f.h[t.head], t.id));
    }
    list.sort((a, b) => a.$1 - b.$1);
    if (list.isEmpty) {
      final to = '${m.meta?['to'] ?? ''}';
      final until = to.length == 8 ? '${to.substring(6, 8)}. ${to.substring(4, 6)}. ${to.substring(0, 4)}.' : '';
      return [Note('Za ovaj dan nema planiranih polazaka linije ${tt.route} s ove stanice u tom smjeru.${to.length == 8 && date8.compareTo(to) > 0 ? ' Objavljeni vozni red vrijedi do $until' : ''}')];
    }
    final hc = <String, int>{};
    for (final x in list) {
      hc[x.$2] = (hc[x.$2] ?? 0) + 1;
    }
    final mainHead = (hc.keys.toList()..sort((a, b) => hc[b]! - hc[a]!)).first;
    final nowSec = rel == 0 ? (DateTime.now().millisecondsSinceEpoch - today.millisecondsSinceEpoch) / 1000 : null;
    var nextDone = false;
    final hours = <int, List<(int, String, String)>>{};
    for (final x in list) {
      (hours[x.$1 ~/ 3600] ??= []).add(x);
    }
    final hs = hours.keys.toList()..sort();
    final rows = <Widget>[];
    for (var r = 0; r < hs.length; r++) {
      final h = hs[r];
      final cells = <Widget>[];
      for (final x in hours[h]!) {
        var cls = '';
        if (nowSec != null) {
          if (x.$1 < nowSec - 30) {
            cls = 'past';
          } else if (!nextDone) {
            cls = 'next';
            nextDone = true;
          }
        }
        final isNext = cls == 'next';
        cells.add(GestureDetector(
          key: isNext ? nextKey : null,
          onTap: () => widget.onTrip(x.$3),
          child: Opacity(
            opacity: cls == 'past' ? 0.35 : 1,
            child: Container(
              constraints: const BoxConstraints(minWidth: 58),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: isNext ? C.accent : C.field, borderRadius: BorderRadius.circular(9)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(hmSec(x.$1), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: isNext ? C.onAccent : Colors.white, fontFeatures: const [FontFeature.tabularFigures()])),
                if (x.$2 != mainHead)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 90),
                    child: Text(x.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: isNext ? C.onAccent : C.orange)),
                  ),
              ]),
            ),
          ),
        ));
      }
      rows.add(Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(border: r == 0 ? null : const Border(top: BorderSide(color: C.line))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 34, child: Text(pad2(h % 24), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: C.accent, height: 1.36))),
          const SizedBox(width: 10),
          Expanded(child: Wrap(spacing: 6, runSpacing: 6, children: cells)),
        ]),
      ));
    }
    final others = hc.keys.where((k) => k != mainHead).toList();
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
        child: Text('${list.length} polazaka · prvi ${hmSec(list.first.$1)} · zadnji ${hmSec(list.last.$1)} · smjer $mainHead', style: const TextStyle(color: C.muted, fontSize: 13)),
      ),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.cardBorder)),
        child: Column(children: rows),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 10, 2, 0),
        child: Text.rich(
          TextSpan(style: const TextStyle(color: C.muted, fontSize: 12, height: 1.5), children: [
            const TextSpan(text: 'Vremena su planirani polasci sa stanice '),
            TextSpan(text: tt.stop, style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
            const TextSpan(text: ' po ZET-ovom voznom redu'),
            if (others.isNotEmpty) ...[
              const TextSpan(text: '; '),
              const TextSpan(text: 'narančasti natpis', style: TextStyle(color: C.orange, fontWeight: FontWeight.w600)),
              TextSpan(text: ' = vožnja završava drugdje (${others.join(', ')})'),
            ],
            const TextSpan(text: '. Dodirni vrijeme za cijelu vožnju sa svim stanicama.'),
          ]),
        ),
      ),
    ];
  }
}
