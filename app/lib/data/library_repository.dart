import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/json_cache.dart';
import 'models.dart';

/// Access to the library. Read methods return streams that first emit the
/// cached copy (instant display), then the fresh server copy if it differs.
class LibraryRepository {
  LibraryRepository(this._api, this._cache);

  final ApiClient _api;
  final JsonCache _cache;

  Stream<T> _cached<T>(String key, Future<Object?> Function() fetch, T Function(dynamic) parse) async* {
    final cached = await _cache.read(key);
    if (cached != null) yield parse(cached);
    try {
      final fresh = await fetch();
      if (await _cache.write(key, fresh) || cached == null) yield parse(fresh);
    } catch (e) {
      if (cached == null) rethrow; // offline with a warm cache: keep showing it
    }
  }

  /// Fetches every page of a paginated list (the whole library is small
  /// enough: ~5,000 tracks) so lists scroll and filter without waiting.
  Future<List<dynamic>> _all(String path, [Map<String, dynamic> query = const {}]) async {
    final out = <dynamic>[];
    String? cursor;
    do {
      final page = await _api.get(path, query: {...query, 'limit': 500, 'cursor': ?cursor}) as Map<String, dynamic>;
      out.addAll(page['items'] as List);
      cursor = page['next'] as String?;
    } while (cursor != null);
    return out;
  }

  static List<T> _list<T>(dynamic j, T Function(Map<String, dynamic>) f) => [
    for (final e in j as List) f(e as Map<String, dynamic>),
  ];

  Stream<HomeData> home() =>
      _cached('home', () => _api.get('/home'), (j) => HomeData.fromJson(j as Map<String, dynamic>));

  Stream<List<Artist>> artists() =>
      _cached('artists', () => _all('/artists', {'album_artists': '1'}), (j) => _list(j, Artist.fromJson));

  Stream<List<Album>> albums(String sort) =>
      _cached('albums:$sort', () => _all('/albums', {'sort': sort}), (j) => _list(j, Album.fromJson));

  Stream<List<Track>> tracks() =>
      _cached('tracks', () => _all('/tracks', {'sort': 'name'}), (j) => _list(j, Track.fromJson));

  Stream<(Artist, List<Album>)> artist(int id) => _cached('artist:$id', () => _api.get('/artists/$id'), (j) {
    final m = j as Map<String, dynamic>;
    return (Artist.fromJson(m['artist'] as Map<String, dynamic>), _list(m['albums'], Album.fromJson));
  });

  Stream<(Album, List<Track>)> album(int id) => _cached('album:$id', () => _api.get('/albums/$id'), (j) {
    final m = j as Map<String, dynamic>;
    return (Album.fromJson(m['album'] as Map<String, dynamic>), _list(m['tracks'], Track.fromJson));
  });

  /// Every track of [albums], album after album, for playing an artist.
  Future<List<Track>> albumsTracks(List<Album> albums) async {
    final all = await Future.wait([for (final a in albums) album(a.id).last]);
    return [for (final (_, tracks) in all) ...tracks];
  }

  /// Search goes straight to the server (FTS answers in milliseconds);
  /// [cancel] aborts the previous keystroke's request.
  /// Text search, optionally narrowed by [filter]. Filter-only searches list
  /// what matches (up to [limit]).
  Future<SearchResult> search(
    String q, {
    SearchFilter filter = const SearchFilter(),
    int limit = 20,
    CancelToken? cancel,
  }) async => SearchResult.fromJson(
    await _api.get('/search', query: {'q': q, 'limit': limit, ...filter.toQuery()}, cancel: cancel),
  );

  /// Listening stats over the last [days] days (0: all time).
  Stream<ListeningStats> stats(int days) => _cached(
    'stats:$days',
    () => _api.get('/stats', query: {'days': days}),
    (j) => ListeningStats.fromJson(j as Map<String, dynamic>),
  );

  Stream<SearchFacets> searchFacets() => _cached(
    'search:facets',
    () => _api.get('/search/facets'),
    (j) => SearchFacets.fromJson(j as Map<String, dynamic>),
  );

  /// Lyrics of a track, or null when it has none. Cached for offline use.
  Future<Lyrics?> lyrics(int trackId) async {
    final key = 'lyrics:$trackId';
    try {
      final j = await _api.get('/tracks/$trackId/lyrics');
      await _cache.write(key, j);
      return Lyrics.fromJson(j as Map<String, dynamic>);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        await _cache.write(key, null);
        return null;
      }
      final cached = await _cache.read(key);
      if (cached is Map<String, dynamic>) return Lyrics.fromJson(cached);
      if (await _cache.readRaw(key) == 'null') return null; // known to have none
      rethrow;
    }
  }

  /// Audio analysis of a track, or null while it is not analysed. Cached
  /// for offline use.
  Future<AnalysisResult?> analysis(int trackId) async {
    final key = 'analysis:$trackId';
    try {
      final j = await _api.get('/tracks/$trackId/analysis');
      await _cache.write(key, j);
      return AnalysisResult.fromJson(j as Map<String, dynamic>);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        await _cache.write(key, null);
        return null;
      }
      final cached = await _cache.read(key);
      if (cached is Map<String, dynamic>) return AnalysisResult.fromJson(cached);
      if (await _cache.readRaw(key) == 'null') return null;
      rethrow;
    }
  }

  /// Queues the track for analysis again ("relancer l'analyse").
  Future<void> resetAnalysis(int trackId) => _api.delete('/tracks/$trackId/analysis');

  /// The followed artists ("● artistes suivis", the liked ones), cached for
  /// offline use.
  Stream<List<FollowedArtist>> follows() => _cached('follows', () => _api.get('/follows'), (j) {
    return [for (final a in (j as Map)['items'] as List) FollowedArtist.fromJson(a as Map<String, dynamic>)];
  });

  /// The recent and upcoming releases of the library's artists, most
  /// recent first ("[tout]" of "● nouvelles sorties").
  Stream<List<NewRelease>> releases() => _cached('releases', () => _api.get('/releases'), (j) {
    return [for (final r in (j as Map)['items'] as List) NewRelease.fromJson(r as Map<String, dynamic>)];
  });

  /// The tracks of a mix of the day, in play order.
  Future<List<Track>> mixTracks(int position) async {
    final j = await _api.get('/mixes/$position') as Map<String, dynamic>;
    return [for (final t in j['tracks'] as List? ?? const []) Track.fromJson(t as Map<String, dynamic>)];
  }

  /// How far the analysis of the library is, and whether it is on.
  Future<AnalysisStatus> analysisStatus() async =>
      AnalysisStatus.fromJson(await _api.get('/analysis') as Map<String, dynamic>);

  /// "analyse audio [off] [on]" (server-wide).
  Future<AnalysisStatus> setAnalysisEnabled(bool on) async =>
      AnalysisStatus.fromJson(await _api.patch('/analysis', {'enabled': on}) as Map<String, dynamic>);

  /// "réinitialiser l'analyse audio": every track is analysed again.
  Future<void> resetAllAnalysis() => _api.delete('/analysis');

  /// A batch of radio tracks after [seed]. [recent]: the tracks played
  /// since the last batch, oldest first (they steer the radio); [exclude]:
  /// the tracks still queued. Not cached: a radio needs the server.
  Future<List<Track>> radio(RadioSeed seed, {List<int> recent = const [], List<int> exclude = const []}) async {
    final j = await _api.get(
      '/radio',
      query: {
        seed.kind: seed.id,
        if (recent.isNotEmpty) 'recent': recent.join(','),
        if (exclude.isNotEmpty) 'exclude': exclude.join(','),
      },
    ) as Map<String, dynamic>;
    return [for (final t in j['items'] as List) Track.fromJson(t as Map<String, dynamic>)];
  }

  // --- playlists -----------------------------------------------------------

  Stream<PlaylistTree> playlistTree() => _cached(
    'playlists:tree',
    () => _api.get('/playlists/tree'),
    (j) => PlaylistTree.fromJson(j as Map<String, dynamic>),
  );

  Stream<List<PlaylistEntry>> playlistTracks(int id) => _cached(
    'playlist:$id:tracks',
    () => _api.get('/playlists/$id/tracks'),
    (j) => _list((j as Map)['items'], PlaylistEntry.fromJson),
  );

  Future<int> createFolder(String name, int? parentId) async =>
      (await _api.post('/folders', {'name': name, 'parent_id': parentId}))['id'] as int;

  Future<Playlist> createPlaylist(String name, int? folderId, [List<int> trackIds = const []]) async =>
      Playlist.fromJson(await _api.post('/playlists', {'name': name, 'folder_id': folderId, 'track_ids': trackIds}));

  Future<void> renameFolder(int id, String name) => _api.patch('/folders/$id', {'name': name});
  Future<void> moveFolder(int id, int? parentId, {int? position}) =>
      _api.patch('/folders/$id', {'parent_id': parentId, 'position': ?position});
  Future<void> deleteFolder(int id) => _api.delete('/folders/$id');

  Future<void> renamePlaylist(int id, String name) => _api.patch('/playlists/$id', {'name': name});
  Future<void> movePlaylist(int id, int? folderId, {int? position}) =>
      _api.patch('/playlists/$id', {'folder_id': folderId, 'position': ?position});
  Future<void> deletePlaylist(int id) => _api.delete('/playlists/$id');

  /// Ids of the playlists that already hold track [id].
  Future<Set<int>> trackPlaylists(int id) async {
    final j = await _api.get('/tracks/$id/playlists') as Map;
    return {for (final v in j['items'] as List) v as int};
  }

  Future<void> addToPlaylist(int id, List<int> trackIds) => _api.post('/playlists/$id/tracks', {'track_ids': trackIds});
  Future<void> moveEntry(int id, int entryId, int to) =>
      _api.patch('/playlists/$id/tracks', {'entry_id': entryId, 'to_position': to});
  Future<void> removeEntry(int id, int entryId) => _api.delete('/playlists/$id/tracks/$entryId');

  // --- favourites, plays, admin ---------------------------------------------

  Future<Map<String, Set<int>>> favoriteIds() async {
    final j = await _api.get('/favorites') as Map<String, dynamic>;
    return {for (final e in j.entries) e.key: (e.value as List).cast<int>().toSet()};
  }

  /// Favourite tracks and albums, most recently added first.
  Stream<(List<Track>, List<Album>)> favorites() =>
      _cached('favorites', () => _api.get('/favorites', query: {'full': '1'}), (j) {
        final m = j as Map<String, dynamic>;
        return (_list(m['tracks'], Track.fromJson), _list(m['albums'], Album.fromJson));
      });

  Future<void> setFavorite(String kind, int id, bool on) =>
      on ? _api.put('/favorites/$kind/$id') : _api.delete('/favorites/$kind/$id');

  /// Ids of the hidden tracks, cached so they stay skipped offline.
  Stream<Set<int>> hiddenIds() =>
      _cached('hidden', () => _api.get('/hidden'), (j) => ((j as Map)['tracks'] as List).cast<int>().toSet());

  Future<void> setHidden(int id, bool on) => on ? _api.put('/hidden/$id') : _api.delete('/hidden/$id');

  Future<void> reportPlays(List<PlayRecord> plays) => _api.post('/plays', {
    'plays': [for (final p in plays) p.toJson()],
  });

  Future<void> startScan({bool full = false}) => _api.post('/admin/scan${full ? '?full=1' : ''}');

  Future<Map<String, dynamic>> me() async => await _api.get('/me') as Map<String, dynamic>;

  Future<void> logout() => _api.post('/auth/logout');
}

final libraryProvider = Provider<LibraryRepository>(
  (ref) => LibraryRepository(ref.watch(apiProvider), ref.watch(jsonCacheProvider)),
);
