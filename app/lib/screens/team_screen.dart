import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key});
  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  String? _root; // null = me
  final List<Json> _levels = [];
  Json? _info;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _tree = true;
  Object? _error;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({String? root}) async {
    setState(() {
      _root = root;
      _loading = true;
      _error = null;
    });
    try {
      final r = await Api.teamLevels(root: root);
      if (!mounted) return;
      setState(() {
        _info = Json.from(r['root']);
        _levels
          ..clear()
          ..addAll(List<Json>.from(r['levels']));
        _hasMore = r['has_more'] == true;
        _loading = false;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (e) {
      if (mounted) setState(() { _error = e; _loading = false; });
    }
  }

  Future<void> _more() async {
    setState(() => _loadingMore = true);
    try {
      final r = await Api.teamLevels(root: _root, fromLevel: _levels.length + 1);
      if (!mounted) return;
      setState(() {
        _levels.addAll(List<Json>.from(r['levels']));
        _hasMore = r['has_more'] == true;
      });
    } catch (e) {
      if (mounted) toast(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _info == null) return const Center(child: CircularProgressIndicator(color: RA.teal));
    if (_error != null && _info == null) return SafeArea(child: ErrorView(message: friendlyError(_error!), onRetry: () => _load(root: _root)));
    final i = _info!;
    final isMe = i['is_me'] == true;

    return SafeArea(
      child: RefreshIndicator(
        color: RA.teal,
        onRefresh: () => _load(root: _root),
        child: ListView(controller: _scroll, padding: const EdgeInsets.only(bottom: 24), children: [
          const BrandBar(),
          PageTitle('Team', subtitle: 'Your Network, Our Strength', onRefresh: () => _load(root: _root)),
          SectionCard(
            color: RA.tealSoft,
            child: const Row(children: [
              Icon(Icons.groups_rounded, color: RA.teal, size: 32),
              SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Explore your team', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: RA.navy)),
                  Text('View six levels now, or tap any member to continue deeper.', style: TextStyle(color: RA.muted)),
                ]),
              ),
            ]),
          ),
          if (!isMe)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: () => _load(),
                  icon: const Icon(Icons.my_location_rounded, size: 20),
                  label: const Text('Back to my position', style: TextStyle(color: RA.teal)),
                ),
              ),
            ),
          if (isMe)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
              child: Row(children: [
                Expanded(child: StatTile(icon: Icons.groups_rounded, label: 'Team A members', value: count(i['a']), bg: RA.tealSoft)),
                const SizedBox(width: 12),
                Expanded(child: StatTile(icon: Icons.groups_rounded, label: 'Team B members', value: count(i['b']), bg: const Color(0xFFEAF1FB))),
              ]),
            ),
          if (isMe)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(children: [
                Expanded(child: StatTile(icon: Icons.diversity_3_rounded, label: 'Total team members', value: count(i['below']), bg: const Color(0xFFF1F3F5))),
                const SizedBox(width: 12),
                Expanded(child: StatTile(icon: Icons.person_add_alt_1_rounded, label: 'My direct referrals', value: 'View', bg: RA.amberSoft, onTap: () => context.push('/directs'))),
              ]),
            ),
          SectionCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CardHeader(icon: Icons.person_rounded, title: isMe ? 'My Position' : 'Team Member'),
              const SizedBox(height: 12),
              Text(i['name'], style: heading.copyWith(fontSize: 24, color: RA.ink)),
              const SizedBox(height: 6),
              KV('Consultant ID', i['code']),
              KV('Status', titleCase(i['status']), valueColor: i['status'] == 'active' ? RA.teal : RA.amber),
              KV('Position', isMe ? 'Root (You)' : 'Team ${i['leg']} · Level ${i['level']} · Position ${i['position']}'),
              if (!isMe) KV('Team A / Team B', '${count(i['a'])} / ${count(i['b'])}'),
              KV('Members below this position', count(i['below'])),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Team Structure', style: heading.copyWith(fontSize: 24)),
              const Text('Six levels at a time · tap a consultant to explore', style: TextStyle(color: RA.muted)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(children: [
              ChoiceChip(avatar: const Icon(Icons.account_tree_rounded, size: 18), label: const Text('Tree'), selected: _tree, onSelected: (_) => setState(() => _tree = true)),
              const SizedBox(width: 8),
              ChoiceChip(avatar: const Icon(Icons.view_list_rounded, size: 18), label: const Text('Levels'), selected: !_tree, onSelected: (_) => setState(() => _tree = false)),
            ]),
          ),
          if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: RA.teal))),
          if (_tree && !_loading)
            TeamTreeView(
              root: i,
              levels: _levels,
              onTap: (id) => _load(root: id),
              onEmpty: (leg) => toast(context, 'Open spot on Team $leg. Share your consultant ID; new members can choose Team $leg when they join.'),
            ),
          if (!_tree)
            for (final lv in _levels) _Level(level: lv, onTap: (id) => _load(root: id)),
          if (_levels.every((l) => toD(l['occupied']) == 0) && !_loading)
            const EmptyView(Icons.group_add_outlined, 'No one below this position yet. Share your consultant ID to grow your team.'),
          if (_hasMore && !_tree)
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: RA.teal),
                onPressed: _loadingMore ? null : _more,
                child: Text(_loadingMore ? 'Loading…' : 'Load Next 6 Levels'),
              ),
            ),
        ]),
      ),
    );
  }
}

class _Level extends StatelessWidget {
  final Json level;
  final ValueChanged<String> onTap;
  const _Level({required this.level, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final members = List<Json>.from(level['members']);
    if (members.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text('Level ${level['level']} · ${count(level['occupied'])} of ${count(level['capacity'])} positions occupied',
              style: const TextStyle(color: RA.navy, fontWeight: FontWeight.w700, fontSize: 17)),
        ),
        LayoutBuilder(builder: (context, c) {
          final w = (c.maxWidth - 12) / 2;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            for (final m in members)
              SizedBox(
                width: w,
                child: Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                    side: BorderSide(color: m['leg'] == 'A' ? const Color(0xFF3B7DD8) : RA.teal, width: 2.5),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: () => onTap(m['id']),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                      child: Column(children: [
                        const Icon(Icons.person_rounded, color: RA.teal, size: 30),
                        const SizedBox(height: 8),
                        Text(m['name'], textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                        const SizedBox(height: 4),
                        Text(m['code'], style: const TextStyle(color: RA.muted, fontSize: 13)),
                        const SizedBox(height: 4),
                        Text('Position ${m['position']} · Team ${m['leg']}',
                            style: TextStyle(color: m['leg'] == 'A' ? const Color(0xFF3B7DD8) : RA.teal, fontWeight: FontWeight.w600, fontSize: 13)),
                        if (m['status'] != 'active') ...[const SizedBox(height: 4), StatusChip(m['status'])],
                        const SizedBox(height: 4),
                        const Text('Tap to open', style: TextStyle(color: RA.amber, fontSize: 12.5, fontWeight: FontWeight.w500)),
                      ]),
                    ),
                  ),
                ),
              ),
          ]);
        }),
        if (toD(level['occupied']) > members.length)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text('+${count(toD(level['occupied']) - members.length)} more in this level', style: const TextStyle(color: RA.muted))),
      ]),
    );
  }
}

/// Visual binary tree: the selected person and three levels below (15 positions).
class TeamTreeView extends StatefulWidget {
  final Json root;
  final List<Json> levels;
  final ValueChanged<String> onTap;
  final ValueChanged<String> onEmpty;
  const TeamTreeView({super.key, required this.root, required this.levels, required this.onTap, required this.onEmpty});
  @override
  State<TeamTreeView> createState() => TeamTreeViewState();
}

class TeamTreeViewState extends State<TeamTreeView> {
  static const _slot = 96.0;
  static const _rowH = 128.0;
  static const _depth = 3;
  final _sc = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_sc.hasClients) _sc.jumpTo((_sc.position.maxScrollExtent / 2).clamp(0, double.infinity));
    });
  }

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = _slot * (1 << _depth) + 16;
    final byLevel = <int, Map<int, Json>>{};
    for (final lv in widget.levels) {
      final l = (lv['level'] as num).toInt();
      if (l > _depth) continue;
      byLevel[l] = {for (final m in List<Json>.from(lv['members'])) (m['position'] as num).toInt(): m};
    }

    Offset at(int level, int pos) {
      final span = (1 << _depth) / (1 << level);
      return Offset(8 + (pos - .5) * span * _slot, 44 + level * _rowH);
    }

    final nodes = <Widget>[];
    final lines = <(Offset, Offset, bool)>[];
    nodes.add(_node(at(0, 1), widget.root['name'], widget.root['code'], 'R', filled: true, onTap: null));

    for (var l = 1; l <= _depth; l++) {
      for (var p = 1; p <= (1 << l); p++) {
        final parentPos = (p + 1) ~/ 2;
        final parentFilled = l == 1 || byLevel[l - 1]?[parentPos] != null;
        if (!parentFilled) continue;
        final m = byLevel[l]?[p];
        final leg = m?['leg'] ?? (p <= (1 << l) / 2 ? 'A' : 'B');
        lines.add((at(l - 1, parentPos), at(l, p), m != null));
        nodes.add(m == null
            ? _empty(at(l, p), leg, () => widget.onEmpty(leg))
            : _node(at(l, p), m['name'], m['code'], leg, filled: true, status: m['status'], onTap: () => widget.onTap(m['id'])));
      }
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SingleChildScrollView(
          controller: _sc,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: SizedBox(
            width: width,
            height: 44 + _depth * _rowH + 70,
            child: Stack(children: [
              Positioned.fill(child: CustomPaint(painter: _Lines(lines))),
              ...nodes,
            ]),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Row(children: [
            _Legend(color: Color(0xFF3B7DD8), text: 'Team A'),
            SizedBox(width: 16),
            _Legend(color: RA.teal, text: 'Team B'),
            SizedBox(width: 16),
            Expanded(child: Text('Tap a person to open their team', style: TextStyle(color: RA.muted, fontSize: 12.5))),
          ]),
        ),
      ]),
    );
  }

  Widget _node(Offset c, String name, String code, String leg, {required bool filled, String? status, VoidCallback? onTap}) {
    final color = leg == 'R' ? RA.navy : leg == 'A' ? const Color(0xFF3B7DD8) : RA.teal;
    final initials = name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0].toUpperCase()).join();
    return Positioned(
      left: c.dx - _slot / 2,
      top: c.dy - 28,
      width: _slot,
      child: GestureDetector(
        onTap: onTap,
        child: Column(children: [
          Container(
            width: leg == 'R' ? 62 : 54,
            height: leg == 'R' ? 62 : 54,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: leg == 'R' ? RA.navy : Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 3),
              boxShadow: [BoxShadow(color: color.withValues(alpha: .25), blurRadius: 12, offset: const Offset(0, 4))],
            ),
            child: Text(initials, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: leg == 'R' ? Colors.white : color)),
          ),
          const SizedBox(height: 6),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
          Text(code, maxLines: 1, style: const TextStyle(color: RA.muted, fontSize: 10.5)),
          if (status != null && status != 'active')
            Text(status.toUpperCase(), style: const TextStyle(color: RA.amber, fontSize: 9.5, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }

  Widget _empty(Offset c, String leg, VoidCallback onTap) {
    final color = leg == 'A' ? const Color(0xFF3B7DD8) : RA.teal;
    return Positioned(
      left: c.dx - _slot / 2,
      top: c.dy - 24,
      width: _slot,
      child: GestureDetector(
        onTap: onTap,
        child: Column(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: .06),
              border: Border.all(color: color.withValues(alpha: .45), width: 1.5),
            ),
            child: Icon(Icons.add_rounded, color: color.withValues(alpha: .7)),
          ),
          const SizedBox(height: 6),
          Text('Open · $leg', style: TextStyle(color: color.withValues(alpha: .8), fontSize: 11.5, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

class _Lines extends CustomPainter {
  final List<(Offset, Offset, bool)> lines;
  _Lines(this.lines);
  @override
  void paint(Canvas canvas, Size size) {
    for (final (a, b, filled) in lines) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = filled ? 2.2 : 1.4
        ..color = filled ? const Color(0xFFB9C6D3) : const Color(0xFFDCE3EA);
      final mid = (a.dy + b.dy) / 2;
      canvas.drawPath(
        Path()
          ..moveTo(a.dx, a.dy + 28)
          ..cubicTo(a.dx, mid, b.dx, mid, b.dx, b.dy - 26),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _Lines old) => old.lines != lines;
}

class _Legend extends StatelessWidget {
  final Color color;
  final String text;
  const _Legend({required this.color, required this.text});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: color)),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
      ]);
}
