// Donji listovi (kao .sheet u web verziji): uređivanje grupe, dodavanje linije, obavijesti,
// odabir stanice, cijela vožnja, karta vozila; i kalendar (hrvatski, tjedan od ponedjeljka).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'data.dart';
import 'ui.dart';

class NearStop {
  final int i;
  final double? d;
  NearStop(this.i, this.d);
}

class SheetView {
  String v;
  String tab;
  String q;
  List<NearStop>? near;
  String? line;
  int di;
  String q2;
  Map<int, double>? dist;
  int? scrollTo;
  int si;
  String? trip, route, stop;
  DateTime? day;
  bool pickTT;
  SheetView(this.v, {this.tab = 'tram', this.q = '', this.near, this.line, this.di = 0, this.q2 = '', this.dist, this.si = 0, this.trip, this.route, this.stop, this.day, this.pickTT = false});
}

class SheetResult {
  bool favAdded = false;
}

class LocErr implements Exception {
  final String msg;
  LocErr(this.msg);
  @override
  String toString() => msg;
}

String errText(Object e) {
  if (e is LocErr) return e.msg;
  if (e is FormatException) return e.message;
  return 'lokacija nije dostupna';
}

Future<(double, double)> locate() async {
  if (!await Geolocator.isLocationServiceEnabled()) throw LocErr('lokacija je isključena na mobitelu');
  var p = await Geolocator.checkPermission();
  if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
  if (p == LocationPermission.denied || p == LocationPermission.deniedForever) throw LocErr('pristup lokaciji nije dopušten');
  try {
    final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)));
    return (pos.latitude, pos.longitude);
  } catch (_) {
    final last = await Geolocator.getLastKnownPosition();
    if (last != null) return (last.latitude, last.longitude);
    throw LocErr('lokacija nije dostupna');
  }
}

Future<void> openUrl(String u) async {
  try {
    await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

Future<SheetResult?> openSheet(BuildContext context, AppModel m, SheetView v) {
  return showModalBottomSheet<SheetResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x99050916),
    enableDrag: v.v != 'map',
    builder: (ctx) => SheetHost(m: m, initial: v),
  );
}

class SheetHead extends StatelessWidget {
  final String title;
  final VoidCallback onDone;
  const SheetHead(this.title, this.onDone, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
        child: Row(children: [
          const SizedBox(width: 92),
          Expanded(child: Text(title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
          SizedBox(
            width: 92,
            child: Material(
              color: C.accent,
              borderRadius: BorderRadius.circular(999),
              elevation: 3,
              shadowColor: const Color(0x596EA0FF),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: onDone,
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 9),
                  child: Text('✓ Gotovo', textAlign: TextAlign.center, style: TextStyle(color: C.onAccent, fontWeight: FontWeight.w800, fontSize: 15)),
                ),
              ),
            ),
          ),
        ]),
      );
}

class SheetHost extends StatefulWidget {
  final AppModel m;
  final SheetView initial;
  const SheetHost({super.key, required this.m, required this.initial});
  @override
  State<SheetHost> createState() => _SheetHostState();
}

class _SheetHostState extends State<SheetHost> {
  AppModel get m => widget.m;
  late SheetView view;
  final result = SheetResult();
  final qCtl = TextEditingController();
  final q2Ctl = TextEditingController();
  final gnameCtl = TextEditingController();
  final importCtl = TextEditingController();
  final scrollKeys = <int, GlobalKey>{};
  String tripTitle = '';
  WebViewController? web;

  @override
  void initState() {
    super.initState();
    view = widget.initial;
    _enter();
    m.addListener(_changed);
    m.loadBase().then((_) => m.getLines()).then((_) {
      if (mounted) setState(() {});
    }).catchError((_) {});
  }

  @override
  void dispose() {
    m.removeListener(_changed);
    qCtl.dispose();
    q2Ctl.dispose();
    gnameCtl.dispose();
    importCtl.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _enter() {
    qCtl.text = view.q;
    q2Ctl.text = view.q2;
    if (view.v == 'group') gnameCtl.text = m.S.group.name;
    if (view.v == 'map' && web == null) _makeWeb();
  }

  void go(SheetView v) {
    setState(() {
      view = v;
      _enter();
    });
  }

  void close() => Navigator.of(context).pop(result);

  void _makeWeb() {
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFE8E8E8))
      ..setNavigationDelegate(NavigationDelegate(onNavigationRequest: (r) {
        final u = Uri.tryParse(r.url);
        if (u != null && u.host.isNotEmpty && !u.host.endsWith('skoljka.org')) {
          openUrl(r.url);
          return NavigationDecision.prevent;
        }
        return NavigationDecision.navigate;
      }));
    final p = c.platform;
    if (p is AndroidWebViewController) {
      p.setGeolocationPermissionsPromptCallbacks(onShowPrompt: (GeolocationPermissionsRequestParams req) async {
        var perm = await Geolocator.checkPermission();
        if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
        final ok = perm == LocationPermission.always || perm == LocationPermission.whileInUse;
        return GeolocationPermissionsResponse(allow: ok, retain: ok);
      });
    }
    c.loadRequest(Uri.parse(kMapUrl));
    web = c;
  }

  String get title {
    switch (view.v) {
      case 'map':
        return 'Vozila uživo';
      case 'trip':
        return tripTitle;
      case 'stpick':
        return 'Odaberi stanicu';
      case 'news':
        return 'Obavijesti ZET-a';
      case 'group':
        return 'Uredi grupu';
      case 'lines':
        return view.pickTT ? 'Odaberi liniju' : 'Dodaj liniju';
      case 'dir':
        final L = m.line(view.line ?? '');
        return L == null ? '' : '${L.bus == 1 ? 'Autobus' : 'Tramvaj'} ${L.r}';
      case 'stops':
        final L = m.line(view.line ?? '');
        if (L == null) return '';
        return view.di < 0 ? '${L.bus == 1 ? 'Autobus' : 'Tramvaj'} ${L.r}' : '${L.r} → ${L.d[view.di].h}';
      case 'stopLines':
        return (m.stops != null && view.si < m.stops!.length) ? m.stops![view.si].n : '';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final isMap = view.v == 'map';
    final inset = MediaQuery.of(context).viewInsets.bottom;
    Widget body;
    if (isMap) {
      body = Column(children: [
        Expanded(child: web == null ? const SizedBox() : WebViewWidget(controller: web!)),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.line))),
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Text('Karta: zet.skoljka.org (neslužbena aplikacija) · ', style: TextStyle(fontSize: 12, color: C.muted)),
            GestureDetector(onTap: () => openUrl(kMapUrl), child: const Text('Otvori zasebno ↗', style: TextStyle(fontSize: 12, color: C.accent, fontWeight: FontWeight.w600))),
          ]),
        ),
      ]);
    } else {
      body = SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(14, 14, 14, 14 + inset),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _content()),
      );
    }
    return FractionallySizedBox(
      heightFactor: isMap ? 0.96 : 0.92,
      child: Container(
        decoration: const BoxDecoration(color: C.sheet, borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(children: [
            SheetHead(title, close),
            Expanded(child: body),
          ]),
        ),
      ),
    );
  }

  List<Widget> _content() {
    switch (view.v) {
      case 'trip':
        return [TripView(m, view, onTitle: (t) => WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && tripTitle != t) setState(() => tripTitle = t);
            }))];
      case 'stpick':
        return [
          _field(qCtl, 'Upiši naziv stanice', (v) => setState(() {
                view.q = v;
                view.near = null;
              }), autofocus: view.q.isEmpty && view.near == null),
          LinkBtn('📍 Najbliže stanice', _near),
          const SizedBox(height: 8),
          _stopResults((si) {
            m.chooseStop(m.stops![si].n);
            m.loadRt();
            close();
          }),
        ];
      case 'news':
        return _news();
      case 'group':
        return _group();
      case 'lines':
        return _lines();
      case 'dir':
        return _dir();
      case 'stops':
        return _stops();
      case 'stopLines':
        return [StopLinesView(m, view.si, onBack: () => go(SheetView('lines', tab: 'stop', q: view.q, near: view.near, pickTT: view.pickTT)), onAdd: _add)];
    }
    return [];
  }

  Widget _field(TextEditingController c, String hint, ValueChanged<String> onChanged, {bool autofocus = false, TextInputType? type}) => TextField(
        controller: c,
        autofocus: autofocus,
        keyboardType: type,
        onChanged: onChanged,
        style: const TextStyle(fontSize: 16, color: Colors.white),
        decoration: fieldDeco(hint),
      );

  Widget _back(String t, VoidCallback onTap) => Padding(padding: const EdgeInsets.only(bottom: 10), child: LinkBtn(t, onTap));

  // ---------- dodavanje ----------
  void _add(String route, int dir, String stop, String head, bool bus) {
    final it = Item(route: route, dir: dir, stop: stop, head: head, bus: bus ? 1 : 0);
    final msg = m.addItem(it, toFav: view.pickTT);
    toast(context, msg ?? '');
    if (view.pickTT) {
      result.favAdded = true;
      close();
      return;
    }
    go(SheetView('group'));
  }

  Future<void> _near() async {
    try {
      await m.loadBase();
      await m.getLines();
      if (!mounted) return;
      toast(context, 'Tražim lokaciju…');
      final c = await locate();
      final arr = <NearStop>[];
      for (var i = 0; i < m.stops!.length; i++) {
        final s = m.stops![i];
        arr.add(NearStop(i, (s.lat == null || s.lon == null) ? 1e9 : distM(c.$1, c.$2, s.lat!, s.lon!)));
      }
      arr.sort((a, b) => a.d!.compareTo(b.d!));
      if (!mounted) return;
      setState(() {
        view.near = arr.take(15).toList();
        view.q = '';
        qCtl.text = '';
      });
    } catch (e) {
      if (mounted) toast(context, errText(e));
    }
  }

  Widget _stopResults(ValueChanged<int> onPick) {
    final stops = m.stops;
    if (stops == null) return const Note('Učitavam…', pad: EdgeInsets.all(12));
    List<NearStop> arr;
    if (view.near != null) {
      arr = view.near!;
    } else {
      final v = norm(view.q);
      if (v.length < 2) return const Note('Upiši barem 2 slova ili dodirni „Najbliže stanice”.', pad: EdgeInsets.all(12));
      final hits = <int>[];
      for (var i = 0; i < stops.length; i++) {
        if (norm(stops[i].n).contains(v)) hits.add(i);
      }
      hits.sort((a, b) => (norm(stops[a].n).startsWith(v) ? 0 : 1) - (norm(stops[b].n).startsWith(v) ? 0 : 1));
      arr = hits.take(60).map((i) => NearStop(i, null)).toList();
    }
    if (arr.isEmpty) return const Note('Nema takve stanice.', pad: EdgeInsets.all(12));
    return ListBox([
      for (final x in arr)
        InkWell(
          onTap: () => onPick(x.i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(stops[x.i].n, style: const TextStyle(fontSize: 16)),
                  const SizedBox(height: 4),
                  Wrap(spacing: 4, runSpacing: 4, children: [
                    for (final r in stops[x.i].r.take(14)) Chip2(r, (m.line(r)?.bus ?? 0) == 1),
                  ]),
                ]),
              ),
              if (x.d != null) Padding(padding: const EdgeInsets.only(left: 8), child: Text(fmtDist(x.d!), style: const TextStyle(color: C.live, fontSize: 13))),
            ]),
          ),
        ),
    ]);
  }

  // ---------- uređivanje grupe ----------
  List<Widget> _group() {
    final S = m.S;
    final g = S.group;
    final meta = m.meta;
    String metaTxt = '';
    if (meta != null) {
      final b = DateTime.tryParse('${meta['built']}')?.toLocal();
      final bt = b == null ? '' : '${b.day}. ${b.month}. ${b.year}. ${b.hour}:${pad2(b.minute)}:${pad2(b.second)}';
      metaTxt = 'Verzija ${meta['version']}, pripremljeno $bt. ${meta['stops']} stanica, ${meta['lines']} linija.';
    }
    return [
      const Label('Naziv grupe'),
      TextField(
        controller: gnameCtl,
        maxLength: 30,
        style: const TextStyle(fontSize: 16, color: Colors.white),
        decoration: fieldDeco('').copyWith(counterText: ''),
        onChanged: (v) {
          g.name = v.trim().isEmpty ? 'Grupa' : v.trim();
          m.save();
        },
      ),
      const Label('Linije u grupi'),
      if (g.items.isEmpty)
        const Note('Još nema linija.')
      else
        ListBox([
          for (var i = 0; i < g.items.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                LineBadge.small(g.items[i].route, g.items[i].bus == 1),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text.rich(TextSpan(style: const TextStyle(fontSize: 16), children: [
                      TextSpan(text: '${g.items[i].stop} → '),
                      TextSpan(text: g.items[i].head, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ])),
                    Text(g.items[i].bus == 1 ? 'autobus' : 'tramvaj', style: const TextStyle(color: C.muted, fontSize: 14)),
                  ]),
                ),
                _ctl('▲', () {
                  if (i > 0) {
                    g.items.insert(i - 1, g.items.removeAt(i));
                    m.save();
                  }
                }),
                _ctl('▼', () {
                  if (i < g.items.length - 1) {
                    g.items.insert(i + 1, g.items.removeAt(i));
                    m.save();
                  }
                }),
                _ctl('✕', () {
                  g.items.removeAt(i);
                  m.save();
                }, danger: true),
              ]),
            ),
        ]),
      Btn('＋ Dodaj liniju', () => go(SheetView('lines', tab: 'tram'))),
      const Label('Grupe'),
      Btn('＋ Nova grupa', _newGroup, kind: 'ghost'),
      if (S.cur > 0)
        Btn('◀ Pomakni grupu ulijevo', () {
          S.groups.insert(S.cur - 1, S.groups.removeAt(S.cur));
          S.cur--;
          m.save();
        }, kind: 'ghost'),
      if (S.groups.length > 1) Btn('Obriši grupu „${g.name}”', _delGroup, kind: 'danger'),
      const Label('Prijenos na drugi mobitel'),
      const Note('Postavke su spremljene samo na ovom mobitelu. Da ih preneseš na drugi mobitel (svoj ili nečiji), pošalji kod – na drugom mobitelu zalijepi ga ispod i dalje se uređuje neovisno.'),
      Btn('Kopiraj / pošalji kod', _export, kind: 'ghost'),
      const SizedBox(height: 10),
      TextField(controller: importCtl, style: const TextStyle(fontSize: 16, color: Colors.white), decoration: fieldDeco('Zalijepi kod ovdje')),
      Btn('Uvezi grupe iz koda', () {
        try {
          final n = m.importCode(importCtl.text);
          importCtl.clear();
          toast(context, 'Uvezeno grupa: $n');
        } catch (e) {
          toast(context, errText(e));
        }
      }, kind: 'ghost'),
      const Label('Vozni red'),
      Note('$metaTxt Podaci: ZET (GTFS i GTFS-realtime).'),
    ];
  }

  Widget _ctl(String t, VoidCallback onTap, {bool danger = false}) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(width: 34, height: 34, child: Center(child: Text(t, style: TextStyle(fontSize: 16, color: danger ? C.danger : C.muted)))),
      );

  Future<void> _newGroup() async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.sheet,
        title: const Text('Nova grupa', style: TextStyle(fontSize: 18)),
        content: TextField(controller: c, autofocus: true, maxLength: 30, style: const TextStyle(color: Colors.white), decoration: fieldDeco('Naziv (npr. Posao, Škola)').copyWith(counterText: '')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Odustani')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Dodaj')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    m.S.groups.add(Group(name.length > 30 ? name.substring(0, 30) : name, []));
    m.S.cur = m.S.groups.length - 1;
    gnameCtl.text = m.S.group.name;
    m.save();
  }

  Future<void> _delGroup() async {
    final g = m.S.group;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.sheet,
        content: Text('Obrisati grupu „${g.name}”?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Odustani')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Obriši', style: TextStyle(color: C.danger))),
        ],
      ),
    );
    if (ok != true || m.S.groups.length < 2) return;
    m.S.groups.removeAt(m.S.cur);
    m.S.cur = 0;
    gnameCtl.text = m.S.group.name;
    m.save();
  }

  Future<void> _export() async {
    final code = m.exportCode();
    try {
      await Share.share(code, subject: 'ZG Tram/Bus – postavke');
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: code));
      if (mounted) toast(context, 'Kod je kopiran');
    }
  }

  // ---------- dodaj liniju ----------
  List<Widget> _lines() {
    final tab = view.tab;
    final seg = Seg(
      items: const [('tram', 'Tramvaji'), ('bus', 'Autobusi'), ('stop', 'Po stanici')],
      value: tab,
      onChanged: (t) => go(SheetView('lines', tab: t, pickTT: view.pickTT)),
    );
    if (tab == 'stop') {
      return [
        seg,
        _field(qCtl, 'Upiši naziv stanice', (v) => setState(() {
              view.q = v;
              view.near = null;
            }), autofocus: view.q.isEmpty && view.near == null),
        LinkBtn('📍 Najbliže stanice', _near),
        const SizedBox(height: 8),
        _stopResults((si) => go(SheetView('stopLines', si: si, tab: 'stop', q: view.q, near: view.near, pickTT: view.pickTT))),
      ];
    }
    final want = tab == 'bus' ? 1 : 0;
    final v = view.q.trim();
    Widget grid;
    if (m.lines == null) {
      grid = const Note('Učitavam…', pad: EdgeInsets.only(top: 12));
    } else {
      final ls = m.lines!.where((l) => l.bus == want && (v.isEmpty || l.r.startsWith(v))).toList();
      grid = ls.isEmpty
          ? const Note('Nema takve linije.', pad: EdgeInsets.only(top: 12))
          : Padding(
              padding: const EdgeInsets.only(top: 12),
              child: LayoutBuilder(builder: (ctx, bc) {
                final cols = ((bc.maxWidth + 8) / 70).floor().clamp(1, 20);
                final w = (bc.maxWidth - (cols - 1) * 8) / cols;
                return Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final l in ls)
                    GestureDetector(
                      onTap: () => go(view.pickTT ? SheetView('stops', line: l.r, di: -1, tab: tab, pickTT: true) : SheetView('dir', line: l.r, tab: tab)),
                      child: SizedBox(width: w, child: LineBadge(l.r, l.bus == 1, minW: w, h: 48, font: 20)),
                    ),
                ]);
              }),
            );
    }
    return [
      seg,
      _field(qCtl, 'Broj linije', (val) => setState(() => view.q = val), type: TextInputType.number),
      grid,
    ];
  }

  List<Widget> _dir() {
    final L = m.line(view.line ?? '');
    final stops = m.stops;
    if (L == null || stops == null) return [const Note('Učitavam…')];
    String sn(int i) => i >= 0 && i < stops.length ? stops[i].n : '';
    return [
      _back('‹ Linije', () => go(SheetView('lines', tab: view.tab, pickTT: view.pickTT))),
      const Note('Odaberi smjer vožnje:'),
      const SizedBox(height: 12),
      for (var i = 0; i < L.d.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: C.card,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => go(SheetView('stops', line: L.r, di: i, tab: view.tab, pickTT: view.pickTT)),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('→ ${L.d[i].h}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('${L.d[i].s.isEmpty ? '' : sn(L.d[i].s.first)} – ${L.d[i].s.isEmpty ? '' : sn(L.d[i].s.last)} · ${L.d[i].s.length} stanica', style: const TextStyle(color: C.muted, fontSize: 13)),
                ]),
              ),
            ),
          ),
        ),
    ];
  }

  // za Red vožnje: stanice obaju smjerova u jednom popisu
  LineDir _lineDir(Line L, int di) {
    if (di >= 0) return L.d[di];
    final s = L.d.isNotEmpty ? List<int>.from(L.d.first.s) : <int>[];
    for (final d in L.d.skip(1)) {
      for (final x in d.s) {
        if (!s.contains(x)) s.add(x);
      }
    }
    return LineDir(-1, '', s);
  }

  List<Widget> _stops() {
    final L = m.line(view.line ?? '');
    final stops = m.stops;
    if (L == null || stops == null) return [const Note('Učitavam…')];
    final D = _lineDir(L, view.di);
    final v = norm(view.q2);
    final idx = <int>[];
    for (var k = 0; k < D.s.length; k++) {
      if (v.isEmpty || norm(stops[D.s[k]].n).contains(v)) idx.add(k);
    }
    if (view.scrollTo != null) {
      final target = view.scrollTo!;
      view.scrollTo = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = scrollKeys[target]?.currentContext;
        if (c != null) Scrollable.ensureVisible(c, alignment: 0.5, duration: const Duration(milliseconds: 250));
      });
    }
    return [
      view.di < 0
          ? _back('‹ Linije', () => go(SheetView('lines', tab: view.tab, pickTT: view.pickTT)))
          : _back('‹ Smjer', () => go(SheetView('dir', line: view.line, tab: view.tab, pickTT: view.pickTT))),
      _field(q2Ctl, 'Traži stanicu', (val) => setState(() => view.q2 = val)),
      LinkBtn('📍 Označi najbližu', () => _nearLine(D)),
      Note(view.di < 0 ? 'Odaberi stanicu (smjer biraš u redu vožnje):' : 'Odaberi stanicu na kojoj ulaziš:', pad: const EdgeInsets.symmetric(vertical: 8)),
      if (idx.isEmpty)
        const Note('Nema takve stanice.', pad: EdgeInsets.all(12))
      else
        ListBox([
          for (final k in idx)
            InkWell(
              key: scrollKeys.putIfAbsent(D.s[k], () => GlobalKey()),
              onTap: () => _pickStop(L, D.s[k]),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                child: Row(children: [
                  Expanded(child: Text('${k + 1}. ${stops[D.s[k]].n}', style: const TextStyle(fontSize: 16))),
                  if (view.dist != null && view.dist![D.s[k]] != null) Text(fmtDist(view.dist![D.s[k]]!), style: const TextStyle(color: C.live, fontSize: 13)),
                ]),
              ),
            ),
        ]),
    ];
  }

  void _pickStop(Line L, int si) {
    LineDir D;
    if (view.di >= 0) {
      D = L.d[view.di];
    } else {
      D = L.d.firstWhere((d) => d.s.contains(si) && d.s.indexOf(si) < d.s.length - 1, orElse: () => L.d.firstWhere((d) => d.s.contains(si), orElse: () => L.d.first));
    }
    _add(L.r, D.d, m.stops![si].n, D.h, L.bus == 1);
  }

  Future<void> _nearLine(LineDir D) async {
    try {
      toast(context, 'Tražim lokaciju…');
      final c = await locate();
      final dist = <int, double>{};
      int? best;
      double bd = 1e18;
      for (final si in D.s) {
        final s = m.stops![si];
        if (s.lat == null || s.lon == null) continue;
        final d = distM(c.$1, c.$2, s.lat!, s.lon!);
        dist[si] = d;
        if (d < bd) {
          bd = d;
          best = si;
        }
      }
      if (!mounted) return;
      setState(() {
        view.dist = dist;
        view.q2 = '';
        q2Ctl.text = '';
        view.scrollTo = best;
      });
    } catch (e) {
      if (mounted) toast(context, errText(e));
    }
  }

  // ---------- obavijesti ----------
  List<Widget> _news() {
    m.classify();
    final rel = m.news.where((n) => n.relevant).toList();
    final other = m.news.where((n) => !n.relevant).toList();
    final unreadAll = m.news.where((n) => !m.seen.contains(n.id)).length;
    return [
      if (unreadAll > 0)
        Padding(padding: const EdgeInsets.only(bottom: 12), child: Btn('✓ Označi sve kao pročitano', () => m.markRead(m.news), wide: false))
      else
        const Note('✓ Sve obavijesti su pročitane.', pad: EdgeInsets.only(bottom: 12), color: C.live),
      if (rel.isNotEmpty) ...rel.map((n) => NewsCard(m, n, open: true)) else const Note('Trenutno nema izvanrednih obavijesti ni izmjena na tvojim linijama.'),
      if (other.isNotEmpty) const Label('Ostale izmjene u prometu'),
      ...other.map((n) => NewsCard(m, n, open: false)),
      const Note('Izvor: zet.hr (izvanredna obavijest s naslovnice i „Izmjene u prometu”). Osvježava se svakih 5 minuta.', pad: EdgeInsets.only(top: 8)),
    ];
  }
}

String fmtDate(int at) {
  if (at <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(at);
  return '${d.day}. ${d.month}. ${d.year}.';
}

class NewsCard extends StatefulWidget {
  final AppModel m;
  final News n;
  final bool open;
  const NewsCard(this.m, this.n, {super.key, required this.open});
  @override
  State<NewsCard> createState() => _NewsCardState();
}

class _NewsCardState extends State<NewsCard> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final n = widget.n;
    final bodyTxt = n.urgent && n.text.startsWith(n.title) ? n.text.substring(n.title.length).trim() : n.text;
    final inner = <Widget>[
      if (bodyTxt.isNotEmpty) Text(bodyTxt, style: const TextStyle(fontSize: 15, height: 1.5, color: Color(0xFFDFE6F5))),
      const SizedBox(height: 10),
      GestureDetector(onTap: () => openUrl(n.link), child: const Text('Otvori na zet.hr ›', style: TextStyle(color: C.accent, fontWeight: FontWeight.w600))),
    ];
    final border = n.urgent ? C.danger : (n.mineLines.isNotEmpty ? C.orange : null);
    Widget content;
    if (widget.open) {
      content = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(n.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.3)),
        const SizedBox(height: 4),
        Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          n.urgent ? const Text('Izvanredno', style: TextStyle(color: C.danger, fontWeight: FontWeight.w700, fontSize: 12)) : Text(fmtDate(n.at), style: const TextStyle(color: C.muted, fontSize: 12)),
          for (final l in n.lines) Chip2(l, (widget.m.line(l)?.bus ?? 0) == 1 || (int.tryParse(l) ?? 0) >= 100),
        ]),
        const SizedBox(height: 8),
        ...inner,
      ]);
    } else {
      content = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => expanded = !expanded),
          child: SizedBox(
            width: double.infinity,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n.title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
              const SizedBox(height: 2),
              Text('${fmtDate(n.at)}${n.lines.isNotEmpty ? ' · linije ${n.lines.join(', ')}' : ''}', style: const TextStyle(color: C.muted, fontSize: 14)),
            ]),
          ),
        ),
        if (expanded) ...[const SizedBox(height: 8), ...inner],
      ]);
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(border: border == null ? null : Border(left: BorderSide(color: border, width: 4))),
        padding: const EdgeInsets.all(14),
        child: content,
      ),
    );
  }
}

// ---------- linije sa stanice (dodavanje „Po stanici”) ----------
class StopLinesView extends StatefulWidget {
  final AppModel m;
  final int si;
  final VoidCallback onBack;
  final void Function(String route, int dir, String stop, String head, bool bus) onAdd;
  const StopLinesView(this.m, this.si, {super.key, required this.onBack, required this.onAdd});
  @override
  State<StopLinesView> createState() => _StopLinesViewState();
}

class _StopLinesViewState extends State<StopLinesView> {
  List<(String, int, String, bool)>? rows; // route, dir, head, bus
  String? err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final m = widget.m;
    try {
      await m.loadBase();
      await m.getLines();
      final f = await m.stopFile(m.stops![widget.si].n);
      if (f == null) throw const FormatException('Stanica nije u voznom redu');
      final g = <String, (String, int, Map<String, int>)>{};
      for (final t in f.t) {
        final k = '${t.route}|${t.dir}';
        final x = g.putIfAbsent(k, () => (t.route, t.dir, <String, int>{}));
        final h = f.h[t.head];
        x.$3[h] = (x.$3[h] ?? 0) + 1;
      }
      final arr = g.values.toList()
        ..sort((a, b) {
          final c = numSort(a.$1, b.$1);
          return c != 0 ? c : a.$2 - b.$2;
        });
      final out = arr.map((x) {
        final heads = x.$3.keys.toList()..sort((a, b) => x.$3[b]! - x.$3[a]!);
        return (x.$1, x.$2, heads.first, (m.line(x.$1)?.bus ?? 0) == 1);
      }).toList();
      if (mounted) setState(() => rows = out);
    } catch (e) {
      if (mounted) setState(() => err = errText(e) == 'lokacija nije dostupna' ? 'Podaci nisu dostupni' : errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final name = m.stops![widget.si].n;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(bottom: 10), child: LinkBtn('‹ Stanice', widget.onBack)),
      const Note('Linije koje polaze s ove stanice (dodirni za dodavanje):', pad: EdgeInsets.only(bottom: 8)),
      if (err != null)
        Note(err!, pad: const EdgeInsets.all(12))
      else if (rows == null)
        const Note('Učitavam…', pad: EdgeInsets.all(12))
      else
        ListBox([
          for (final r in rows!)
            InkWell(
              onTap: () => widget.onAdd(r.$1, r.$2, name, r.$3, r.$4),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(children: [
                  LineBadge.small(r.$1, r.$4),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text.rich(TextSpan(style: const TextStyle(fontSize: 16), children: [const TextSpan(text: '→ '), TextSpan(text: r.$3, style: const TextStyle(fontWeight: FontWeight.w700))])),
                      Text(r.$4 ? 'autobus' : 'tramvaj', style: const TextStyle(color: C.muted, fontSize: 14)),
                    ]),
                  ),
                ]),
              ),
            ),
        ]),
    ]);
  }
}

// ---------- cijela vožnja ----------
class TripView extends StatefulWidget {
  final AppModel m;
  final SheetView v;
  final ValueChanged<String> onTitle;
  const TripView(this.m, this.v, {super.key, required this.onTitle});
  @override
  State<TripView> createState() => _TripViewState();
}

class _TripViewState extends State<TripView> {
  RouteFile? R;
  String? err;
  final selKey = GlobalKey();
  bool scrolled = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final m = widget.m, v = widget.v;
    final L = m.line(v.route!);
    widget.onTitle('${(L?.bus ?? 0) == 1 ? 'Autobus' : 'Tramvaj'} ${v.route}');
    try {
      await m.getLines().catchError((_) => <Line>[]);
      final r = await m.getRoute(v.route!);
      final today = dayStart(DateTime.now());
      if (v.day == today && DateTime.now().millisecondsSinceEpoch - m.rtAt > 60000) await m.loadRt();
      if (mounted) setState(() => R = r);
    } catch (e) {
      if (mounted) setState(() => err = 'Podaci o vožnji nisu dostupni.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m, v = widget.v;
    if (err != null) return Note(err!);
    if (R == null) return const Note('Učitavam vožnju…');
    final T = R!.t[v.trip];
    if (T == null) return const Note('Ova vožnja nije u voznom redu.');
    final pat = R!.p[T[0]], prof = R!.f[T[1]], t0 = T[2], head = R!.h[T[4]];
    widget.onTitle('${v.route} → $head');
    final L = m.line(v.route!);
    final bus = (L?.bus ?? 0) == 1;
    final lineColor = bus ? C.bus : C.tram;
    final day = v.day!;
    final today = dayStart(DateTime.now());
    final isToday = day == today;
    final r = isToday && m.rtFresh ? m.rtTrips[v.trip] : null;
    final rows = <(String, int, int?)>[];
    for (var k = 0; k < pat[0].length; k++) {
      final sched = atSec(day, t0 + prof[k]).millisecondsSinceEpoch;
      final seq = pat[1][k];
      int? est;
      if (r != null && !r.canceled) {
        RtUpd? exact, best;
        for (final u in r.upd) {
          if (u.seq == seq) exact = u;
          if (u.seq != null && u.seq! <= seq && u.delay != null) best = u;
        }
        if (exact != null && exact.time != null && exact.time != 0) {
          est = exact.time! * 1000;
        } else if (best != null) {
          est = sched + best.delay! * 1000;
        } else if (r.upd.isNotEmpty && r.upd[0].seq == null && (r.upd[0].delay ?? 0) > 0) {
          est = sched + r.upd[0].delay! * 1000;
        }
      }
      rows.add((R!.n[pat[0][k]], sched, est));
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final mins = ((rows.last.$2 - rows.first.$2) / 60000).round();
    final dayTxt = isToday ? 'danas' : '${dani[jsDow(day)]}, ${day.day}. ${mjeseci[day.month - 1]}';
    var passed = -1;
    for (var k = 0; k < rows.length; k++) {
      if (isToday && (rows[k].$3 ?? rows[k].$2) < now - 20000) passed = k;
    }
    var selDone = false;
    final list = <Widget>[];
    for (var k = 0; k < rows.length; k++) {
      final x = rows[k];
      final sel = x.$1 == v.stop && !selDone;
      if (sel) selDone = true;
      final past = k <= passed, cur = k == passed && k < rows.length - 1;
      final d = x.$3 != null ? ((x.$3! - x.$2) / 60000).round() : 0;
      final first = k == 0, last = k == rows.length - 1;
      final dotSize = (first || last) ? 15.0 : 11.0;
      Color fill = (first || last) ? lineColor : C.sheet;
      Color ring = lineColor;
      if (cur) {
        fill = C.live;
        ring = C.live;
      }
      if (sel) {
        fill = C.accent;
        ring = Colors.white;
      }
      list.add(Opacity(
        opacity: past ? 0.45 : 1,
        child: Container(
          key: sel ? selKey : null,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: sel ? BoxDecoration(color: const Color(0x296EA0FF), borderRadius: BorderRadius.circular(10)) : null,
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                width: 62,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (x.$3 != null && d != 0) Text(hmMs(x.$2), style: const TextStyle(fontSize: 12, color: C.sched, decoration: TextDecoration.lineThrough)),
                  Text(hmMs(x.$3 != null && d != 0 ? x.$3! : x.$2), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ]),
              ),
              SizedBox(
                width: 22,
                child: Stack(alignment: Alignment.center, children: [
                  Column(children: [
                    Expanded(child: Container(width: 3, color: first ? Colors.transparent : lineColor)),
                    Expanded(child: Container(width: 3, color: last ? Colors.transparent : lineColor)),
                  ]),
                  Container(width: dotSize, height: dotSize, decoration: BoxDecoration(color: fill, shape: BoxShape.circle, border: Border.all(color: ring, width: 3))),
                ]),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(children: [
                    Flexible(child: Text(x.$1, style: TextStyle(fontSize: 15, fontWeight: sel ? FontWeight.w800 : FontWeight.w400))),
                    if (d != 0) Padding(padding: const EdgeInsets.only(left: 8), child: DelayTag(d, min: true)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ));
    }
    if (!scrolled) {
      scrolled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = selKey.currentContext;
        if (c != null) Scrollable.ensureVisible(c, alignment: 0.5);
      });
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          LineBadge(v.route!, bus),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${rows.first.$1} → $head', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              Text.rich(TextSpan(style: const TextStyle(color: C.muted, fontSize: 13), children: [
                TextSpan(text: '$dayTxt · ${rows.length} stanica · $mins min vožnje'),
                if (r != null) const TextSpan(text: ' · ● uživo', style: TextStyle(color: C.live, fontWeight: FontWeight.w700)),
              ])),
            ]),
          ),
        ]),
      ),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14)),
        child: Column(children: list),
      ),
      Note('${r != null ? 'Precrtano je vrijeme po voznom redu, podebljano procjena uživo.' : 'Vremena su planirana po voznom redu.'} Istaknuta je tvoja stanica.', pad: const EdgeInsets.only(top: 12)),
    ]);
  }
}

// ---------- kalendar ----------
Future<DateTime?> pickDate(BuildContext context, AppModel m, DateTime sel) {
  return showDialog<DateTime>(
    context: context,
    barrierColor: const Color(0x99050916),
    builder: (ctx) => Dialog(
      backgroundColor: C.sheet,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: CalendarView(m, sel)),
    ),
  );
}

class CalendarView extends StatefulWidget {
  final AppModel m;
  final DateTime sel;
  const CalendarView(this.m, this.sel, {super.key});
  @override
  State<CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends State<CalendarView> {
  late int y, mo;
  static const mjn = ['Siječanj', 'Veljača', 'Ožujak', 'Travanj', 'Svibanj', 'Lipanj', 'Srpanj', 'Kolovoz', 'Rujan', 'Listopad', 'Studeni', 'Prosinac'];

  @override
  void initState() {
    super.initState();
    y = widget.sel.year;
    mo = widget.sel.month;
  }

  void _shift(int k) {
    final d = DateTime(y, mo + k, 1);
    setState(() {
      y = d.year;
      mo = d.month;
    });
  }

  @override
  Widget build(BuildContext context) {
    final first = DateTime(y, mo, 1);
    final days = DateTime(y, mo + 1, 0).day;
    final off = first.weekday - 1; // ponedjeljak = 0
    final today = dayStart(DateTime.now());
    final from = '${widget.m.meta?['from'] ?? ''}', to = '${widget.m.meta?['to'] ?? ''}';
    final cells = <Widget>[for (var k = 0; k < off; k++) const SizedBox()];
    for (var dd = 1; dd <= days; dd++) {
      final dt = DateTime(y, mo, dd), d8 = ymd(dt), wd = dt.weekday - 1;
      final out = (from.length == 8 && d8.compareTo(from) < 0) || (to.length == 8 && d8.compareTo(to) > 0);
      final isSel = dt == widget.sel, isToday = dt == today, we = wd >= 5;
      cells.add(Opacity(
        opacity: out ? 0.25 : 1,
        child: GestureDetector(
          onTap: out ? null : () => Navigator.pop(context, dt),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isSel ? C.accent : C.field,
              borderRadius: BorderRadius.circular(10),
              border: isToday && !isSel ? Border.all(color: C.accent, width: 2) : null,
            ),
            child: Text('$dd', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: isSel ? C.onAccent : (we ? C.orange : Colors.white))),
          ),
        ),
      ));
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SheetHead('Odaberi datum', () => Navigator.pop(context)),
      Padding(
        padding: const EdgeInsets.all(14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _nav('◀', () => _shift(-1)),
            Text('${mjn[mo - 1]} $y.', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            _nav('▶', () => _shift(1)),
          ]),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: 1.6,
            children: [
              for (var k = 0; k < 7; k++)
                Center(child: Text(['Pon', 'Uto', 'Sri', 'Čet', 'Pet', 'Sub', 'Ned'][k], style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: k >= 5 ? C.orange : C.muted))),
            ],
          ),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            children: cells,
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: Btn('Danas', () => Navigator.pop(context, today), kind: 'ghost', wide: false)),
            const SizedBox(width: 8),
            Expanded(child: Btn('Sutra', () => Navigator.pop(context, DateTime(today.year, today.month, today.day + 1)), kind: 'ghost', wide: false)),
          ]),
        ]),
      ),
    ]);
  }

  Widget _nav(String t, VoidCallback onTap) => Material(
        color: C.card,
        shape: const CircleBorder(),
        child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 38, height: 38, child: Center(child: Text(t, style: const TextStyle(fontSize: 16))))),
      );
}
