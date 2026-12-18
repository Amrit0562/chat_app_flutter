import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:video_player/video_player.dart';

import 'chat_models.dart';
import 'chat_palette.dart';

const _readMoreAfter = 700;
const _waveHeights = <double>[
  6, 11, 16, 8, 18, 12, 15, 7, 17, 10, 14, 9, 18, 8, 13, 11, //
];

/// The day label above the first message of each day.
class DayChip extends StatelessWidget {
  const DayChip({super.key, required this.label, required this.palette});

  final String label;
  final ChatPalette palette;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.fromLTRB(0, 10, 0, 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: palette.background,
          borderRadius: BorderRadius.circular(8),
          boxShadow: palette.bubbleShadow,
        ),
        child: Text(
          label,
          style: TextStyle(color: palette.muted, fontSize: 12),
        ),
      ),
    );
  }
}

/// Sent or Seen under the latest message when it is the user's own.
class ReceiptLine extends StatelessWidget {
  const ReceiptLine({super.key, required this.message, required this.palette});

  final Message message;
  final ChatPalette palette;

  @override
  Widget build(BuildContext context) {
    final seen = message.readAt != null;
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 2),
        child: Text(
          receiptText(message),
          style: TextStyle(
            color: seen ? palette.seen : palette.muted,
            fontSize: 11,
            height: 1.3,
          ),
        ),
      ),
    );
  }
}

/// One message, laid out like a bubble in the web chat panel.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.palette,
    required this.maxWidth,
    required this.quoteName,
    required this.onMenu,
    required this.onQuoteTap,
    required this.onOpenImage,
    required this.onOpenFile,
    this.flashing = false,
  });

  final Message message;
  final ChatPalette palette;
  final double maxWidth;
  final String quoteName;
  final bool flashing;
  final void Function(Rect anchor) onMenu;
  final ValueChanged<int> onQuoteTap;
  final void Function(String url, String name) onOpenImage;
  final ValueChanged<String> onOpenFile;

  @override
  Widget build(BuildContext context) {
    final mine = message.isMine;
    final attached = message.file;
    final media = attached != null;
    final caption = message.caption;
    final written = media ? caption : message.text;
    final reply = message.replyTo;

    final children = <Widget>[
      if (message.forwarded) _ForwardedLabel(palette: palette, media: media),
      if (reply != null)
        _QuoteBlock(
          name: quoteName,
          text: reply.text.isEmpty ? 'Message' : reply.text,
          palette: palette,
          onTap: () => onQuoteTap(reply.id),
        ),
      if (attached != null)
        _mediaBlock(attached, caption.isNotEmpty ? caption : 'Photo'),
      if (written.isNotEmpty)
        Padding(
          padding: media
              ? const EdgeInsets.fromLTRB(6, 4, 6, 0)
              : EdgeInsets.zero,
          child: _TextBody(
            text: written,
            color: mine ? palette.mineText : palette.text,
            linkColor: palette.seen,
          ),
        ),
      Padding(
        padding: media
            ? const EdgeInsets.fromLTRB(4, 2, 4, 0)
            : const EdgeInsets.only(top: 1, right: 0),
        child: Transform.translate(
          offset: media ? Offset.zero : const Offset(22, 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (message.editedAt != null) ...[
                Text(
                  'Edited',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 11,
                    fontStyle: FontStyle.italic,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                sentTime(message.sentAt),
                style: TextStyle(color: palette.muted, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    ];

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Builder(
        builder: (context) {
          void openMenu() {
            final box = context.findRenderObject() as RenderBox?;
            if (box == null || !box.hasSize) return;
            final origin = box.localToGlobal(Offset.zero);
            onMenu(origin & box.size);
          }

          return GestureDetector(
            onLongPress: openMenu,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              constraints: BoxConstraints(
                minWidth: 72,
                maxWidth: media ? math.min(maxWidth, 300) : maxWidth,
              ),
              width: media ? math.min(maxWidth, 300) : null,
              decoration: BoxDecoration(
                color: mine ? palette.mine : palette.theirs,
                borderRadius: BorderRadius.circular(8),
                boxShadow: flashing
                    ? [
                        BoxShadow(
                          color: ChatPalette.accent.withValues(alpha: 0.6),
                          spreadRadius: 3,
                        ),
                      ]
                    : palette.bubbleShadow,
              ),
              child: Stack(
                children: [
                  Padding(
                    padding: media
                        ? const EdgeInsets.fromLTRB(4, 4, 4, 6)
                        : const EdgeInsets.fromLTRB(9, 6, 30, 6),
                    child: _fitWidth(
                      media,
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final child in children.take(
                            children.length - 1,
                          ))
                            child,
                          Align(
                            alignment: Alignment.centerRight,
                            child: children.last,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    top: media ? 8 : 3,
                    right: media ? 8 : 3,
                    child: _MoreButton(
                      palette: palette,
                      onMedia: media,
                      onPressed: openMenu,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// A text bubble is as wide as its longest line. A media bubble has a fixed
  /// width, so it skips the intrinsic pass.
  Widget _fitWidth(bool media, Widget child) =>
      media ? child : IntrinsicWidth(child: child);

  Widget _mediaBlock(ChatFile attached, String alt) {
    final url = attached.url;
    return switch (attached.type) {
      'image' => ImageBlock(
        url: url,
        alt: alt,
        palette: palette,
        onOpen: () => onOpenImage(url, attached.name ?? alt),
      ),
      'audio' => VoiceBlock(
        url: url,
        color: message.isMine ? palette.mineText : palette.text,
      ),
      'video' => VideoBlock(url: url),
      _ => FileCard(
        name: attached.name ?? 'File',
        size: fileSize(attached.sizeBytes),
        palette: palette,
        onOpen: url.isEmpty ? null : () => onOpenFile(url),
      ),
    };
  }
}

class _MoreButton extends StatelessWidget {
  const _MoreButton({
    required this.palette,
    required this.onMedia,
    required this.onPressed,
  });

  final ChatPalette palette;
  final bool onMedia;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Message options',
      child: Material(
        color: onMedia
            ? const Color(0x8C0B141A)
            : Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 24,
            height: 24,
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: onMedia ? Colors.white : palette.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _ForwardedLabel extends StatelessWidget {
  const _ForwardedLabel({required this.palette, required this.media});

  final ChatPalette palette;
  final bool media;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: media
          ? const EdgeInsets.fromLTRB(6, 2, 6, 2)
          : const EdgeInsets.only(bottom: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shortcut_rounded, size: 13, color: palette.muted),
          const SizedBox(width: 4),
          Text(
            'Forwarded',
            style: TextStyle(
              color: palette.muted,
              fontSize: 12,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }
}

class _QuoteBlock extends StatelessWidget {
  const _QuoteBlock({
    required this.name,
    required this.text,
    required this.palette,
    required this.onTap,
  });

  final String name;
  final String text;
  final ChatPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Go to the quoted message',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 4),
          constraints: const BoxConstraints(minWidth: 140),
          padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
          decoration: BoxDecoration(
            color: palette.wash,
            borderRadius: BorderRadius.circular(6),
            border: const Border(
              left: BorderSide(color: ChatPalette.accent, width: 4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (name.isNotEmpty)
                Text(
                  name,
                  style: const TextStyle(
                    color: ChatPalette.accent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.muted, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TextBody extends StatefulWidget {
  const _TextBody({
    required this.text,
    required this.color,
    required this.linkColor,
  });

  final String text;
  final Color color;
  final Color linkColor;

  @override
  State<_TextBody> createState() => _TextBodyState();
}

class _TextBodyState extends State<_TextBody> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: widget.color, fontSize: 14.5, height: 1.45);
    if (_expanded || widget.text.length <= _readMoreAfter) {
      return Text(widget.text, style: style);
    }
    final short = widget.text.substring(0, _readMoreAfter).trimRight();
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: '$short… '),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: GestureDetector(
              onTap: () => setState(() => _expanded = true),
              child: Text(
                'Read more',
                style: style.copyWith(color: widget.linkColor),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ImageBlock extends StatelessWidget {
  const ImageBlock({
    super.key,
    required this.url,
    required this.alt,
    required this.palette,
    required this.onOpen,
  });

  final String url;
  final String alt;
  final ChatPalette palette;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      height: 160,
      color: palette.text.withValues(alpha: 0.1),
      alignment: Alignment.center,
      child: Icon(Icons.image_outlined, color: palette.muted),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: url.isEmpty
          ? placeholder
          : GestureDetector(
              onTap: onOpen,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: 120,
                  maxHeight: 320,
                ),
                child: Image.network(
                  url,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  semanticLabel: alt,
                  loadingBuilder: (context, child, progress) =>
                      progress == null ? child : placeholder,
                  errorBuilder: (context, error, stackTrace) => placeholder,
                ),
              ),
            ),
    );
  }
}

class VoiceBlock extends StatefulWidget {
  const VoiceBlock({super.key, required this.url, required this.color});

  final String url;
  final Color color;

  @override
  State<VoiceBlock> createState() => _VoiceBlockState();
}

class _VoiceBlockState extends State<VoiceBlock> {
  final AudioPlayer _player = AudioPlayer();
  final List<StreamSubscription<Object?>> _subscriptions = [];
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  bool _playing = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _subscriptions
      ..add(
        _player.playerStateStream.listen((state) {
          if (!mounted) return;
          if (state.processingState == ProcessingState.completed) {
            _player.pause();
            _player.seek(Duration.zero);
            setState(() {
              _playing = false;
              _position = Duration.zero;
            });
            return;
          }
          setState(() => _playing = state.playing);
        }),
      )
      ..add(
        _player.positionStream.listen((position) {
          if (mounted && _playing) setState(() => _position = position);
        }),
      );
    if (widget.url.isEmpty) {
      _failed = true;
      return;
    }
    _player
        .setUrl(widget.url)
        .then((duration) {
          if (mounted && duration != null) {
            setState(() => _duration = duration);
          }
        })
        .catchError((Object _) {
          if (mounted) setState(() => _failed = true);
        });
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = _playing ? 'Pause voice message' : 'Play voice message';
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
        child: Row(
          children: [
            Tooltip(
              message: label,
              child: Material(
                color: ChatPalette.accent,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _failed
                      ? null
                      : () => _playing ? _player.pause() : _player.play(),
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Icon(
                      _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 22,
                child: Row(
                  children: [
                    for (final height in _waveHeights) ...[
                      Container(
                        width: 3,
                        height: height,
                        decoration: BoxDecoration(
                          color: widget.color.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 2),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              clock(_playing || _position > Duration.zero ? _position : _duration),
              style: TextStyle(
                color: widget.color,
                fontSize: 11,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VideoBlock extends StatefulWidget {
  const VideoBlock({super.key, required this.url});

  final String url;

  @override
  State<VideoBlock> createState() => _VideoBlockState();
}

class _VideoBlockState extends State<VideoBlock> {
  VideoPlayerController? _controller;
  bool _failed = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    if (widget.url.isEmpty) {
      _failed = true;
      return;
    }
    final controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _controller = controller;
    controller.addListener(_onTick);
    controller
        .initialize()
        .then((_) {
          if (mounted) setState(() {});
        })
        .catchError((Object _) {
          if (mounted) setState(() => _failed = true);
        });
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller?.removeListener(_onTick);
    unawaited(_controller?.dispose());
    super.dispose();
  }

  void _toggle() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    setState(() => _started = true);
    if (controller.value.isPlaying) {
      controller.pause();
    } else {
      controller.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final ready = controller != null && controller.value.isInitialized;
    final aspect = ready && controller.value.aspectRatio > 0
        ? controller.value.aspectRatio
        : 16 / 9;
    final playing = ready && controller.value.isPlaying;
    final shown = ready
        ? (_started ? controller.value.position : controller.value.duration)
        : Duration.zero;

    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 320),
        child: AspectRatio(
          aspectRatio: aspect,
          child: GestureDetector(
            onTap: _toggle,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black,
                    child: ready
                        ? VideoPlayer(controller)
                        : Icon(
                            _failed ? Icons.videocam_off_outlined : Icons.videocam_outlined,
                            color: Colors.white54,
                          ),
                  ),
                ),
                if (!playing && !_failed)
                  Tooltip(
                    message: 'Play video',
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: const BoxDecoration(
                        color: Color(0x990B141A),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                      ),
                    ),
                  ),
                if (ready)
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: Text(
                      clock(shown),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        shadows: [Shadow(blurRadius: 2)],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FileCard extends StatelessWidget {
  const FileCard({
    super.key,
    required this.name,
    required this.size,
    required this.palette,
    this.onOpen,
  });

  final String name;
  final String size;
  final ChatPalette palette;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final ext = fileExtension(name);
    return Material(
      color: palette.wash,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onOpen,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE74C3C),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    ext,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.text,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (size.isNotEmpty)
                        Text(
                          '$ext · $size',
                          style: TextStyle(color: palette.muted, fontSize: 11),
                        ),
                    ],
                  ),
                ),
                if (onOpen != null) ...[
                  const SizedBox(width: 10),
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: palette.line),
                    ),
                    child: Icon(
                      Icons.download_rounded,
                      size: 16,
                      color: palette.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
