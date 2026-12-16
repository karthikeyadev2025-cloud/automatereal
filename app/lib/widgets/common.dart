import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../theme.dart';

/// Brand header used at the top of every main tab.
class BrandBar extends StatelessWidget {
  const BrandBar({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Row(
        children: [
          Image.asset('assets/images/logo.png', height: 46),
          const Spacer(),
          const Text('Smart homes.\nSmarter people.',
              textAlign: TextAlign.right,
              style: TextStyle(color: RA.teal, fontWeight: FontWeight.w600, fontSize: 12.5, height: 1.35)),
        ],
      ),
    );
  }
}

class PageTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback? onRefresh;
  const PageTitle(this.title, {super.key, this.subtitle, this.onRefresh});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(title, style: heading.copyWith(fontSize: 28))),
            if (onRefresh != null)
              IconButton(onPressed: onRefresh, icon: const Icon(Icons.refresh_rounded, color: RA.teal, size: 28), tooltip: 'Refresh'),
          ]),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(subtitle!, style: const TextStyle(color: RA.muted, fontSize: 15)),
          ],
        ],
      ),
    );
  }
}

class SectionCard extends StatelessWidget {
  final Widget child;
  final Color? color;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  const SectionCard({super.key, required this.child, this.color, this.padding = const EdgeInsets.all(18), this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      child: Material(
        color: color ?? RA.card,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: color == null ? RA.line : Colors.transparent),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class CardHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? iconBg;
  final Widget? trailing;
  const CardHeader({super.key, required this.icon, required this.title, this.subtitle, this.iconBg, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      IconBubble(icon, bg: iconBg),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: RA.ink)),
          if (subtitle != null) Text(subtitle!, style: const TextStyle(color: RA.muted, fontSize: 13)),
        ]),
      ),
      ?trailing,
    ]);
  }
}

class IconBubble extends StatelessWidget {
  final IconData icon;
  final Color? bg;
  final Color? fg;
  final double size;
  const IconBubble(this.icon, {super.key, this.bg, this.fg, this.size = 52});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg ?? RA.tealSoft, shape: BoxShape.circle),
      child: Icon(icon, color: fg ?? RA.teal, size: size * .48),
    );
  }
}

class KV extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool bold;
  const KV(this.label, this.value, {super.key, this.valueColor, this.bold = true});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Expanded(child: Text(label, style: const TextStyle(color: RA.muted, fontSize: 15))),
        const SizedBox(width: 12),
        Flexible(
          child: Text(value,
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 15.5, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: valueColor ?? RA.ink)),
        ),
      ]),
    );
  }
}

class StatTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color bg;
  final VoidCallback? onTap;
  const StatTile({super.key, required this.icon, required this.label, required this.value, this.bg = Colors.white, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: RA.teal, size: 28),
            const SizedBox(height: 14),
            Text(label, style: const TextStyle(color: RA.ink, fontSize: 13.5)),
            const SizedBox(height: 6),
            FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: heading.copyWith(fontSize: 24, color: RA.ink))),
          ]),
        ),
      ),
    );
  }
}

class MiniStat extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color bg;
  const MiniStat({super.key, required this.icon, required this.label, required this.value, this.bg = RA.tealSoft});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: RA.line)),
      child: Row(children: [
        IconBubble(icon, bg: bg, size: 46),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: RA.muted, fontSize: 12.5), maxLines: 2),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: heading.copyWith(fontSize: 22))),
          ]),
        ),
      ]),
    );
  }
}

class SectionHeading extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? note;
  const SectionHeading(this.icon, this.title, {super.key, this.note});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Icon(icon, color: RA.teal, size: 24),
        const SizedBox(width: 10),
        Text(title, style: heading.copyWith(fontSize: 20)),
        if (note != null) ...[
          const SizedBox(width: 12),
          Expanded(child: Text(note!, style: const TextStyle(color: RA.muted, fontSize: 12.5))),
        ],
      ]),
    );
  }
}

class StatusChip extends StatelessWidget {
  final String status;
  const StatusChip(this.status, {super.key});

  static const _map = {
    'active': (RA.green, Color(0xFFE3F6EE)),
    'confirmed': (RA.green, Color(0xFFE3F6EE)),
    'paid': (RA.green, Color(0xFFE3F6EE)),
    'approved': (RA.green, Color(0xFFE3F6EE)),
    'delivered': (RA.green, Color(0xFFE3F6EE)),
    'verified': (RA.green, Color(0xFFE3F6EE)),
    'pending': (RA.amber, RA.amberSoft),
    'reserved': (RA.amber, RA.amberSoft),
    'submitted': (RA.amber, RA.amberSoft),
    'qualified': (RA.amber, RA.amberSoft),
    'rejected': (RA.red, RA.redSoft),
    'cancelled': (RA.red, RA.redSoft),
    'returned': (RA.red, RA.redSoft),
    'reversed': (RA.red, RA.redSoft),
    'suspended': (RA.red, RA.redSoft),
    'won': (RA.green, Color(0xFFE3F6EE)),
    'converted': (RA.green, Color(0xFFE3F6EE)),
    'dispatched': (RA.teal, RA.tealSoft),
    'sent': (RA.teal, RA.tealSoft),
    'follow_up': (RA.amber, RA.amberSoft),
    'packed': (RA.amber, RA.amberSoft),
    'lost': (RA.red, RA.redSoft),
  };

  @override
  Widget build(BuildContext context) {
    final c = _map[status] ?? (RA.muted, const Color(0xFFEEF1F4));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.$2, borderRadius: BorderRadius.circular(99)),
      child: Text(status.replaceAll('_', ' ').toUpperCase(),
          style: TextStyle(color: c.$1, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: .5)),
    );
  }
}

class Pill extends StatelessWidget {
  final String text;
  const Pill(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600, color: RA.navy, fontSize: 13)),
      );
}

class ProgressLine extends StatelessWidget {
  final double value;
  const ProgressLine(this.value, {super.key});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: LinearProgressIndicator(
          value: value.clamp(0, 1).toDouble(),
          minHeight: 8,
          backgroundColor: RA.line,
          valueColor: const AlwaysStoppedAnimation(RA.teal),
        ),
      );
}

/// Loads [load] and rebuilds with the result; pull to refresh included.
class Loader<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() refresh) builder;
  const Loader({super.key, required this.load, required this.builder});

  @override
  State<Loader<T>> createState() => LoaderState<T>();
}

class LoaderState<T> extends State<Loader<T>> {
  T? _data;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    setState(() => _loading = _data == null);
    try {
      final d = await widget.load();
      if (!mounted) return;
      setState(() {
        _data = d;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator(color: RA.teal));
    if (_error != null && _data == null) {
      return ErrorView(message: friendlyError(_error!), onRetry: refresh);
    }
    return widget.builder(context, _data as T, refresh);
  }
}

class ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const ErrorView({super.key, required this.message, required this.onRetry});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_rounded, size: 48, color: RA.muted),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: RA.muted)),
            const SizedBox(height: 16),
            SizedBox(width: 160, child: OutlinedButton(onPressed: onRetry, child: const Text('Try again'))),
          ]),
        ),
      );
}

class EmptyView extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyView(this.icon, this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(40),
        child: Column(children: [
          Icon(icon, size: 44, color: RA.line),
          const SizedBox(height: 10),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: RA.muted)),
        ]),
      );
}

void toast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), backgroundColor: error ? RA.red : RA.navy));
}

/// Simple scaffold for secondary pages.
class SubPage extends StatelessWidget {
  final String title;
  final Widget body;
  final List<Widget>? actions;
  const SubPage({super.key, required this.title, required this.body, this.actions});
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text(title), actions: actions), body: SafeArea(top: false, child: body));
}
