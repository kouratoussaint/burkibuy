import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../places/place.dart';

class Profile {
  const Profile({
    this.id,
    this.firstName,
    this.lastName,
    this.whatsapp,
    this.avatarPath,
    this.completedAt,
    this.termsVersion,
    this.gender,
  });

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
    id: j['id'] as String?,
    firstName: j['first_name'] as String?,
    lastName: j['last_name'] as String?,
    whatsapp: j['whatsapp_e164'] as String?,
    avatarPath: j['avatar_path'] as String?,
    completedAt: j['profile_completed_at'] == null ? null : DateTime.parse(j['profile_completed_at'] as String),
    termsVersion: j['terms_version'] as String?,
    gender: j['gender'] as String?,
  );

  /// Compte auquel appartient ce profil : évite d'utiliser celui de la session précédente pendant un changement
  /// de compte (invité puis vrai compte, D70).
  final String? id;
  final String? firstName;
  final String? lastName;
  final String? whatsapp;
  final String? avatarPath;
  final DateTime? completedAt;

  /// Version des CGU et de la politique de confidentialité acceptée (lot 9.3).
  final String? termsVersion;

  /// `female`, `male` ou null (non précisé) : facultatif, pour les statistiques de BurkiBuy seulement (lot 5).
  final String? gender;

  bool get isComplete => completedAt != null;
}

/// Adresse au format validé (M9) : ville, quartier, secteur, repère.
class Address {
  const Address({
    this.id,
    required this.label,
    required this.city,
    this.district,
    this.sector,
    this.landmark,
    this.phone,
    this.isDefault = false,
    this.place = const Place(),
  });

  factory Address.fromJson(Map<String, dynamic> j) => Address(
    id: j['id'] as String,
    label: (j['label'] as String?) ?? 'Adresse',
    city: j['city'] as String,
    district: j['district'] as String?,
    sector: j['sector'] as String?,
    landmark: j['landmark'] as String?,
    phone: j['phone'] as String?,
    isDefault: (j['is_default'] as bool?) ?? false,
    place: Place.fromJson(j),
  );

  final String? id;
  final String label;
  final String city;
  final String? district;
  final String? sector;
  final String? landmark;
  final String? phone;
  final bool isDefault;

  /// Position sur la carte et repère vocal.
  final Place place;

  /// Ligne lisible : « Ouagadougou · Tampouy · Secteur 21 ».
  String get summary => [
    city,
    if (district != null && district!.isNotEmpty) district!,
    if (sector != null && sector!.isNotEmpty) 'Secteur $sector',
  ].join(' · ');

  Map<String, dynamic> toRow(String userId) => {
    'user_id': userId,
    'label': label,
    'city': city.trim(),
    'district': _blankToNull(district),
    'sector': _blankToNull(sector),
    'landmark': _blankToNull(landmark),
    'phone': _blankToNull(phone),
    ...place.toRow(),
  };

  static String? _blankToNull(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
}

class ProfileFailure implements Exception {
  const ProfileFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Profil et adresses du client connecté. La RLS limite chaque requête à ses données.
class ProfileRepository {
  ProfileRepository(this._client);

  final SupabaseClient _client;

  String get _uid {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw const ProfileFailure('Session expirée. Reconnectez-vous.');
    return id;
  }

  /// Version en vigueur des CGU et de la politique de confidentialité (réglage public legal.terms_version).
  Future<String?> currentTermsVersion() => _guard(() async {
    final row = await _client.from('app_settings').select('value').eq('key', 'legal.terms_version').maybeSingle();
    return row?['value'] as String?;
  });

  /// Enregistre l'acceptation de la version en vigueur (RPC accept_terms, refusée si elle a changé entre-temps).
  Future<void> acceptTerms(String version) =>
      _guard(() => _client.rpc<dynamic>('accept_terms', params: {'p_version': version}));

  Future<Profile> fetchProfile() => _guard(() async {
    final row = await _client
        .from('profiles')
        .select('id, first_name, last_name, whatsapp_e164, avatar_path, profile_completed_at, terms_version, gender')
        .eq('id', _uid)
        .single();
    return Profile.fromJson(row);
  });

  /// Identité « Nom Prénom » (D68) : chaque partie est facultative ; une partie vide est enregistrée vide (null).
  Future<void> updateProfile({String? lastName, String? firstName, required String whatsapp}) => _guard(() async {
    String? clean(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
    await _client
        .from('profiles')
        .update({'last_name': clean(lastName), 'first_name': clean(firstName), 'whatsapp_e164': whatsapp})
        .eq('id', _uid);
  });

  Future<void> setGender(String? gender) =>
      _guard(() async => _client.from('profiles').update({'gender': gender}).eq('id', _uid));

  /// Dépose la photo dans avatars/`uid`/ et enregistre son chemin dans le profil.
  Future<String> uploadAvatar(Uint8List bytes, {required String extension}) => _guard(() async {
    final ext = extension.toLowerCase() == 'png' ? 'png' : 'jpg';
    final path = '$_uid/avatar.$ext';
    await _client.storage
        .from('avatars')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(upsert: true, contentType: ext == 'png' ? 'image/png' : 'image/jpeg'),
        );
    await _client.from('profiles').update({'avatar_path': path}).eq('id', _uid);
    return path;
  });

  /// URL temporaire (1 h) de la photo, le bucket étant privé.
  Future<String?> avatarUrl(String? path) async {
    if (path == null) return null;
    try {
      return await _client.storage.from('avatars').createSignedUrl(path, 3600);
    } catch (_) {
      return null;
    }
  }

  Future<List<Address>> listAddresses() => _guard(() async {
    final rows = await _client
        .from('addresses')
        .select('id, label, city, district, sector, landmark, phone, is_default, lat, lng, voice_path, voice_seconds')
        .eq('user_id', _uid)
        .order('is_default', ascending: false)
        .order('created_at');
    return rows.map(Address.fromJson).toList();
  });

  Future<String> saveAddress(Address address, {required bool makeDefault}) => _guard(() async {
    final String id;
    final values = address.toRow(_uid);
    if (address.place.voiceBytes case final bytes?) {
      values['voice_path'] = await VoiceStore(_client).upload(bytes);
      values['voice_seconds'] = address.place.voiceSeconds;
    }
    if (address.id == null) {
      final row = await _client.from('addresses').insert(values).select('id').single();
      id = row['id'] as String;
    } else {
      await _client.from('addresses').update(values).eq('id', address.id!);
      id = address.id!;
    }
    if (makeDefault) await setDefaultAddress(id);
    return id;
  });

  Future<void> setDefaultAddress(String id) => _guard(() async {
    await _client.rpc<dynamic>('set_default_address', params: {'p_address_id': id});
  });

  Future<void> deleteAddress(String id) => _guard(() async {
    await _client.from('addresses').delete().eq('id', id);
  });

  /// Villes proposées dans le menu (paramètre public `address.cities`).
  /// Liste vide tant que l'atelier ne l'a pas fournie : la saisie reste libre.
  Future<List<String>> cities() async {
    try {
      final row = await _client.from('app_settings').select('value').eq('key', 'address.cities').maybeSingle();
      final value = row?['value'];
      return value is List ? value.map((e) => e.toString()).toList() : const [];
    } catch (_) {
      return const [];
    }
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on ProfileFailure {
      rethrow;
    } on PostgrestException catch (e) {
      throw ProfileFailure(switch (e.code) {
        '23514' => 'Une information saisie n\'est pas au bon format.',
        '42501' => 'Action non autorisée.',
        'P0002' => 'Adresse introuvable.',
        _ => 'Enregistrement impossible. Vérifiez votre connexion et réessayez.',
      });
    } on StorageException {
      throw const ProfileFailure('Envoi de la photo impossible (2 Mo maximum, JPEG ou PNG).');
    } catch (_) {
      throw const ProfileFailure('Connexion impossible. Vérifiez votre réseau et réessayez.');
    }
  }
}
