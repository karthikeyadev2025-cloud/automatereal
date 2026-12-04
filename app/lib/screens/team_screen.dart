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
          if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: RA.teal))),
          for (final lv in _levels) _Level(level: lv, onTap: (id) => _load(root: id)),
          if (_levels.every((l) => toD(l['occupied']) == 0) && !_loading)
            const EmptyView(Icons.group_add_outlined, 'No one below this position yet. Share your consultant ID to grow your team.'),
          if (_hasMore)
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
