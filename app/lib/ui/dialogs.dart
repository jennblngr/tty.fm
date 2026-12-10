import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../state/library.dart';
import 'widgets/async_view.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets/cover.dart';
import 'widgets/tty.dart';

/// Asks for a single line of text (names). Returns null if cancelled.
Future<String?> promptText(BuildContext context, {required String title, String initial = '', String action = 'OK'}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(action)),
      ],
    ),
  ).then((v) => v == null || v.isEmpty ? null : v);
}

Future<bool> confirm(BuildContext context, String title, String message, {String action = 'Supprimer'}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

/// Result of the folder picker: [folderId] null means the root.
class FolderChoice {
  const FolderChoice(this.folderId);
  final int? folderId;
}

/// Lets the user pick a destination folder. Folders in [exclude] (a folder
/// and its descendants when moving a folder) are not selectable.
Future<FolderChoice?> pickFolder(BuildContext context, PlaylistTree tree, {Set<int> exclude = const {}}) {
  return showDialog<FolderChoice>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Déplacer vers…'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, const FolderChoice(null)),
          child: const ListTile(leading: Icon(Icons.home_outlined), title: Text('Racine')),
        ),
        for (final (f, depth) in tree.flatten())
          SimpleDialogOption(
            onPressed: exclude.contains(f.id) ? null : () => Navigator.pop(ctx, FolderChoice(f.id)),
            child: Padding(
              padding: EdgeInsets.only(left: 16.0 * (depth + 1)),
              child: ListTile(
                enabled: !exclude.contains(f.id),
                leading: const Icon(Icons.folder_outlined),
                title: Text(f.name),
              ),
            ),
          ),
      ],
    ),
  );
}

/// "+ playlist" (01, 02, D1, D2): the playlists, filtered by a search
/// field, with a ✓ on those that already hold the track and "+ nouvelle
/// playlist" last. Adds [tracks] to the chosen one. Phone: panel from the
/// bottom with the track on top. Desktop: 280 px menu next to [context]'s
/// widget: above it in the lower half of the window (player bar), under it
/// otherwise, or [beside] it as a submenu of a popup menu entry. Completes
/// when the panel or menu is closed: true if a playlist was picked.
Future<bool> addToPlaylist(BuildContext context, WidgetRef ref, List<Track> tracks, {bool beside = false}) async {
  if (tracks.isEmpty) return false;
  final c = Tty.of(context);
  final screen = MediaQuery.sizeOf(context);
  if (screen.width >= desktopWidth) {
    final box = context.findRenderObject()! as RenderBox;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final above = rect.center.dy > screen.height / 2;
    final double left;
    if (beside) {
      // Right of the entry, or left of it when the window is too narrow.
      left = rect.right + 4 + 280 <= screen.width - 8 ? rect.right + 4 : (rect.left - 284).clamp(8.0, screen.width);
    } else {
      left = rect.left.clamp(8.0, screen.width - 288.0);
    }
    // Beside an entry, the search field lines up with it: from its top, or
    // up to its bottom in the lower half.
    final double? top = above ? null : (beside ? rect.top - 4 : rect.bottom + 8);
    final double? bottom = !above ? null : (beside ? screen.height - rect.bottom - 4 : screen.height - rect.top + 12);
    final picked = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Fermer le menu',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 120),
      transitionBuilder: (_, a, _, child) => FadeTransition(
        opacity: a,
        child: AnimatedBuilder(
          animation: a,
          builder: (_, child) => Transform.translate(offset: Offset(0, (above ? 4 : -4) * (1 - a.value)), child: child),
          child: child,
        ),
      ),
      pageBuilder: (menu, _, _) => Stack(
        children: [
          Positioned(
            left: left,
            width: 280,
            top: top,
            bottom: bottom,
            // Ink (hover) is painted on the Material: it must sit above the
            // menu's opaque background, not under it.
            child: Container(
              decoration: BoxDecoration(
                color: c.surface,
                border: Border.all(color: c.border),
                borderRadius: BorderRadius.circular(8),
                boxShadow: const [BoxShadow(color: Color(0x66000000), offset: Offset(0, 12), blurRadius: 32)],
              ),
              child: Material(
                type: MaterialType.transparency,
                child: _AddToPlaylistSheet(tracks, host: context, compact: true),
              ),
            ),
          ),
        ],
      ),
    );
    return picked ?? false;
  }
  final picked = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: c.surface,
    barrierColor: const Color(0xB811111B), // rgba(17, 17, 27, 0.72)
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (sheet) => _AddToPlaylistSheet(tracks, host: context),
  );
  return picked ?? false;
}

/// "Ajouter à une playlist…" in a popup menu ([PopupMenuButton]). Desktop:
/// the menu stays open and the playlists open beside the entry; picking one
/// closes both. Phone: the menu closes, then the panel opens from [host].
class PlaylistMenuItem extends PopupMenuItem<VoidCallback> {
  const PlaylistMenuItem({
    super.key,
    required this.host,
    required this.widgetRef,
    required this.tracks,
    required super.child,
  });

  /// Context of the widget that owns the menu, mounted after it closes.
  final BuildContext host;
  final WidgetRef widgetRef;
  final List<Track> tracks;

  @override
  PopupMenuItemState<VoidCallback, PlaylistMenuItem> createState() => _PlaylistMenuItemState();
}

class _PlaylistMenuItemState extends PopupMenuItemState<VoidCallback, PlaylistMenuItem> {
  @override
  Future<void> handleTap() async {
    if (MediaQuery.sizeOf(context).width < desktopWidth) {
      Navigator.pop(context);
      await addToPlaylist(widget.host, widget.widgetRef, widget.tracks);
      return;
    }
    final picked = await addToPlaylist(context, widget.widgetRef, widget.tracks, beside: true);
    if (picked && mounted) Navigator.pop(context);
  }
}

class _AddToPlaylistSheet extends ConsumerStatefulWidget {
  const _AddToPlaylistSheet(this.tracks, {required this.host, this.compact = false});
  final List<Track> tracks;

  /// Desktop menu (D2): no handle nor header, 8 px rows, a shorter list.
  final bool compact;

  /// Context of the screen that opened the panel, still mounted once the
  /// panel is closed: the toasts go there.
  final BuildContext host;

  @override
  ConsumerState<_AddToPlaylistSheet> createState() => _AddToPlaylistSheetState();
}

class _AddToPlaylistSheetState extends ConsumerState<_AddToPlaylistSheet> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<int> get _ids => [for (final t in widget.tracks) t.id];
  Track? get _single => widget.tracks.length == 1 ? widget.tracks.first : null;

  bool _matches(String text) {
    final q = _query.text.trim().toLowerCase();
    return q.isEmpty || text.toLowerCase().contains(q);
  }

  Future<void> _add(Playlist p, {required bool held}) async {
    Navigator.pop(context, true);
    final host = widget.host;
    if (held) {
      toast(host, 'Déjà dans « ${p.name} »');
      return;
    }
    await guard(host, () => ref.read(playlistActionsProvider).addTracks(p.id, _ids), success: 'Ajouté à « ${p.name} »');
  }

  Future<void> _like({required bool liked}) async {
    final track = _single!;
    Navigator.pop(context, true);
    final host = widget.host;
    if (liked) {
      toast(host, 'Déjà dans « titres likés »');
      return;
    }
    await guard(
      host,
      () => ref.read(favoritesProvider.notifier).toggle('tracks', track.id),
      success: 'Ajouté aux titres likés',
    );
  }

  Future<void> _create() async {
    final host = widget.host;
    final name = await promptText(context, title: 'Nouvelle playlist', initial: _query.text.trim(), action: 'Créer');
    if (name == null || !mounted) return;
    Navigator.pop(context, true);
    if (!host.mounted) return;
    await guard(
      host,
      () => ref.read(playlistActionsProvider).createPlaylist(name, null, _ids),
      success: 'Ajouté à « $name »',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Tty.of(context);
    final media = MediaQuery.of(context);
    final single = _single;
    final tree = ref.watch(playlistTreeProvider);
    final held = single == null ? const <int>{} : ref.watch(trackPlaylistsProvider(single.id)).value ?? const <int>{};
    final liked =
        single != null && ref.watch(favoritesProvider.select((f) => f.value?['tracks']?.contains(single.id) ?? false));
    const style = TextStyle(fontSize: 13, height: 1.5);
    final compact = widget.compact;
    // Phone rows span the panel's 16 px padding; desktop rows carry their
    // own 16 px so the hover fills the menu's width (D2).
    final rowPadding = compact
        ? const EdgeInsets.symmetric(horizontal: 16, vertical: 8)
        : const EdgeInsets.symmetric(vertical: 12);

    Widget row(String label, Color color, {String? path, required bool tick, required VoidCallback onTap}) => InkWell(
      onTap: onTap,
      hoverColor: c.border,
      splashFactory: compact ? NoSplash.splashFactory : null,
      child: Padding(
        padding: rowPadding,
        child: Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: label,
                      style: TextStyle(color: color),
                    ),
                    if (path != null)
                      TextSpan(
                        text: '  // $path',
                        style: TextStyle(color: c.muted),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
            if (tick) Text('✓', style: style.copyWith(color: c.muted)),
          ],
        ),
      ),
    );

    final first = widget.tracks.first;
    final header = Container(
      padding: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          CoverImage(first.coverId, size: 40, radius: 4, label: first.artist, seed: first.albumId),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: r'$ ',
                        style: TextStyle(color: c.green),
                      ),
                      const TextSpan(text: 'ajouter à une playlist'),
                    ],
                  ),
                  style: style.copyWith(fontWeight: FontWeight.w700),
                ),
                Comment(
                  single == null
                      ? '${widget.tracks.length} titres'
                      : '${single.title.toLowerCase()} · ${single.artist.toLowerCase()}',
                  maxLines: 1,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final field = Padding(
      padding: compact ? const EdgeInsets.fromLTRB(12, 8, 12, 4) : const EdgeInsets.only(top: 12, bottom: 4),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
        decoration: BoxDecoration(color: c.base, borderRadius: BorderRadius.circular(6)),
        child: Row(
          children: [
            Text('>', style: TextStyle(color: c.green)),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _query,
                onChanged: (_) => setState(() {}),
                autofocus: compact,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'chercher une playlist…',
                  filled: false,
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: compact ? 8 : 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final list = AsyncView(
      tree,
      builder: (tree) {
        final rows = <Widget>[
          if (single != null && _matches('titres likés'))
            row(
              '♥ titres likés',
              c.red,
              tick: liked,
              onTap: () => _like(liked: liked),
            ),
          for (final p in tree.playlists)
            if (_matches(p.name))
              row(
                '▸ ${p.name}',
                c.accentFor(p.id),
                tick: held.contains(p.id),
                onTap: () => _add(p, held: held.contains(p.id)),
              ),
          for (final (f, _) in tree.flatten())
            for (final p in f.playlists)
              if (_matches(p.name) || _matches(_folderPath(tree, f)))
                row(
                  '▸ ${p.name}',
                  c.accentFor(p.id),
                  path: _folderPath(tree, f),
                  tick: held.contains(p.id),
                  onTap: () => _add(p, held: held.contains(p.id)),
                ),
        ];
        if (rows.isEmpty) {
          return Padding(
            padding: rowPadding,
            child: Comment(_query.text.trim().isEmpty ? 'aucune playlist' : 'aucune playlist trouvée'),
          );
        }
        return ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: rows);
      },
    );

    final create = InkWell(
      onTap: _create,
      hoverColor: c.border,
      splashFactory: compact ? NoSplash.splashFactory : null,
      child: Padding(
        padding: compact ? rowPadding : const EdgeInsets.only(top: 12),
        child: Text('+ nouvelle playlist', style: style.copyWith(color: c.green)),
      ),
    );

    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field,
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: (media.size.height * 0.5).clamp(160.0, 360.0)),
              child: list,
            ),
            Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 4), color: c.border),
            create,
          ],
        ),
      );
    }

    final bottom = media.viewPadding.bottom;
    return Padding(
      // Above the keyboard while searching; 32 px at the bottom otherwise.
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: (media.size.height - media.viewInsets.bottom) * 0.85),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, bottom > 32 ? bottom : 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 32,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(color: c.empty, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              header,
              field,
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.border)),
                  ),
                  child: list,
                ),
              ),
              create,
            ],
          ),
        ),
      ),
    );
  }
}

String _folderPath(PlaylistTree tree, Folder f) {
  final parts = <String>[f.name];
  var parent = tree.folder(f.parentId);
  while (parent != null) {
    parts.insert(0, parent.name);
    parent = tree.folder(parent.parentId);
  }
  return parts.join(' › ');
}
