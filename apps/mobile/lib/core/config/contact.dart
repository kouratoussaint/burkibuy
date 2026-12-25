import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../supabase/providers.dart';

/// Coordonnées publiques de BurkiBuy (Paramètres › Identité). Valeurs de départ : repli hors connexion (B26).
class ShopContact {
  const ShopContact({
    this.name = 'BurkiBuy',
    this.address = '',
    this.city = 'Ouagadougou',
    this.phone = '+226 65 25 82 01',
    this.email = 'contact@burkibuy.com',
  });

  factory ShopContact.fromJson(Map<dynamic, dynamic> j) {
    String v(String key) => (j[key] as String? ?? '').trim();
    return ShopContact(
      name: v('name').isEmpty ? 'BurkiBuy' : v('name'),
      address: v('address'),
      city: v('city'),
      phone: v('phone'),
      email: v('email'),
    );
  }

  final String name;
  final String address;
  final String city;
  final String phone;
  final String email;

  /// « Ouagadougou », ou « Secteur 15, Ouagadougou ».
  String get place => [address, city].where((s) => s.isNotEmpty).join(', ');
  String get phoneDigits => phone.replaceAll(RegExp(r'[^+0-9]'), '');
}

/// Mention légale unique du développeur : seule place où son nom paraît (B26).
const developedBy = 'Développé par FasoSoft';

final shopContactProvider = FutureProvider<ShopContact>((ref) async {
  final row = await ref
      .watch(supabaseClientProvider)
      .from('app_settings')
      .select('value')
      .eq('key', 'shop.identity')
      .maybeSingle();
  final v = row?['value'];
  return v is Map ? ShopContact.fromJson(v) : const ShopContact();
});
