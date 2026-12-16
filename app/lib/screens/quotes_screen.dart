import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class QuotesScreen extends StatefulWidget {
  const QuotesScreen({super.key});
  @override
  State<QuotesScreen> createState() => _QuotesScreenState();
}

class _QuotesScreenState extends State<QuotesScreen> {
  String? _status;
  String _search = '';
  Timer? _debounce;
  final _key = GlobalKey<LoaderState<List<Json>>>();

  static const _filters = <String?, String>{
    null: 'All',
    'due': 'Follow-up due',
    'sent': 'Sent',
    'follow_up': 'Follow-up',
    'won': 'Won',
    'converted': 'Ordered',
    'lost': 'Lost',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Quotes & leads')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: RA.teal,
        foregroundColor: Colors.white,
        onPressed: () => context.go('/sales'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New quote'),
      ),
      body: SafeArea(
        top: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search client, mobile or quote no.'),
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 400), () {
                  _search = v;
                  _key.currentState?.refresh();
                });
              },
            ),
          ),
          SizedBox(
            height: 54,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), children: [
              for (final f in _filters.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(label: Text(f.value), selected: _status == f.key, onSelected: (_) {
                    setState(() => _status = f.key);
                    _key.currentState?.refresh();
                  }),
                ),
            ]),
          ),
          Expanded(
            child: Loader<List<Json>>(
              key: _key,
              load: () => Api.myQuotes(status: _status, search: _search),
              builder: (context, list, refresh) => RefreshIndicator(
                onRefresh: refresh,
                child: list.isEmpty
                    ? ListView(children: const [EmptyView(Icons.request_quote_outlined, 'No quotes here yet. Pick products in Sales and tap Quote.')])
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final q = list[i];
                          final next = q['next_follow_up'] == null ? null : DateTime.tryParse(q['next_follow_up']);
                          final due = next != null && !next.isAfter(DateTime.now()) && (q['status'] == 'sent' || q['status'] == 'follow_up');
                          return SectionCard(
                            onTap: () => context.push('/quotes/${q['id']}').then((_) => refresh()),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                Expanded(child: Text(q['client_name'], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                                StatusChip(q['status'] == 'converted' ? 'converted' : q['status']),
                              ]),
                              const SizedBox(height: 2),
                              Text('${q['quote_no']} · ${q['client_phone']}${q['city'] != null ? ' · ${q['city']}' : ''}',
                                  style: const TextStyle(color: RA.muted, fontSize: 13)),
                              const SizedBox(height: 8),
                              Row(children: [
                                if (due)
                                  const Expanded(child: Text('Follow up today', style: TextStyle(color: RA.amber, fontWeight: FontWeight.w700, fontSize: 13)))
                                else
                                  Expanded(
                                    child: Text(next != null && q['status'] != 'converted' ? 'Next follow-up ${dateShort(q['next_follow_up'])}' : dateShort(q['updated_at']),
                                        style: const TextStyle(color: RA.muted, fontSize: 13)),
                                  ),
                                Text(inr(q['total']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: RA.navy)),
                              ]),
                            ]),
                          );
                        },
                      ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
