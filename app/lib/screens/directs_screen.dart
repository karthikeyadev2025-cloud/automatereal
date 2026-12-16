import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class DirectsScreen extends StatelessWidget {
  const DirectsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'My Direct Referrals',
      body: Loader<List<Json>>(
        load: Api.directs,
        builder: (context, list, refresh) => RefreshIndicator(
          onRefresh: refresh,
          child: list.isEmpty
              ? ListView(children: const [EmptyView(Icons.person_add_alt_1_outlined, 'You have not sponsored anyone yet. Share your consultant ID from Home.')])
              : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Text('${list.length} consultant${list.length == 1 ? '' : 's'} joined with your ID', style: const TextStyle(color: RA.muted)),
                  ),
                  for (final m in list)
                    SectionCard(
                      padding: const EdgeInsets.all(14),
                      child: Row(children: [
                        const IconBubble(Icons.person_rounded, size: 46),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(m['name'], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
                            Text('${m['code']} · ${m['leg'] == null ? 'placed after KYC' : 'Team ${m['leg']}'} · joined ${dateShort(m['joined_at'])}', style: const TextStyle(color: RA.muted, fontSize: 12.5)),
                            const SizedBox(height: 4),
                            StatusChip(m['status']),
                          ]),
                        ),
                        IconButton(
                          onPressed: () => launchUrl(Uri.parse('https://wa.me/91${m['phone']}'), mode: LaunchMode.externalApplication),
                          icon: const Icon(Icons.chat_rounded, color: RA.teal),
                          tooltip: 'WhatsApp',
                        ),
                      ]),
                    ),
                ]),
        ),
      ),
    );
  }
}
