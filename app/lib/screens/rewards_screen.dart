import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class RewardsScreen extends StatelessWidget {
  const RewardsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'Rewards & Achievements',
      body: Loader<Json>(
        load: Api.rewards,
        builder: (context, d, refresh) {
          final items = List<Json>.from(d['items']);
          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              SectionCard(
                color: RA.navy,
                child: Row(children: [
                  const IconBubble(Icons.emoji_events_rounded, bg: Color(0x332EE6C9), fg: RA.tealBright, size: 60),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Your qualifying BV', style: TextStyle(color: Color(0xFFC9D6E3))),
                      Text(bv(d['qualifying_bv']), style: heading.copyWith(color: Colors.white, fontSize: 30)),
                      const Text('Lifetime matched BV from weekly team matching', style: TextStyle(color: Color(0xFF9FB3C8), fontSize: 12.5)),
                    ]),
                  ),
                ]),
              ),
              if (items.isEmpty) const EmptyView(Icons.emoji_events_outlined, 'Rewards will appear here soon.'),
              for (final a in items) _Reward(a: a),
            ]),
          );
        },
      ),
    );
  }
}

class _Reward extends StatelessWidget {
  final Json a;
  const _Reward({required this.a});

  @override
  Widget build(BuildContext context) {
    final p = toD(a['progress']);
    final state = a['state'] as String?;
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if ((a['image_url'] ?? '').toString().isNotEmpty)
            ClipRRect(borderRadius: BorderRadius.circular(12), child: CachedNetworkImage(imageUrl: Api.imageUrl(a['image_url']), width: 56, height: 56, fit: BoxFit.cover))
          else
            IconBubble(p >= 1 ? Icons.workspace_premium_rounded : Icons.emoji_events_outlined, bg: p >= 1 ? RA.amberSoft : RA.tealSoft, fg: p >= 1 ? RA.amber : RA.teal),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a['title'], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
              if (a['reward_item'] != null) Text(a['reward_item'], style: const TextStyle(color: RA.muted)),
            ]),
          ),
          if (state != null) StatusChip(state),
        ]),
        const SizedBox(height: 14),
        ProgressLine(p),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text('${(p * 100).toStringAsFixed(0)}% · ${bv(a['required_bv'])} BV required', style: const TextStyle(color: RA.muted, fontSize: 13))),
          if (toD(a['reward_amount']) > 0) Text(inr(a['reward_amount']), style: const TextStyle(fontWeight: FontWeight.w700, color: RA.teal)),
        ]),
        if (a['description'] != null) ...[const SizedBox(height: 6), Text(a['description'], style: const TextStyle(fontSize: 13.5))],
      ]),
    );
  }
}
