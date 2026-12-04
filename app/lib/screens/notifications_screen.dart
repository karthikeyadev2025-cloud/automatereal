import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'Notifications',
      body: Loader<List<Json>>(
        load: () async {
          final l = await Api.notifications();
          Api.markNotificationsRead().ignore();
          return l;
        },
        builder: (context, list, refresh) => RefreshIndicator(
          onRefresh: refresh,
          child: list.isEmpty
              ? ListView(children: const [EmptyView(Icons.notifications_none_rounded, 'You are all caught up.')])
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final n = list[i];
                    final unread = n['read_at'] == null && n['consultant_id'] != null;
                    final route = (n['data'] as Map?)?['route'] as String?;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(vertical: 6),
                      leading: IconBubble(n['consultant_id'] == null ? Icons.campaign_rounded : Icons.notifications_rounded, size: 44,
                          bg: unread ? RA.tealSoft : const Color(0xFFF1F3F5), fg: unread ? RA.teal : RA.muted),
                      title: Text(n['title'], style: TextStyle(fontWeight: unread ? FontWeight.w700 : FontWeight.w600)),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(n['body']),
                        const SizedBox(height: 4),
                        Text(dateTime(n['created_at']), style: const TextStyle(fontSize: 12, color: RA.muted)),
                      ]),
                      onTap: route != null && route != '/notifications'
                          ? () => const {'/', '/sales', '/team', '/earnings', '/more'}.contains(route) ? context.go(route) : context.push(route)
                          : null,
                    );
                  },
                ),
        ),
      ),
    );
  }
}
