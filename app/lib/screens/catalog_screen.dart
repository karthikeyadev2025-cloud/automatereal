import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});
  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  String _plan = 'B2B';
  final _key = GlobalKey<LoaderState<List<Json>>>();

  Future<void> _share(Json p) async {
    final text = '${p['name']}\n${p['description'] ?? ''}\n\n'
        'Price: ${inr(p['mrp'])} incl. GST\n\n'
        'Real Automation · Smart homes made in Hyderabad\nCall +91 799 377 5414';
    await SharePlus.instance.share(ShareParams(text: text, subject: p['name']));
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'Product Catalog',
      body: Column(children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Align(alignment: Alignment.centerLeft, child: Text('Browse products eligible for consultant sales.', style: TextStyle(color: RA.muted, fontSize: 15))),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            for (final p in const ['B2B', 'B2C']) ...[
              ChoiceChip(label: Text('$p Plan'), selected: _plan == p, onSelected: (_) {
                setState(() => _plan = p);
                _key.currentState?.refresh();
              }),
              const SizedBox(width: 8),
            ],
          ]),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Loader<List<Json>>(
            key: _key,
            load: () => Api.products(plan: _plan),
            builder: (context, list, refresh) => RefreshIndicator(
              onRefresh: refresh,
              child: list.isEmpty
                  ? ListView(children: const [EmptyView(Icons.inventory_2_outlined, 'No products in this plan yet.')])
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final p = list[i];
                        return SectionCard(
                          padding: const EdgeInsets.all(14),
                          child: Row(children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: CachedNetworkImage(
                                imageUrl: Api.imageUrl(p['image_url']),
                                width: 96,
                                height: 96,
                                fit: BoxFit.cover,
                                errorWidget: (_, _, _) => Container(width: 96, height: 96, color: RA.tealSoft, child: const Icon(Icons.home_rounded, color: RA.teal)),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(p['name'], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                                Text('Product #${p['id']} · SKU ${p['sku']}', style: const TextStyle(color: RA.muted, fontSize: 12.5)),
                                Text('$_plan Plan eligible', style: const TextStyle(color: RA.teal, fontWeight: FontWeight.w600, fontSize: 13)),
                                Text(_plan == 'B2B' ? 'DP ${inr(p['price'])} · MRP ${inr(p['mrp'])}' : 'MRP ${inr(p['mrp'])} incl. GST', style: const TextStyle(color: RA.teal, fontWeight: FontWeight.w700)),
                                Text(_plan == 'B2B' ? '${rbp(p['price'])} · MRP ${rbp(p['mrp'])}' : rbp(p['mrp']), style: const TextStyle(color: RA.navy, fontWeight: FontWeight.w600, fontSize: 13)),
                                Text('${bv(p['bv'])} BV', style: const TextStyle(color: RA.muted, fontSize: 12.5)),
                              ]),
                            ),
                            IconButton.outlined(onPressed: () => _share(p), icon: const Icon(Icons.share_rounded, color: RA.teal)),
                          ]),
                        );
                      },
                    ),
            ),
          ),
        ),
      ]),
    );
  }
}
