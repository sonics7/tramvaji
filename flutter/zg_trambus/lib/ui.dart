// Boje i osnovni elementi – isti kao u web verziji (style.css)
import 'package:flutter/material.dart';

class C {
  static const bg = Color(0xFF141B31);
  static const card = Color(0xFF233050);
  static const cardBorder = Color(0xFF2C3A5E);
  static const line = Color(0xFF34446B);
  static const text = Colors.white;
  static const muted = Color(0xFF9FB0D4);
  static const tram = Color(0xFF2F5FB0);
  static const bus = Color(0xFF2F7A68);
  static const live = Color(0xFF5CC46A);
  static const sched = Color(0xFF6F7D9C);
  static const accent = Color(0xFF6EA0FF);
  static const danger = Color(0xFFE4646A);
  static const sheet = Color(0xFF1A2340);
  static const field = Color(0xFF10172C);
  static const ghost = Color(0xFF2B3A60);
  static const orange = Color(0xFFE8A33A);
  static const onAccent = Color(0xFF0D1430);
  static const tabbar = Color(0xF510172C);
  static const tabIdle = Color(0xFF8B97B8);
}

class LineBadge extends StatelessWidget {
  final String route;
  final bool bus;
  final double minW, h, font;
  const LineBadge(this.route, this.bus, {super.key, this.minW = 48, this.h = 42, this.font = 19});
  const LineBadge.small(this.route, this.bus, {super.key})
      : minW = 44,
        h = 36,
        font = 17;
  const LineBadge.tiny(this.route, this.bus, {super.key})
      : minW = 30,
        h = 26,
        font = 13;
  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(minWidth: minW),
      height: h,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bus ? C.bus : C.tram, borderRadius: BorderRadius.circular(bus ? h / 2 : (h < 30 ? 6 : 9))),
      child: Text(route, style: TextStyle(fontWeight: FontWeight.w700, fontSize: font, color: Colors.white)),
    );
  }
}

class Chip2 extends StatelessWidget {
  final String t;
  final bool bus;
  const Chip2(this.t, this.bus, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: bus ? C.bus : C.tram, borderRadius: BorderRadius.circular(6)),
        child: Text(t, style: const TextStyle(fontSize: 12, color: Colors.white)),
      );
}

class Dot extends StatelessWidget {
  final bool live;
  const Dot(this.live, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: 10,
        height: 10,
        margin: const EdgeInsets.only(left: 4),
        decoration: BoxDecoration(color: live ? C.live : C.sched, shape: BoxShape.circle),
      );
}

class Board extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const Board({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 4)});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.cardBorder)),
        child: child,
      );
}

/// Gumb kao .btn / .btn.ghost / .btn.danger
class Btn extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final String kind; // accent | ghost | danger
  final bool wide;
  final EdgeInsets pad;
  final double font;
  const Btn(this.label, this.onTap, {super.key, this.kind = 'accent', this.wide = true, this.pad = const EdgeInsets.symmetric(horizontal: 16, vertical: 12), this.font = 16});
  @override
  Widget build(BuildContext context) {
    final bg = kind == 'accent' ? C.accent : (kind == 'ghost' ? C.ghost : Colors.transparent);
    final fg = kind == 'accent' ? C.onAccent : (kind == 'danger' ? C.danger : Colors.white);
    final b = Material(
      color: bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: kind == 'danger' ? const BorderSide(color: Color(0xFF5A3040)) : BorderSide.none),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: pad,
          child: Text(label, textAlign: TextAlign.center, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: font)),
        ),
      ),
    );
    return wide ? Padding(padding: const EdgeInsets.only(top: 10), child: SizedBox(width: double.infinity, child: b)) : b;
  }
}

class LinkBtn extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const LinkBtn(this.label, this.onTap, {super.key});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Text(label, style: const TextStyle(color: C.accent, fontWeight: FontWeight.w600, fontSize: 15)),
        ),
      );
}

/// Segmentirani izbornik (.seg)
class Seg extends StatelessWidget {
  final List<(String, String)> items;
  final String value;
  final ValueChanged<String> onChanged;
  final EdgeInsets margin;
  const Seg({super.key, required this.items, required this.value, required this.onChanged, this.margin = const EdgeInsets.only(bottom: 12)});
  @override
  Widget build(BuildContext context) => Container(
        margin: margin,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            for (final it in items)
              Expanded(
                child: GestureDetector(
                  onTap: () => onChanged(it.$1),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: it.$1 == value ? C.card : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                    child: Text(it.$2, style: TextStyle(color: it.$1 == value ? Colors.white : C.muted, fontWeight: FontWeight.w600, fontSize: 15)),
                  ),
                ),
              ),
          ],
        ),
      );
}

class Note extends StatelessWidget {
  final String t;
  final EdgeInsets pad;
  final Color color;
  const Note(this.t, {super.key, this.pad = EdgeInsets.zero, this.color = C.muted});
  @override
  Widget build(BuildContext context) => Padding(padding: pad, child: Text(t, style: TextStyle(color: color, fontSize: 13, height: 1.45)));
}

class Label extends StatelessWidget {
  final String t;
  const Label(this.t, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(0, 18, 0, 6),
        child: Text(t.toUpperCase(), style: const TextStyle(color: C.muted, fontSize: 13, letterSpacing: 1)),
      );
}

InputDecoration fieldDeco(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: C.sched),
      filled: true,
      fillColor: C.field,
      isDense: true,
      contentPadding: const EdgeInsets.all(12),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.accent)),
    );

/// Kartica s popisom (.list) – redovi odvojeni crtom
class ListBox extends StatelessWidget {
  final List<Widget> children;
  const ListBox(this.children, {super.key});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          color: C.card,
          child: Column(children: [
            for (var i = 0; i < children.length; i++) Container(decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: C.line))), child: children[i]),
          ]),
        ),
      );
}

class DelayTag extends StatelessWidget {
  final int d;
  final bool min;
  const DelayTag(this.d, {super.key, this.min = false});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: d > 0 ? const Color(0xFF5A3040) : const Color(0xFF23452F), borderRadius: BorderRadius.circular(6)),
        child: Text('${d > 0 ? '+' : '−'}${d.abs()}${min ? ' min' : ''}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: d > 0 ? const Color(0xFFFFB3B6) : const Color(0xFF9BE3A8))),
      );
}

OverlayEntry? _toastEntry;
void toast(BuildContext context, String t) {
  final ov = Overlay.maybeOf(context, rootOverlay: true);
  if (ov == null) return;
  if (_toastEntry != null && _toastEntry!.mounted) _toastEntry!.remove();
  final top = MediaQuery.of(context).padding.top + 64;
  late OverlayEntry e;
  e = OverlayEntry(
    builder: (_) => Positioned(
      top: top,
      left: 24,
      right: 24,
      child: IgnorePointer(
        child: Center(
          child: Material(
            color: C.ghost,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Text(t, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14)),
            ),
          ),
        ),
      ),
    ),
  );
  _toastEntry = e;
  ov.insert(e);
  Future.delayed(const Duration(milliseconds: 2200), () {
    if (_toastEntry == e) _toastEntry = null;
    if (e.mounted) e.remove();
  });
}
