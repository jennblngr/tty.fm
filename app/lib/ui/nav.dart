import 'package:material_ui/material_ui.dart';

import 'screens/album.dart';
import 'screens/artist.dart';
import 'screens/notifications.dart';
import 'screens/now_playing.dart';
import 'screens/playlist.dart';
import 'screens/playlists.dart';
import 'screens/releases.dart';
import 'screens/settings.dart';
import 'shell.dart';

// Navigation helpers. Detail pages open inside the current tab's navigator;
// the full player and settings cover the whole app.

void openAlbum(BuildContext context, int id) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AlbumScreen(id)));

void openArtist(BuildContext context, int id) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ArtistScreen(id)));

void openPlaylist(BuildContext context, int id) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlaylistScreen(id)));

void openFolder(BuildContext context, int id) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlaylistsScreen(folderId: id)));

void openReleases(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReleasesScreen()));

/// The full player. On desktop the shell shows it as a layer that slides
/// up from behind its player bar ([desktopNowPlaying]); on phones it is a
/// page over the whole app ([_nowPlaying] while open). Either way it is
/// opened once, never stacked.
final desktopNowPlaying = ValueNotifier<bool>(false);
Route<void>? _nowPlaying;

bool _routeOpen() => _nowPlaying?.isActive ?? false;

/// Whether [context] is under the desktop shell, which holds the layer.
bool _inDesktopShell(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= desktopWidth && ShellScope.of(context) != null;

void openNowPlaying(BuildContext context, {bool lyrics = false}) {
  if (_routeOpen()) return;
  if (_inDesktopShell(context)) {
    desktopNowPlaying.value = true;
    return;
  }
  final route = MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => NowPlayingScreen(showLyrics: lyrics));
  _nowPlaying = route;
  Navigator.of(context, rootNavigator: true).push(route).whenComplete(() {
    if (identical(_nowPlaying, route)) _nowPlaying = null;
  });
}

/// Closes the full player that holds [context].
void closeNowPlaying(BuildContext context) {
  final route = _nowPlaying;
  if (route != null && route.isActive && ModalRoute.of(context) == route) {
    final navigator = route.navigator!;
    route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
  } else {
    desktopNowPlaying.value = false;
  }
}

/// The cover of the player bar: opens the full player, or closes it when
/// it is already open.
void toggleNowPlaying(BuildContext context) {
  final route = _nowPlaying;
  if (route != null && route.isActive) {
    final navigator = route.navigator!;
    route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
  } else if (desktopNowPlaying.value) {
    desktopNowPlaying.value = false;
  } else {
    openNowPlaying(context);
  }
}

void openSettings(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));

/// The bell: a page of the home tab on desktop, the whole screen on
/// mobile (with the shell's scope, so that its rows can open pages).
void openNotifications(BuildContext context) {
  final shell = ShellScope.of(context);
  if (MediaQuery.sizeOf(context).width >= desktopWidth) {
    shell?.open(homeTab, const NotificationsScreen());
    return;
  }
  Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute(
      builder: (_) => shell == null
          ? const NotificationsScreen()
          : ShellScope(
              open: shell.open,
              select: shell.select,
              setBackHandler: shell.setBackHandler,
              child: const NotificationsScreen(),
            ),
    ),
  );
}

/// The playlist tree from its root, with the create/rename/move/reorder tools.
void openFolderRoot(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlaylistsScreen()));
