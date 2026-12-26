import 'package:flutter/material.dart';

import 'core.dart';

const statusColor = <String, (Color, Color)>{
  'new': (Color(0xFFFFE39A), Color(0xFF4A3200)),
  'printing': (Color(0xFFCFE0FF), Color(0xFF1B357A)),
  'ready': (Color(0xFFE6D8FA), Color(0xFF46237A)),
  'shipped': (Color(0xFFFFD6C2), Color(0xFF7A2A0C)),
  'delivered': (Color(0xFFD3EFE0), Color(0xFF11492F)),
  'cancelled': (Color(0xFFE3E6EC), Color(0xFF4A5163)),
};

/// Të gjitha porositë, me statusin që ndërrohet direkt në rresht.
class OrdersTable extends StatefulWidget {
  const OrdersTable({
    super.key,
    required this.orders,
    required this.onStatus,
    required this.onDownload,
    required this.onOpen,
    this.downloading = const {},
    this.loading = false,
    this.error,
  });
  final List<Order> orders;
  final Map<int, String> downloading;
  final bool loading;
  final String? error;
  final void Function(Order, String) onStatus;
  final ValueChanged<Order> onDownload, onOpen;

  @override
  State<OrdersTable> createState() => _OrdersTableState();
}

class _OrdersTableState extends State<OrdersTable> {
  String filter = 'active', search = '';

  static bool closed(Order o) => o.status == 'delivered' || o.status == 'cancelled';

  bool _shown(Order o) {
    final t = search.trim().toLowerCase();
    if (t.isNotEmpty) return '${o.nr} ${o.name} ${o.phone} ${o.city}'.toLowerCase().contains(t);
    return filter == 'active' ? !closed(o) : o.status == filter;
  }

  int _count(String f) => widget.orders.where((o) => f == 'active' ? !closed(o) : o.status == f).length;

  Widget _filter(String key, String label) {
    final on = key == filter && search.trim().isEmpty;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        selected: on,
        child: TextButton(
          onPressed: () => setState(() => filter = key),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            backgroundColor: on ? navy : Colors.white,
            foregroundColor: on ? Colors.white : navy,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: Text('$label ${_count(key)}', style: const TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w600)),
        ),
      ),
    );
  }

  static const _flex = [3, 6, 7, 5, 4, 6, 7];

  Widget _cells(List<Widget> c) => Row(children: [
        for (final (i, w) in c.indexed)
          Expanded(flex: _flex[i], child: Padding(padding: const EdgeInsets.only(right: 16), child: Align(alignment: Alignment.centerLeft, child: w))),
      ]);

  String _two(int n) => '$n'.padLeft(2, '0');

  Widget _status(Order o) {
    Widget chip(String s) {
      final (bg, fg) = statusColor[s] ?? (soft, navy);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        child: Text(statusText[s] ?? s, style: TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w600, color: fg)),
      );
    }

    if (o.purged) return chip(o.status);
    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: o.status,
        itemHeight: 52,
        borderRadius: BorderRadius.circular(16),
        dropdownColor: Colors.white,
        items: [for (final s in statusText.keys) DropdownMenuItem(value: s, child: chip(s))],
        onChanged: (s) => s == null ? null : widget.onStatus(o, s),
      ),
    );
  }

  Widget _row(Order o) {
    const strong = TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: navy);
    const small = TextStyle(fontSize: 14, color: muted, height: 1.35);
    final d = o.created, work = widget.downloading[o.nr];
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 4, 10),
      decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: line))),
      child: _cells([
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${o.nr}', style: strong),
          Text('${_two(d.day)}.${_two(d.month)} ${_two(d.hour)}:${_two(d.minute)}', style: small),
        ]),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(o.name, style: strong, overflow: TextOverflow.ellipsis),
          SelectableText(o.phone, style: small),
        ]),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SelectableText(o.address, style: small), Text(o.city, style: small)]),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(fotoCount(o.count), style: strong),
          Text([for (final s in sizes) if (o.sizes[s] != null) '${o.sizes[s]}\u00A0×\u00A0$s'].join(', '), style: small),
        ]),
        Text(o.total == null ? 'Pa çmim' : money(o.total), style: strong.copyWith(fontWeight: FontWeight.w500)),
        _status(o),
        o.purged
            ? const Text('Fotot u fshinë', style: small)
            : Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: SoftButton(work ?? 'Shkarko fotot', height: 44, onTap: work == null ? () => widget.onDownload(o) : null)),
                IconButton(
                    tooltip: 'Hap në laborator', onPressed: () => widget.onOpen(o), icon: const Icon(Icons.tune, color: navy)),
              ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.orders.where(_shown).toList();
    const head = TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: muted);
    return ColoredBox(
      color: mist,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Text('Porositë', style: h1),
            const SizedBox(width: 28),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  _filter('active', 'Aktive'),
                  _filter('new', 'Të reja'),
                  _filter('printing', 'Në printim'),
                  _filter('ready', 'Gati'),
                  _filter('shipped', 'Të dërguara'),
                  _filter('delivered', 'Të pranuara'),
                  _filter('cancelled', 'Të anuluara'),
                ]),
              ),
            ),
            const SizedBox(width: 16),
            SizedBox(
              width: 250,
              child: TextField(
                onChanged: (v) => setState(() => search = v),
                decoration: const InputDecoration(
                    hintText: 'Kërko porosi', prefixIcon: Icon(Icons.search), isDense: true, contentPadding: EdgeInsets.symmetric(vertical: 12)),
              ),
            ),
          ]),
          const SizedBox(height: 18),
          if (widget.error != null)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(widget.error!, style: const TextStyle(color: accent, fontWeight: FontWeight.w600))),
          Expanded(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
              child: Column(children: [
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(20, 14, 4, 14),
                  child: _cells(const [
                    Text('Nr.', style: head),
                    Text('Klienti', style: head),
                    Text('Adresa', style: head),
                    Text('Fotot', style: head),
                    Text('Shuma', style: head),
                    Text('Statusi', style: head),
                    Text('Veprimet', style: head),
                  ]),
                ),
                Expanded(
                  child: widget.loading
                      ? const Center(child: CircularProgressIndicator())
                      : rows.isEmpty
                          ? Center(
                              child: Text(search.trim().isEmpty ? 'Nuk ka porosi këtu.' : 'Asnjë porosi nuk u gjet.',
                                  style: const TextStyle(fontSize: 17, color: muted)))
                          : ListView.builder(
                              padding: const EdgeInsets.only(bottom: 24), itemCount: rows.length, itemBuilder: (_, i) => _row(rows[i])),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
