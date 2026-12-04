import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

enum _Mode { week, month, lifetime, range }

class BvSummaryScreen extends StatefulWidget {
  const BvSummaryScreen({super.key});
  @override
  State<BvSummaryScreen> createState() => _BvSummaryScreenState();
}

class _BvSummaryScreenState extends State<BvSummaryScreen> {
  _Mode _mode = _Mode.week;
  DateTime _anchor = DateTime.now();
  DateTimeRange? _range;
  Json? _data;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  (DateTime?, DateTime?) get _period {
    switch (_mode) {
      case _Mode.week:
        final s = weekStart(_anchor);
        return (s, s.add(const Duration(days: 6)));
      case _Mode.month:
        return (DateTime(_anchor.year, _anchor.month, 1), DateTime(_anchor.year, _anchor.month + 1, 0));
      case _Mode.lifetime:
        return (null, null);
      case _Mode.range:
        return (_range?.start, _range?.end);
    }
  }

  String get _label {
    final (s, e) = _period;
    switch (_mode) {
      case _Mode.week:
        return 'Week ${isoWeek(s!)} · ${dayMonth(s)} – ${dateShort(e)}';
      case _Mode.month:
        return '${['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'][s!.month - 1]} ${s.year}';
      case _Mode.lifetime:
        return 'Lifetime';
      case _Mode.range:
        return s == null ? 'Pick a date range' : '${dayMonth(s)} – ${dateShort(e)}';
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final (s, e) = _period;
      final d = await Api.bvSummary(s, e);
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _shift(int dir) {
    setState(() {
      _anchor = _mode == _Mode.week ? _anchor.add(Duration(days: 7 * dir)) : DateTime(_anchor.year, _anchor.month + dir, 1);
    });
    _load();
  }

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(context: context, firstDate: DateTime(2025), lastDate: DateTime.now(), initialDateRange: _range);
    if (r == null) return;
    setState(() {
      _range = r;
      _mode = _Mode.range;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    return SubPage(
      title: 'Business Volume Summary',
      actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded, color: RA.teal))],
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Text('Review B2B and B2C business volume for the period you choose.', style: TextStyle(color: RA.muted, fontSize: 15)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              for (final m in [(_Mode.week, 'Week'), (_Mode.month, 'Month'), (_Mode.lifetime, 'Lifetime')]) ...[
                Expanded(
                  child: ChoiceChip(
                    label: SizedBox(width: double.infinity, child: Text(m.$2, textAlign: TextAlign.center)),
                    selected: _mode == m.$1,
                    showCheckmark: false,
                    onSelected: (_) {
                      setState(() { _mode = m.$1; _anchor = DateTime.now(); });
                      _load();
                    },
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: OutlinedButton.icon(onPressed: _pickRange, icon: const Icon(Icons.date_range_rounded), label: const Text('Date Range')),
          ),
          if (_mode == _Mode.week || _mode == _Mode.month)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(children: [
                SizedBox(width: 110, child: OutlinedButton(onPressed: () => _shift(-1), child: const Text('Previous', style: TextStyle(color: RA.teal)))),
                Expanded(child: Text(_mode == _Mode.week ? '${dayMonth(_period.$1!)} – ${dayMonth(_period.$2!)}' : _label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                SizedBox(
                  width: 110,
                  child: OutlinedButton(
                    onPressed: _period.$2!.isAfter(DateTime.now()) ? null : () => _shift(1),
                    child: const Text('Next', style: TextStyle(color: RA.teal)),
                  ),
                ),
              ]),
            ),
          SectionCard(
            child: Row(children: [
              const IconBubble(Icons.calendar_month_rounded),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Selected Period', style: TextStyle(color: RA.muted)),
                  Text(_label, style: heading.copyWith(fontSize: 20, color: RA.ink)),
                ]),
              ),
            ]),
          ),
          if (_loading && d == null) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: RA.teal))),
          if (d != null) ...[
            _pair(MiniStat(icon: Icons.person_rounded, label: 'Personal B2B BV', value: bv(d['personal_b2b'], decimals: true)),
                MiniStat(icon: Icons.groups_rounded, label: 'Total B2B BV', value: bv(d['total_b2b'], decimals: true), bg: const Color(0xFFEAF1FB))),
            const SectionHeading(Icons.account_tree_rounded, 'Team Performance', note: 'Your performance across Team A and Team B'),
            _pair(MiniStat(icon: Icons.account_tree_rounded, label: 'Team A BV', value: bv(d['team_a'], decimals: true)),
                MiniStat(icon: Icons.account_tree_rounded, label: 'Team B BV', value: bv(d['team_b'], decimals: true), bg: const Color(0xFFEAF1FB))),
            const SectionHeading(Icons.history_rounded, 'Carry Forward', note: 'Current unused balance; not limited by the selected period'),
            _pair(MiniStat(icon: Icons.schedule_rounded, label: 'Team A Carry Forward', value: bv(d['carry_a'], decimals: true)),
                MiniStat(icon: Icons.schedule_rounded, label: 'Team B Carry Forward', value: bv(d['carry_b'], decimals: true), bg: const Color(0xFFEAF1FB))),
            SectionHeading(Icons.calendar_today_rounded, 'B2C Activity', note: _label),
            _pair(MiniStat(icon: Icons.person_rounded, label: 'Personal B2C BV', value: bv(d['personal_b2c'], decimals: true)),
                MiniStat(icon: Icons.groups_rounded, label: 'B2C Team BV', value: bv(d['b2c_team'], decimals: true), bg: const Color(0xFFEAF1FB))),
            const SizedBox(height: 8),
            SectionCard(
              child: Row(children: [
                const IconBubble(Icons.diversity_3_rounded, bg: Color(0xFFF1F3F5)),
                const SizedBox(width: 14),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Total Team Members', style: TextStyle(color: RA.muted, fontSize: 15)),
                  Text(count(d['team_members']), style: heading.copyWith(fontSize: 30, color: RA.ink)),
                ]),
              ]),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _pair(Widget a, Widget b) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]),
      );
}
