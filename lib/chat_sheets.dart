import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'chat_message_view.dart';
import 'chat_models.dart';
import 'chat_palette.dart';

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.title, required this.palette});

  final String title;
  final ChatPalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close),
          color: palette.muted,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: palette.text,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

Future<T?> _sheet<T>(
  BuildContext context,
  ChatPalette palette,
  WidgetBuilder builder,
) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: palette.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
    ),
    builder: builder,
  );
}

/// Read, Delivered, Sent, and Edited times for one of your own messages.
Future<void> showMessageInfo(
  BuildContext context,
  Message message,
  ChatPalette palette,
) {
  Widget line(String label, DateTime? value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.line)),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(color: palette.text, fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          Text(
            value == null ? 'Not yet' : clockLabel(value),
            style: TextStyle(color: palette.muted),
          ),
        ],
      ),
    );
  }

  final read = message.readAt;
  final delivered = message.deliveredAt ?? read;
  final preview = previewText(message);

  return _sheet<void>(context, palette, (context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetHeader(title: 'Message info', palette: palette),
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              margin: const EdgeInsets.fromLTRB(8, 8, 0, 8),
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.85,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: palette.mine,
                borderRadius: BorderRadius.circular(8),
                boxShadow: palette.bubbleShadow,
              ),
              child: Text(
                preview.isEmpty ? 'Message' : preview,
                style: TextStyle(color: palette.mineText),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                line('Read', read),
                line('Delivered', delivered),
                line('Sent', message.sentAt),
                if (message.editedAt != null) line('Edited', message.editedAt),
              ],
            ),
          ),
        ],
      ),
    );
  });
}

/// Pick one or more chats to forward a message to.
Future<List<ChatContact>?> chooseContacts(
  BuildContext context, {
  required List<ChatContact> people,
  required int currentConversationId,
  required ChatPalette palette,
}) {
  return _sheet<List<ChatContact>>(
    context,
    palette,
    (context) => FractionallySizedBox(
      heightFactor: 0.85,
      child: _ContactChooser(
        people: people,
        currentConversationId: currentConversationId,
        palette: palette,
      ),
    ),
  );
}

class _ContactChooser extends StatefulWidget {
  const _ContactChooser({
    required this.people,
    required this.currentConversationId,
    required this.palette,
  });

  final List<ChatContact> people;
  final int currentConversationId;
  final ChatPalette palette;

  @override
  State<_ContactChooser> createState() => _ContactChooserState();
}

class _ContactChooserState extends State<_ContactChooser> {
  final Set<int> _chosen = {};
  String _term = '';

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final shown = widget.people
        .where((person) => person.name.toLowerCase().contains(_term))
        .toList();

    return Padding(
      padding: EdgeInsets.fromLTRB(
        8,
        8,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetHeader(title: 'Forward message to', palette: palette),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: TextField(
              autofocus: true,
              onChanged: (value) =>
                  setState(() => _term = value.trim().toLowerCase()),
              style: TextStyle(color: palette.text),
              decoration: InputDecoration(
                hintText: 'Search name',
                hintStyle: TextStyle(color: palette.muted),
                filled: true,
                fillColor: palette.panel,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                    color: ChatPalette.accent.withValues(alpha: 0.5),
                    width: 2,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: shown.isEmpty
                ? Center(
                    child: Text(
                      'No chats found',
                      style: TextStyle(color: palette.muted),
                    ),
                  )
                : ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (context, index) {
                      final person = shown[index];
                      final current =
                          person.conversationId == widget.currentConversationId;
                      final checked = _chosen.contains(person.userId);
                      return CheckboxListTile(
                        value: checked,
                        controlAffinity: ListTileControlAffinity.leading,
                        activeColor: ChatPalette.accent,
                        contentPadding: const EdgeInsets.only(left: 0),
                        onChanged: (value) => setState(() {
                          if (value == true) {
                            _chosen.add(person.userId);
                          } else {
                            _chosen.remove(person.userId);
                          }
                        }),
                        title: Row(
                          children: [
                            CircleAvatar(
                              radius: 19,
                              backgroundColor: palette.avatar,
                              child: Text(
                                initialOf(person.name),
                                style: const TextStyle(
                                  color: ChatPalette.accent,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                current
                                    ? '${person.name} (this chat)'
                                    : person.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: palette.text),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          Row(
            children: [
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _chosen.isEmpty
                      ? 'Choose one or more chats'
                      : '${_chosen.length} selected',
                  style: TextStyle(color: palette.muted, fontSize: 13),
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: ChatPalette.accent,
                  foregroundColor: Colors.white,
                ),
                onPressed: _chosen.isEmpty
                    ? null
                    : () => Navigator.of(context).pop(
                        widget.people
                            .where((person) => _chosen.contains(person.userId))
                            .toList(),
                      ),
                child: const Text('Forward'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ask before deleting a message for everyone.
Future<bool> confirmDelete(BuildContext context, ChatPalette palette) async {
  final result = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x800B141A),
    builder: (context) => AlertDialog(
      backgroundColor: palette.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Text(
        'Delete message?',
        style: TextStyle(
          color: palette.text,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: Text(
        'It will be removed for everyone in this chat.',
        style: TextStyle(color: palette.muted),
      ),
      actions: [
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: ChatPalette.accent,
            side: BorderSide(color: palette.line),
          ),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          autofocus: true,
          style: FilledButton.styleFrom(
            backgroundColor: palette.danger,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Delete for everyone'),
        ),
      ],
    ),
  );
  return result == true;
}

/// A photo on a dark backdrop, with download and close.
class ImageViewerPage extends StatelessWidget {
  const ImageViewerPage({
    super.key,
    required this.url,
    required this.name,
    required this.onDownload,
  });

  final String url;
  final String name;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xF00B141A),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Download',
                    onPressed: onDownload,
                    icon: const Icon(Icons.download_rounded),
                    color: Colors.white,
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                    color: Colors.white,
                  ),
                ],
              ),
            ),
            Expanded(
              child: GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: InteractiveViewer(
                  maxScale: 4,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Center(
                      child: Image.network(
                        url,
                        fit: BoxFit.contain,
                        semanticLabel: name,
                        errorBuilder: (context, error, stackTrace) =>
                            const Icon(
                              Icons.broken_image_outlined,
                              color: Colors.white54,
                              size: 48,
                            ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A file picked to send, shown before it goes out with an optional caption.
class PendingAttachment {
  const PendingAttachment({
    required this.bytes,
    required this.name,
    required this.contentType,
  });

  final Uint8List bytes;
  final String name;
  final String contentType;

  String get type => fileKind(contentType);
}

/// Preview a photo, video, voice note, or file and add a caption. Pops with
/// the caption to send it, or null to cancel.
class AttachmentPreviewPage extends StatefulWidget {
  const AttachmentPreviewPage({
    super.key,
    required this.attachment,
    required this.palette,
  });

  final PendingAttachment attachment;
  final ChatPalette palette;

  @override
  State<AttachmentPreviewPage> createState() => _AttachmentPreviewPageState();
}

class _AttachmentPreviewPageState extends State<AttachmentPreviewPage> {
  final TextEditingController _caption = TextEditingController();

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  void _send() => Navigator.of(context).pop(_caption.text.trim());

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final attachment = widget.attachment;
    final type = attachment.type;
    final label = type == 'file'
        ? 'Send file'
        : 'Send ${kindLabel(type).toLowerCase()}';

    final Widget stage = switch (type) {
      'image' => Image.memory(
        attachment.bytes,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) =>
            Icon(Icons.image_outlined, color: palette.muted, size: 48),
      ),
      'video' => _StageIcon(
        icon: Icons.videocam_outlined,
        name: attachment.name,
        palette: palette,
      ),
      'audio' => _StageIcon(
        icon: Icons.mic_none_rounded,
        name: attachment.name,
        palette: palette,
      ),
      _ => SizedBox(
        width: 260,
        child: FileCard(
          name: attachment.name,
          size: fileSize(attachment.bytes.length),
          palette: palette,
        ),
      ),
    };

    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SheetHeader(title: label, palette: palette),
              const SizedBox(height: 12),
              Expanded(
                child: Container(
                  margin: const EdgeInsets.only(left: 8),
                  decoration: BoxDecoration(
                    color: palette.panel,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  clipBehavior: Clip.antiAlias,
                  child: stage,
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: TextField(
                  controller: _caption,
                  autofocus: true,
                  maxLength: 4000,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  style: TextStyle(color: palette.text),
                  buildCounter:
                      (
                        context, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => null,
                  decoration: InputDecoration(
                    hintText: 'Add a caption',
                    hintStyle: TextStyle(color: palette.muted),
                    filled: true,
                    fillColor: palette.panel,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(
                        color: ChatPalette.accent.withValues(alpha: 0.5),
                        width: 2,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${kindLabel(type, attachment.name)} · ${fileSize(attachment.bytes.length)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.muted, fontSize: 13),
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: ChatPalette.accent,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _send,
                    child: const Text('Send'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StageIcon extends StatelessWidget {
  const _StageIcon({
    required this.icon,
    required this.name,
    required this.palette,
  });

  final IconData icon;
  final String name;
  final ChatPalette palette;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 56, color: palette.muted),
        const SizedBox(height: 8),
        Text(name, style: TextStyle(color: palette.muted)),
      ],
    );
  }
}
