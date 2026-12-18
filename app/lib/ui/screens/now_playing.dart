import 'dart:io';

import 'package:flutter/gestures.dart';

import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network.dart';
import '../../core/settings.dart';
import '../../data/models.dart';
import '../../playback/audio_engine.dart';
import '../../state/library.dart';
import '../../state/playback.dart';
import '../../state/search.dart';
import '../dialogs.dart';
import '../format.dart';
import '../nav.dart';
import '../shell.dart';
import '../theme.dart';
import '../widgets/async_view.dart';
import '../widgets/cover.dart';
import '../widgets/lyrics_view.dart';
import '../widgets/mini_player.dart';
import '../widgets/player_menu.dart';
import '../widgets/radio.dart';
import '../widgets/tty.dart';
import 'devices.dart';

/// The phone's full player (02): the [PlayerColumn] on a page of its own.
/// On desktop the player is the shell's right-hand panel instead.
class NowPlayingScreen extends ConsumerWidget {
  const NowPlayingScreen({super.key, this.showLyrics = false});

  /// Opened from a "[paroles]" link: lyrics come first.
  final bool showLyrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(currentTrackProvider);
    return Scaffold(
      body: SafeArea(
        child: track == null
            ? Column(
                children: [
                  Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), child: const _Header()),
                  const Expanded(child: Center(child: Comment('rien en lecture'))),
                ],
              )
            : PlayerColumn(track, showLyrics: showLyrics, padding: const EdgeInsets.fromLTRB(16, 16, 16, 32)),
      ),
    );
  }
}

/// "$ play --now" (02, D1): mauve and bold, at the body size.
class PlayerTitle extends StatelessWidget {
  const PlayerTitle({super.key});

  @override
  Widget build(BuildContext context) => Text(
    '\$ play --now',
    style: TextStyle(color: Tty.of(context).mauve, fontWeight: FontWeight.w700),
  );
}

/// The player's head, on the phone and in the desktop panel, laid out as
/// the other pages' [TtyPrompt]: "$ play --now" on a row as tall as an
/// icon button, [trailing] ([···]) on its right, then the
/// "// depuis la playlist « x »" comment under it, at the body size. No
/// "[fermer]": the phone's player closes with "back".
class _Header extends StatelessWidget {
  const _Header({this.trailing});
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= desktopWidth;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: wide ? 36 : 40),
          child: Row(
            children: [
              const Expanded(child: PlayerTitle()),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            ],
          ),
        ),
        SizedBox(height: promptCommentGap(context)),
        const _ContextLine(),
      ],
    );
  }
}

/// The player of the phone (02), also the desktop "$ play --now" panel on
/// the right of the shell (D1): header, art and track, progress,
/// transport, quality, buttons, lyrics, analysis, sound and queue.
/// [panel]: in the desktop panel, with the volume under the buttons.
class PlayerColumn extends StatelessWidget {
  const PlayerColumn(this.track, {super.key, this.showLyrics = false, this.panel = false, required this.padding});
  final Track track;

  /// Lyrics first, before the art.
  final bool showLyrics;
  final bool panel;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final lyrics = _LyricsPanel(track, height: 260);
    return ListView(
      padding: padding,
      children: [
        _Header(trailing: PlayerMenuButton(track)),
        const SizedBox(height: 16),
        if (showLyrics) ...[lyrics, const SizedBox(height: 20)],
        _TrackBlock(track, hero: !panel),
        // As much space above and under the progress bar as under the art.
        const SizedBox(height: 16),
        const SeekRow(),
        const SizedBox(height: 16),
        const _Transport(),
        const SizedBox(height: 16),
        _ActionButtons(track),
        if (panel) ...[const SizedBox(height: 12), const _VolumeLine()],
        if (!showLyrics) ...[const SizedBox(height: 24), lyrics],
        const SizedBox(height: 24),
        _FileFacts(track),
        const SizedBox(height: 24),
        const _SoundSection(),
        const SizedBox(height: 24),
        const _QueueSection(compact: true),
      ],
    );
  }
}

/// "vol [▮▮▮▮▮▮▮▮▮▮▮▮▮▮▮▯▯▯▯▯] 75%" of the desktop panel (D1): 20 cells
/// across the whole width, the value on the right. Click or drag along the
/// cells to set it. Phones have their own buttons.
class _VolumeLine extends ConsumerWidget {
  const _VolumeLine();

  static const _cells = 20;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Tty.of(context);
    final volume = ref.watch(playbackStateProvider.select((s) => s.volume)).clamp(0.0, 1.0);
    final pc = ref.read(playbackControllerProvider);
    final on = (volume * _cells).round();
    final pct = (volume * 100).round();
    final height = MediaQuery.textScalerOf(context).scale(12) * 0.75;
    return DefaultTextStyle.merge(
      style: TextStyle(color: c.muted, fontSize: 12),
      child: Row(
        children: [
          const Text('vol ['),
          const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              slider: true,
              label: 'Volume',
              value: '$pct %',
              increasedValue: '${(pct + 5).clamp(0, 100)} %',
              decreasedValue: '${(pct - 5).clamp(0, 100)} %',
              onIncrease: () => pc.setVolume((volume + 0.05).clamp(0.0, 1.0)),
              onDecrease: () => pc.setVolume((volume - 0.05).clamp(0.0, 1.0)),
              child: LayoutBuilder(
                builder: (context, box) {
                  void set(Offset local) => pc.setVolume((local.dx / box.maxWidth).clamp(0.0, 1.0));
                  return MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) => set(d.localPosition),
                      onHorizontalDragUpdate: (d) => set(d.localPosition),
                      child: Padding(
                        // A taller target than the cells alone.
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: SizedBox(
                          height: height,
                          child: Row(
                            // Empty boxes take the least height they may.
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < _cells; i++) ...[
                                if (i > 0) const SizedBox(width: 2),
                                Expanded(child: ColoredBox(color: i < on ? c.green : c.empty)),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(width: 6),
          const Text(']'),
          const SizedBox(width: 6),
          // Monospace: "100%" is as wide as " 75%", the value stays put.
          Text('$pct%'.padLeft(4)),
        ],
      ),
    );
  }
}

/// "// depuis la playlist « x »".
class _ContextLine extends ConsumerWidget {
  const _ContextLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(playbackStateProvider);
    final tree = ref.watch(playlistTreeProvider).value;
    final t = st.current;
    final text = switch (st.contextKind) {
      'album' => "depuis l'album « ${t?.album.toLowerCase()} »",
      'playlist' =>
        'depuis la playlist « ${tree?.allPlaylists.where((p) => p.id == st.contextId).firstOrNull?.name ?? '…'} »',
      'favorites' => 'depuis tes titres likés',
      'search' => 'depuis la recherche',
      'artist' => "depuis l'artiste « ${t?.artist.toLowerCase()} »",
      'history' => 'depuis ton historique',
      'library' => 'depuis la bibliothèque',
      _ => null,
    };
    return text == null ? const SizedBox() : Comment(text);
  }
}

/// Art, title, "// artist · album · year", genre chips (from the audio
/// analysis, else the tag), bpm and like.
class _TrackBlock extends ConsumerWidget {
  const _TrackBlock(this.track, {required this.hero});
  final Track track;

  /// The cover flies from the mini player's (phone).
  final bool hero;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Tty.of(context);
    final fav = ref.watch(favoritesProvider.select((f) => f.value?['tracks']?.contains(track.id) ?? false));
    final a = ref.watch(analysisProvider(track.id)).value?.analysis;
    final genres = a != null && a.error == null ? a.genres : const <(String, double)>[];
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.maxWidth.clamp(120.0, 520.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            hero
                ? Hero(
                    tag: 'now-cover',
                    child: TrackArt(track, size: size),
                  )
                : TrackArt(track, size: size),
            const SizedBox(height: 16),
            SizedBox(
              width: size,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title.toLowerCase(),
                          style: TextStyle(
                            color: trackColor(context, track),
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        _TrackLinks(track),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final (i, name) in genreChips(track.genre, genres).indexed)
                              GenreChip(name, i == 0 ? c.mauve : c.pink),
                            if (track.bpm != null)
                              Text('${track.bpm!.round()} bpm', style: TextStyle(color: c.peach, fontSize: 12)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: fav ? 'Retirer des titres likés' : 'Ajouter aux titres likés',
                    onPressed: () =>
                        guard(context, () => ref.read(favoritesProvider.notifier).toggle('tracks', track.id)),
                    icon: HeartIcon(fav, size: 24),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// "// artist · album « name » · year", at the body size: the artist
/// opens the artist's page, the album's name the album's. On the phone the
/// page opens over the player, which "back" comes back to. Plain text spans
/// (not widget spans, which would scale the text twice).
class _TrackLinks extends StatefulWidget {
  const _TrackLinks(this.track);
  final Track track;

  @override
  State<_TrackLinks> createState() => _TrackLinksState();
}

class _TrackLinksState extends State<_TrackLinks> {
  late final _artist = TapGestureRecognizer()..onTap = () => openArtist(context, widget.track.artistId);
  late final _album = TapGestureRecognizer()..onTap = () => openAlbum(context, widget.track.albumId);

  @override
  void dispose() {
    _artist.dispose();
    _album.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.track;
    return Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: '// '),
          TextSpan(text: t.artist.toLowerCase(), recognizer: _artist, mouseCursor: SystemMouseCursors.click),
          const TextSpan(text: ' · album « '),
          TextSpan(text: t.album.toLowerCase(), recognizer: _album, mouseCursor: SystemMouseCursors.click),
          TextSpan(text: ' »${t.year != null ? ' · ${t.year}' : ''}'),
        ],
      ),
      style: TextStyle(color: Tty.of(context).muted),
    );
  }
}

/// "⌁ cet appareil" (devices) and "+ playlist" buttons.
class _ActionButtons extends ConsumerWidget {
  const _ActionButtons(this.track);
  final Track track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Tty.of(context);
    final phone = Platform.isAndroid || Platform.isIOS;
    // onTap gets the button's own context: the desktop playlist menu opens
    // next to it.
    // 10 px above and under the text on the phone. On desktop the whole
    // button is at [controlScale] (the text keeps its own scale), so that
    // it is as tall on screen as on the phone.
    final k = controlScale(context);
    final line = MediaQuery.textScalerOf(context).scale(13) * 1.5;
    final verticalPad = k == 1 ? 10.0 : ((line + 20) * k - line) / 2;
    Widget button(String label, Color color, void Function(BuildContext) onTap) => Expanded(
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(6),
        child: Builder(
          builder: (button) => InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => onTap(button),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: verticalPad),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(color: color),
              ),
            ),
          ),
        ),
      ),
    );
    return Row(
      children: [
        button(phone ? '⌁ ce tél.' : '⌁ cet ordi', c.green, (_) => showDevicesSheet(context)),
        const SizedBox(width: 8),
        button('+ playlist', c.text, (button) => addToPlaylist(button, ref, [track])),
      ],
    );
  }
}

/// Transport: shuffle, previous, play, next, repeat. On desktop at the
/// [controlScale] of the phone's sizes, and without the tooltips on hover.
class _Transport extends ConsumerWidget {
  const _Transport();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Tty.of(context);
    final st = ref.watch(playbackStateProvider);
    final pc = ref.read(playbackControllerProvider);
    final desktop = MediaQuery.sizeOf(context).width >= desktopWidth;
    final k = controlScale(context);
    Widget button(String label, IconData icon, double size, VoidCallback? onPressed, {Color? color}) => Semantics(
      label: desktop ? label : null,
      child: IconButton(
        tooltip: desktop ? null : label,
        iconSize: size * k,
        icon: Icon(icon, color: color),
        onPressed: onPressed,
      ),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        button('Aléatoire', Icons.shuffle, 20, () => pc.setShuffle(!st.shuffle), color: st.shuffle ? c.green : c.muted),
        button('Précédent', Icons.skip_previous, 30, pc.previous),
        PlayPill(playing: st.playing, onTap: pc.togglePlay, size: 60 * k, tooltip: !desktop),
        button('Suivant', Icons.skip_next, 30, st.hasNext ? pc.next : null),
        button(
          'Répétition',
          st.repeat == RepeatMode.one ? Icons.repeat_one : Icons.repeat,
          20,
          pc.cycleRepeat,
          color: st.repeat == RepeatMode.off ? c.muted : c.green,
        ),
      ],
    );
  }
}

class _LyricsPanel extends StatelessWidget {
  const _LyricsPanel(this.track, {required this.height});
  final Track track;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = Tty.of(context);
    return TtyPanel(
      color: c.tint(c.mauve),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '\$ paroles',
            style: TextStyle(color: c.mauve, fontWeight: FontWeight.w700),
          ),
          SizedBox(height: height, child: LyricsView(track)),
        ],
      ),
    );
  }
}

/// "\$ analyse --piste": tags, file and audio analysis, then a track that
/// chains well after this one. Before the analysis: "\$ stat --piste".
/// "[détails]" unfolds the rest of the analysis.
class _FileFacts extends ConsumerStatefulWidget {
  const _FileFacts(this.track);
  final Track track;

  @override
  ConsumerState<_FileFacts> createState() => _FileFactsState();
}

class _FileFactsState extends ConsumerState<_FileFacts> {
  var _details = false;

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final c = Tty.of(context);
    final wide = MediaQuery.sizeOf(context).width >= desktopWidth;
    final result = ref.watch(analysisProvider(track.id)).value;
    final a = result?.analysis;
    final analysed = a != null && a.error == null;
    final next = result?.compatible.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TtySection(
          analysed ? 'analyse --piste' : 'stat --piste',
          glyph: '∿',
          color: c.peach,
          comment: switch (a) {
            null => 'analyse audio en attente',
            TrackAnalysis(error: != null) => 'analyse impossible pour ce fichier',
            TrackAnalysis(stale: true) => 'calculé à partir du fichier audio · fichier modifié, à refaire',
            _ => 'calculé à partir du fichier audio',
          },
          trailing: analysed
              ? TtyLink(
                  _details ? 'moins' : 'détails',
                  active: _details,
                  onTap: () => setState(() => _details = !_details),
                )
              : null,
        ),
        const SizedBox(height: 6),
        TrackFacts(track, details: _details, acoustic: wide),
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            children: [
              SizedBox(
                width: 90,
                child: Text('durée', style: TextStyle(color: c.muted)),
              ),
              Text(formatDuration(track.duration)),
            ],
          ),
        ),
        if (next != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Comment.rich([
              const TextSpan(text: 'enchaînement compatible : '),
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: InkWell(
                  onTap: () {
                    ref.read(playbackControllerProvider).playNext([next]);
                    toast(context, 'Lira ensuite');
                  },
                  // Already scaled with the line: a widget span's text would be
                  // scaled twice.
                  child: Text(
                    next.title.toLowerCase(),
                    style: TextStyle(color: c.text),
                    textScaler: TextScaler.noScaling,
                  ),
                ),
              ),
              TextSpan(text: ' (${[if (next.bpm != null) '${next.bpm!.round()} bpm', ?next.camelot].join(', ')})'),
            ]),
          ),
      ],
    );
  }
}

/// "⚙ son": stream quality for the current network, sleep timer.
class _SoundSection extends ConsumerWidget {
  const _SoundSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Tty.of(context);
    final s = ref.watch(settingsProvider);
    final link = ref.watch(routeProvider.select((r) => r.link));
    final current = ref.watch(streamQualityProvider);
    final sleep = ref.watch(sleepTimerProvider);
    final timer = ref.read(sleepTimerProvider.notifier);

    Settings apply(StreamQuality q) => switch (link) {
      LinkType.local => s.copyWith(qualityLocal: q),
      LinkType.remoteWifi => s.copyWith(qualityRemoteWifi: q),
      LinkType.cellular => s.copyWith(qualityCellular: q),
    };
    String short(StreamQuality q) => q == StreamQuality.original ? 'orig' : '${q.bitrate}';
    final left = sleep?.endsAt?.difference(DateTime.now());

    Widget line(String label, List<Widget> options) => Row(
      children: [
        Expanded(child: Text(label)),
        Wrap(children: options),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '⚙ ',
                style: TextStyle(color: c.green),
              ),
              const TextSpan(text: 'son'),
            ],
          ),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        line('qualité', [
          for (final q in StreamQuality.values)
            TtyLink(
              short(q),
              active: q == current,
              tooltip: q.label,
              onTap: () => ref.read(settingsProvider.notifier).update(apply(q)),
            ),
        ]),
        line('minuteur', [
          TtyLink('off', active: sleep == null, onTap: timer.off),
          for (final m in const [15, 30, 60])
            TtyLink(
              '$m',
              active: sleep?.endsAt != null && left != null && (left.inMinutes - m).abs() < 1,
              onTap: () => timer.after(Duration(minutes: m)),
            ),
          TtyLink('fin', active: sleep?.endOfTrack ?? false, onTap: timer.atEndOfTrack),
        ]),
        if (sleep?.endsAt != null) Comment('pause à ${TimeOfDay.fromDateTime(sleep!.endsAt!).format(context)}'),
        if (sleep?.endOfTrack ?? false) const Comment('pause à la fin du titre'),
      ],
    );
  }
}

/// "≡ file d'attente": what comes next. Compact (phone): the next tracks,
/// tap to jump, with a link to the full reorderable queue.
class _QueueSection extends ConsumerWidget {
  const _QueueSection({required this.compact});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Tty.of(context);
    final st = ref.watch(playbackStateProvider);
    final remainingMs = [for (var i = st.index + 1; i < st.queue.length; i++) st.queue[i].track.durationMs]
        .fold<int>(0, (a, b) => a + b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: "≡ file d'attente",
                      style: TextStyle(color: c.mauve, fontWeight: FontWeight.w700),
                    ),
                    TextSpan(
                      text: ' [${st.queue.length}] · ${formatDuration(Duration(milliseconds: remainingMs))}',
                      style: TextStyle(color: c.muted),
                    ),
                  ],
                ),
              ),
            ),
            TtyLink(
              'réorganiser',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text("file d'attente")),
                    body: const QueueView(),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (compact) ...[
          for (var i = st.index; i < st.queue.length && i < st.index + 12; i++) _QueueRow(i),
          if (st.queue.length <= st.index + 12) const Padding(padding: EdgeInsets.only(top: 6), child: QueueTail()),
        ] else
          SizedBox(height: 420, child: const QueueView()),
      ],
    );
  }
}

class _QueueRow extends ConsumerWidget {
  const _QueueRow(this.i);
  final int i;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Tty.of(context);
    final st = ref.watch(playbackStateProvider);
    final item = st.queue[i];
    final current = i == st.index;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: current ? c.border : Colors.transparent)),
      ),
      child: TtyRow(
        dense: true,
        leading: SizedBox(
          width: 24,
          child: Text(
            current ? '▶' : (i - st.index + 1).toString().padLeft(2, '0'),
            style: TextStyle(color: current ? c.green : c.muted),
          ),
        ),
        title: item.track.title.toLowerCase(),
        titleColor: current ? c.green : null,
        subtitle:
            '${item.track.artist.toLowerCase()} · ${current ? 'en cours' : formatDuration(item.track.duration)}'
            '${current ? '' : queueSourceSuffix(item)}',
        onTap: () => ref.read(playbackControllerProvider).jumpTo(i),
        trailing: current
            ? null
            : IconButton(
                tooltip: 'Retirer',
                icon: Text('×', style: TextStyle(color: c.muted)),
                onPressed: () => ref.read(playbackControllerProvider).removeAt(i),
              ),
      ),
    );
  }
}

/// The play queue: tap to jump, drag to reorder, swipe to remove.
class QueueView extends ConsumerWidget {
  const QueueView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(playbackStateProvider);
    final pc = ref.read(playbackControllerProvider);
    final c = Tty.of(context);
    if (st.queue.isEmpty) return const Center(child: Comment('la file est vide'));
    return ReorderableListView.builder(
      footer: const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 16), child: QueueTail()),
      buildDefaultDragHandles: false,
      itemCount: st.queue.length,
      onReorderItem: pc.move,
      itemBuilder: (context, i) {
        final item = st.queue[i];
        final current = i == st.index;
        return Dismissible(
          key: ValueKey(item.uid),
          direction: current ? DismissDirection.none : DismissDirection.endToStart,
          background: Container(
            color: c.tint(c.red),
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 16),
            child: Text('× retirer', style: TextStyle(color: c.red)),
          ),
          onDismissed: (_) => pc.removeAt(i),
          child: Material(
            type: MaterialType.transparency,
            child: TtyRow(
              dense: true,
              leading: CoverImage(item.track.coverId, size: 36, label: item.track.artist, seed: item.track.albumId),
              title: item.track.title.toLowerCase(),
              titleColor: current ? c.green : null,
              bold: current,
              subtitle:
                  [
                    item.track.artist.toLowerCase(),
                    if (item.track.bpm != null) '${item.track.bpm!.round()} bpm',
                  ].join(' · ') +
                  queueSourceSuffix(item),
              onTap: () => pc.jumpTo(i),
              trailing: ReorderableDragStartListener(
                index: i,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text('⠿', style: TextStyle(color: c.muted)),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The genre chips under the title: the file's genre tag first (the
/// user's own data, more reliable than the model on the edge cases), then
/// the style the analysis heard ("dance-pop"); without a tag, the genre
/// and style of the analysis. A tag listing several genres ("Pop;Films")
/// gives its first one.
List<String> genreChips(String? tag, List<(String, double)> analysed) {
  final main = tag?.split(';').first.split(' / ').first.trim().toLowerCase() ?? '';
  if (main.isEmpty) return [for (final (name, _) in analysed.take(2)) name.toLowerCase()];
  final style = analysed.length > 1 ? analysed[1].$1.toLowerCase() : null;
  return [main, if (style != null && style != main) style];
}

/// "[électro ▮▮▮▮]": a genre from the tag or the audio analysis, with a small graph
/// that only decorates (02, D2). The graph is fixed by the name.
class GenreChip extends StatelessWidget {
  const GenreChip(this.name, this.color, {super.key});
  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final seed = name.codeUnits.fold<int>(7, (h, u) => (h * 31 + u) & 0x7fffffff);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '[${name.toLowerCase()} '),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: MiniGraph(sparkline(seed, length: 4), color: color, fontSize: 12),
          ),
          const TextSpan(text: ']'),
        ],
      ),
      style: TextStyle(color: color, fontSize: 12),
    );
  }
}
