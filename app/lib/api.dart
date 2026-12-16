import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';

SupabaseClient get db => Supabase.instance.client;

typedef Json = Map<String, dynamic>;

class ApiError implements Exception {
  final String message;
  ApiError(this.message);
  @override
  String toString() => message;
}

String friendlyError(Object e) {
  if (e is ApiError) return e.message;
  if (e is PostgrestException) return e.message;
  if (e is AuthException) return e.message;
  final s = e.toString();
  if (s.contains('SocketException') || s.contains('Failed host lookup')) return 'No internet connection. Please try again.';
  return 'Something went wrong. Please try again.';
}

class Api {
  static Future<T> _rpc<T>(String fn, [Json? params]) async {
    try {
      final r = await db.rpc(fn, params: params);
      return r as T;
    } on PostgrestException catch (e) {
      throw ApiError(e.message);
    }
  }

  // ---------- auth
  static Future<Json> checkSponsor(String code) async => Json.from(await _rpc('check_sponsor', {'p_code': code.trim()}));

  static Future<void> signIn(String email, String password) async {
    await db.auth.signInWithPassword(email: email.trim(), password: password);
  }

  static Future<void> register({
    required String fullName,
    required String phone,
    required String email,
    required String password,
    required String sponsorCode,
    String? leg,
    String? city,
    String? state,
  }) async {
    await db.auth.signUp(email: email.trim(), password: password, data: {
      'full_name': fullName.trim(),
      'phone': phone.trim(),
      'sponsor_code': sponsorCode.trim().toUpperCase(),
      if (leg != null && leg.isNotEmpty) 'leg': leg,
      'city': city,
      'state': state,
    });
  }

  static Future<void> resetPassword(String email) => db.auth.resetPasswordForEmail(email.trim());

  static Future<void> changePassword(String password) => db.auth.updateUser(UserAttributes(password: password));

  static Future<void> signOut() => db.auth.signOut();

  static bool get isSignedIn => db.auth.currentSession != null;

  // ---------- reads
  static Future<Json> dashboard() async => Json.from(await _rpc('my_dashboard'));

  static Future<Json> bvSummary(DateTime? from, DateTime? to) async =>
      Json.from(await _rpc('bv_summary', {'p_from': _d(from), 'p_to': _d(to)}));

  static Future<Json> teamLevels({String? root, int fromLevel = 1}) async =>
      Json.from(await _rpc('team_levels', {'p_root': root, 'p_from_level': fromLevel, 'p_levels': 6}));

  static Future<List<Json>> directs() async => List<Json>.from(await _rpc('my_directs'));

  static Future<Json> emi() async => Json.from(await _rpc('emi_overview'));

  static Future<Json> rewards() async => Json.from(await _rpc('rewards_overview'));

  static Future<List<Json>> earnings({int limit = 50, int offset = 0, String? type}) async =>
      List<Json>.from(await _rpc('my_earnings', {'p_limit': limit, 'p_offset': offset, 'p_type': type}));

  /// Catalogue with the price and BV for the plan: B2B = DP, B2C = MRP.
  static Future<List<Json>> products({String? plan}) async {
    var q = db.from('products_catalog').select('id,sku,name,description,image_url,mrp,dp,bv_b2b,bv_b2c,b2b_eligible,b2c_eligible,stock').eq('is_active', true);
    if (plan == 'B2B') q = q.eq('b2b_eligible', true);
    if (plan == 'B2C') q = q.eq('b2c_eligible', true);
    final rows = List<Json>.from(await q.order('sort'));
    return [
      for (final r in rows)
        {
          ...r,
          'price': plan == 'B2C' ? r['mrp'] : r['dp'],
          'bv': plan == 'B2C' ? r['bv_b2c'] : r['bv_b2b'],
        }
    ];
  }

  static Future<Json> planOverview() async => Json.from(await _rpc('plan_overview'));

  static Future<Json> myPoints() async => Json.from(await _rpc('my_points'));

  static Future<List<Json>> banners() async => List<Json>.from(await db.from('banners').select().eq('is_active', true).order('sort'));

  static Future<List<Json>> myOrders({int limit = 50}) async => List<Json>.from(await db
      .from('orders')
      .select('id,order_no,plan,customer_name,customer_phone,total,discount,total_bv,status,created_at,items:order_items(name,qty,line_total)')
      .order('created_at', ascending: false)
      .limit(limit));

  static Future<List<Json>> notifications() async =>
      List<Json>.from(await db.from('notifications').select().order('created_at', ascending: false).limit(100));

  static Future<Json?> kyc() async => await db.from('kyc_details').select().maybeSingle();

  static Future<List<Json>> payouts() async =>
      List<Json>.from(await db.from('payouts').select('id,gross,tds,admin_charge,net,status,utr,paid_at').order('id', ascending: false).limit(50));

  // ---------- writes
  static Future<Json> createOrder({
    required String plan,
    required List<Json> items,
    required Json customer,
    required String idempotencyKey,
    Json? payment,
  }) async =>
      Json.from(await _rpc('create_order', {
        'p_plan': plan,
        'p_items': items,
        'p_customer': customer,
        'p_idempotency_key': idempotencyKey,
        'p_payment': payment ?? {},
      }));

  static Future<void> cancelOrder(String id) => _rpc('cancel_order', {'p_order': id, 'p_reason': 'Cancelled by consultant'});

  static Future<void> submitKyc(Json data) => _rpc('submit_kyc', {'p': data});

  static Future<void> updateProfile(Json data) => _rpc('update_my_profile', {'p': data});

  static Future<void> registerDevice(String token, String platform) =>
      _rpc('register_device', {'p_token': token, 'p_platform': platform});

  static Future<void> requestDeletion() => _rpc('request_account_deletion');

  static Future<void> markNotificationsRead() => _rpc('mark_notifications_read');

  static Future<String> uploadKycDoc(String name, Uint8List bytes, String ext) async {
    final uid = db.auth.currentUser!.id;
    final path = '$uid/$name-${DateTime.now().millisecondsSinceEpoch}.$ext';
    await db.storage.from('kyc').uploadBinary(path, bytes, fileOptions: const FileOptions(upsert: true));
    return path;
  }

  static String? _d(DateTime? d) => d == null ? null : '${d.year}-${_pad(d.month)}-${_pad(d.day)}';
  static String _pad(int n) => n.toString().padLeft(2, '0');

  static String imageUrl(String? path) {
    if (path == null || path.isEmpty) return '';
    if (path.startsWith('http')) return path;
    return '${AppConfig.siteAssetsUrl}$path';
  }
}
