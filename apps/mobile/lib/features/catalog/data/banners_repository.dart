import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/shop_models.dart';
import 'catalog_repository.dart';

/// Bannières de l'accueil, côté équipe (lot 10.3) : droits vérifiés en base (catalog.manage, RLS).
class BannersRepository {
  BannersRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<List<HomeBanner>> list() => _guard(() async {
    final rows = await _client
        .from('home_banners')
        .select('*, design_view')
        .order('position', ascending: true)
        .order('created_at', ascending: true);
    return [for (final r in rows) HomeBanner.fromJson(r)];
  });

  /// Crée ([id] nul) ou met à jour une bannière.
  Future<void> save(HomeBanner b, {String? id}) => _guard(() async {
    if (id == null) {
      await _client.from('home_banners').insert(b.toRow());
    } else {
      await _client.from('home_banners').update(b.toRow()).eq('id', id);
    }
  });

  Future<void> setActive(String id, bool active) =>
      _guard(() async => _client.from('home_banners').update({'active': active}).eq('id', id));

  Future<void> delete(HomeBanner b) => _guard(() async {
    await _client.from('home_banners').delete().eq('id', b.id);
    if (b.imagePath != null) {
      try {
        await _client.storage.from(catalogBucket).remove([b.imagePath!]);
      } catch (_) {}
    }
  });

  /// Échange les positions de deux bannières (monter, descendre).
  Future<void> swap(HomeBanner a, HomeBanner b) => _guard(() async {
    await _client.from('home_banners').update({'position': b.position}).eq('id', a.id);
    await _client.from('home_banners').update({'position': a.position}).eq('id', b.id);
  });

  /// Dépose l'image d'une bannière (dossier banners/ du bucket public) ; renvoie son chemin.
  Future<String> uploadImage(Uint8List bytes, String extension) => _guard(() async {
    final ext = extension.toLowerCase() == 'png' ? 'png' : 'jpg';
    final id = List.generate(16, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
    final path = 'banners/$id.$ext';
    await _client.storage
        .from(catalogBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: ext == 'png' ? 'image/png' : 'image/jpeg', cacheControl: '31536000'),
        );
    return path;
  });
}
