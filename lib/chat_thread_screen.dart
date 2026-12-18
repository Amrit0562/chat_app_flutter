import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';

import 'chat_api.dart';
import 'chat_message_view.dart';
import 'chat_palette.dart';
import 'chat_sheets.dart';
import 'chat_store.dart';

const _pinnedDistance = 80.0;
const _emojis = [
  '😀', '😂', '🥲', '😊', '😍', '😘', '😎', '🤔', //
  '😅', '😢', '😭', '😡', '🙂', '😉', '😇', '🤗', //
  '😴', '🤩', '😬', '🥳', '😱', '🤦', '🤷', '👀', //
  '👍', '👎', '👏', '🙏', '🙌', '💪', '👋', '🤝', //
  '❤️', '💔', '🔥', '✨', '🎉', '✅', '❌', '⭐', //
  '💯', '💬', '📞', '📷', '🎁', '☕', '🌹', '🎂', //
];
const _pickableExtensions = [
  'jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', //
  'mp3', 'm4a', 'aac', 'wav', 'ogg', //
  'mp4', 'mov', 'webm', 'mkv', '3gp', //
  'pdf', 'doc', 'docx', 'xls', 'xlsx', 'txt', 'zip', //
];

/// The actions a message offers, in menu order, matching the web panel.
/// Info, Edit, and Delete are only on your own messages; Copy and Edit only on
/// text; Forward only for sub admins, who have other chats to send it to.
List<String> menuLabels(Message message, {required bool canForward}) {
  final mine = message.isMine;
  final text = message.isText;
  return [
    if (mine) 'Message info',
    'Reply',
    if (text) 'Copy',
    if (mine && text) 'Edit',
    if (canForward) 'Forward',
    if (!text && (message.file?.url.isNotEmpty ?? false)) 'Download',
    if (mine) 'Delete',
  ];
}

const _menuIcons = <String, IconData>{
  'Message info': Icons.info_outline_rounded,
  'Reply': Icons.reply_rounded,
  'Copy': Icons.copy_rounded,
  'Edit': Icons.edit_outlined,
  'Forward': Icons.shortcut_rounded,
  'Download': Icons.download_rounded,
  'Delete': Icons.delete_outline_rounded,
};

sealed class _Entry {
  const _Entry();
}

class _DayEntry extends _Entry {
  const _DayEntry(this.label);
  final String label;
}

class _MessageEntry extends _Entry {
  const _MessageEntry(this.message);
  final Message message;
}

class _ReceiptEntry extends _Entry {
  const _ReceiptEntry(this.message);
  final Message message;
}

class ChatThreadScreen extends StatefulWidget {
  const ChatThreadScreen({
    super.key,
    required this.store,
    required this.conversationId,
  });

  final ChatStore store;
  final int conversationId;

  @override
  State<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends State<ChatThreadScreen> {
  final TextEditingController _composer = TextEditingController();
  final FocusNode _composerFocus = FocusNode();
  final ScrollController _scroll = ScrollController();
  final ImagePicker _picker = ImagePicker();
  final Map<int, GlobalKey> _rowKeys = {};

  bool _canSend = false;
  bool _sending = false;
  bool _busy = false;
  bool _recording = false;
  bool _emojiOpen = false;
  bool _pinned = true;
  int _unseen = 0;
  int? _knownLatestId;
  int? _flashId;
  String? _progress;
  String? _status;
  Message? _replyingTo;
  Message? _editing;
  Timer? _liveTimer;
  Timer? _statusTimer;
  Timer? _flashTimer;
  AudioRecorder? _recorder;

  ChatStore get _store => widget.store;

  Conversation get _conversation => _store.byId(widget.conversationId);

  @override
  void initState() {
    super.initState();
    _composer.addListener(_onComposerChanged);
    _scroll.addListener(_onScroll);
    _store.addListener(_onStoreChanged);
    _knownLatestId = _conversation.latest?.id;
    if (_store.api != null) {
      _liveTimer = Timer.periodic(liveRefreshInterval, (_) {
        _store.syncThread(widget.conversationId);
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _store.loadMessages(widget.conversationId);
      if (!mounted) return;
      _knownLatestId = _conversation.latest?.id;
      await _store.markRead(widget.conversationId);
    });
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    _statusTimer?.cancel();
    _flashTimer?.cancel();
    final recorder = _recorder;
    if (recorder != null) unawaited(recorder.dispose());
    _store.removeListener(_onStoreChanged);
    _composer.removeListener(_onComposerChanged);
    _composer.dispose();
    _composerFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- state

  void _onComposerChanged() {
    final next = _composer.text.trim().isNotEmpty;
    if (next != _canSend) setState(() => _canSend = next);
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pinned = _scroll.offset < _pinnedDistance;
    if (pinned == _pinned && (!pinned || _unseen == 0)) return;
    setState(() {
      _pinned = pinned;
      if (pinned) _unseen = 0;
    });
  }

  /// Count messages that arrive while the user reads older ones, and follow
  /// the thread down when they send something themselves.
  void _onStoreChanged() {
    if (!mounted) return;
    final conversation = _store.conversations
        .where((item) => item.id == widget.conversationId)
        .firstOrNull;
    final latest = conversation?.latest;
    final previous = _knownLatestId;
    _knownLatestId = latest?.id;
    if (latest == null || previous == null || latest.id <= previous) return;
    if (latest.isMine) {
      _scrollToBottom();
      return;
    }
    if (_pinned) return;
    final arrived = conversation!.messages
        .where((message) => message.id > previous && !message.isMine)
        .length;
    setState(() => _unseen += arrived);
  }

  void _scrollToBottom({bool smooth = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      if (smooth) {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      } else {
        _scroll.jumpTo(0);
      }
    });
    if (!_pinned || _unseen > 0) {
      setState(() {
        _pinned = true;
        _unseen = 0;
      });
    }
  }

  void _showStatus(String message) {
    _statusTimer?.cancel();
    setState(() => _status = message);
    _statusTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _status = null);
    });
  }

  void _showNote(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(24, 0, 24, 72),
          backgroundColor: const Color(0xFF111B21),
          duration: const Duration(milliseconds: 2500),
        ),
      );
  }

  void _setBusy(bool busy, [String label = '']) {
    setState(() {
      _busy = busy;
      _progress = busy && label.isNotEmpty ? label : null;
      if (busy) _emojiOpen = false;
    });
  }

  String _quoteName(MessageReply reply) {
    final quoted = _conversation.byMessageId(reply.id);
    if (quoted != null && quoted.isMine) return 'You';
    return shownName(reply.senderName.isEmpty ? 'User' : reply.senderName);
  }

  String _nameOf(Message message) =>
      message.isMine ? 'You' : shownName(message.senderName);

  // -------------------------------------------------------------- sending

  Future<void> _submit() async {
    final text = _composer.text.trim();
    if (text.isEmpty || _sending) return;
    final replying = _replyingTo;
    final changing = _editing;
    _composer.clear();
    _clearContext();
    setState(() {
      _sending = true;
      _emojiOpen = false;
    });
    try {
      if (changing != null) {
        await _store.edit(widget.conversationId, changing, text);
      } else {
        await _store.send(widget.conversationId, text, replyTo: replying);
        _scrollToBottom();
      }
    } on ChatException catch (error) {
      if (!mounted) return;
      _composer.text = text;
      _composer.selection = TextSelection.collapsed(offset: text.length);
      setState(() {
        _editing = changing;
        _replyingTo = changing == null ? replying : null;
      });
      _showStatus(error.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
    _composerFocus.requestFocus();
  }

  Future<void> _onAction() async {
    if (_recording) {
      await _stopRecording();
      return;
    }
    if (_canSend) {
      await _submit();
      return;
    }
    await _startRecording();
  }

  Future<void> _attach() async {
    if (_busy) return;
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: _pickableExtensions,
      );
      if (!mounted || picked == null) return;
      await _preview(
        name: picked.name,
        contentType: contentTypeFor(picked.name, null),
        length: await picked.length() ?? 0,
        read: picked.readAsBytes,
      );
    } catch (_) {
      if (mounted) _showStatus('Choose a photo, video, or file to send.');
    }
  }

  Future<void> _recordVideo() async {
    if (_busy) return;
    try {
      final file = await _picker.pickVideo(source: ImageSource.camera);
      if (!mounted || file == null) return;
      final name = file.name.isEmpty ? 'video.mp4' : file.name;
      await _preview(
        name: name,
        contentType: contentTypeFor(name, file.mimeType),
        length: await file.length(),
        read: file.readAsBytes,
      );
    } catch (_) {
      if (mounted) {
        _showStatus('Allow the camera and microphone to record a video.');
      }
    }
  }

  Future<void> _startRecording() async {
    if (_busy) return;
    final recorder = _recorder ??= AudioRecorder();
    try {
      if (!await recorder.hasPermission()) {
        if (mounted) {
          _showStatus('Allow the microphone to record a voice message.');
        }
        return;
      }
      final directory = await getTemporaryDirectory();
      final separator = directory.path.contains('\\') ? '\\' : '/';
      final path =
          '${directory.path}${separator}voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
      await recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: path,
      );
      if (!mounted) return;
      _setBusy(true, 'Recording a voice message… press stop to finish.');
      setState(() => _recording = true);
    } catch (_) {
      if (mounted) {
        _showStatus('Allow the microphone to record a voice message.');
      }
    }
  }

  Future<void> _stopRecording() async {
    final recorder = _recorder;
    if (recorder == null) return;
    String? path;
    try {
      path = await recorder.stop();
    } catch (_) {
      path = null;
    }
    if (!mounted) return;
    setState(() => _recording = false);
    _setBusy(false);
    if (path == null || path.isEmpty) return;
    final file = XFile(path, mimeType: 'audio/mp4', name: 'voice.m4a');
    await _preview(
      name: 'voice.m4a',
      contentType: 'audio/mp4',
      length: await file.length(),
      read: file.readAsBytes,
    );
  }

  /// Show the picked file with a caption box, then send it.
  Future<void> _preview({
    required String name,
    required String contentType,
    required int length,
    required Future<Uint8List> Function() read,
  }) async {
    final type = fileKind(contentType);
    if (!attachmentAllowed(length, type)) {
      _showStatus(
        type == 'file' || type == 'video'
            ? 'Files and videos must be 10 MB or smaller.'
            : 'That file is too large to store.',
      );
      return;
    }
    final attachment = PendingAttachment(
      bytes: await read(),
      name: name,
      contentType: contentType,
    );
    if (!mounted) return;
    final palette = _palette(context);
    final caption = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) =>
            AttachmentPreviewPage(attachment: attachment, palette: palette),
      ),
    );
    if (!mounted || caption == null) return;
    await _sendMedia(attachment, caption);
  }

  Future<void> _sendMedia(PendingAttachment attachment, String caption) async {
    final type = attachment.type;
    final replying = _replyingTo;
    _setBusy(
      true,
      'Sending ${type == 'file' ? attachment.name : kindLabel(type).toLowerCase()}…',
    );
    try {
      await _store.sendFile(
        widget.conversationId,
        bytes: attachment.bytes,
        filename: attachment.name,
        contentType: attachment.contentType,
        text: caption.isNotEmpty
            ? caption
            : (type == 'file' ? attachment.name : ''),
        replyTo: replying,
      );
      if (mounted && identical(_replyingTo, replying)) _clearContext();
      _scrollToBottom();
    } on ChatException catch (error) {
      if (mounted) _showStatus(error.message);
    } finally {
      if (mounted) _setBusy(false);
    }
  }

  void _insertEmoji(String emoji) {
    final value = _composer.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    final text = value.text.replaceRange(start, end, emoji);
    _composer.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
    _composerFocus.requestFocus();
  }

  // -------------------------------------------------------------- actions

  Future<void> _openMenu(Message message, Rect anchor) async {
    setState(() => _emojiOpen = false);
    final labels = menuLabels(message, canForward: _store.canForward);
    final palette = _palette(context);
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final edge = message.isMine ? anchor.right : anchor.left;
    final position = RelativeRect.fromRect(
      Rect.fromLTRB(edge, anchor.top, edge, anchor.bottom),
      Offset.zero & overlay.size,
    );
    final chosen = await showMenu<String>(
      context: context,
      position: position,
      color: palette.background,
      constraints: const BoxConstraints(minWidth: 180),
      items: [
        for (final label in labels)
          PopupMenuItem<String>(
            value: label,
            child: Row(
              children: [
                Icon(
                  _menuIcons[label],
                  size: 18,
                  color: label == 'Delete' ? palette.danger : palette.text,
                ),
                const SizedBox(width: 12),
                Text(
                  label,
                  style: TextStyle(
                    color: label == 'Delete' ? palette.danger : palette.text,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (!mounted || chosen == null) return;
    final current = _conversation.byMessageId(message.id) ?? message;
    switch (chosen) {
      case 'Message info':
        await showMessageInfo(context, current, palette);
      case 'Reply':
        _startReply(current);
      case 'Copy':
        await _copy(current);
      case 'Edit':
        _startEdit(current);
      case 'Forward':
        await _forward(current);
      case 'Download':
        await _open(current.file?.url ?? '');
      case 'Delete':
        await _delete(current);
    }
  }

  void _startReply(Message message) {
    setState(() {
      _editing = null;
      _replyingTo = message;
    });
    _composerFocus.requestFocus();
  }

  void _startEdit(Message message) {
    if (!message.isText || message.text.isEmpty) {
      _showStatus('Only a text message can be edited.');
      return;
    }
    setState(() {
      _replyingTo = null;
      _editing = message;
    });
    _composer.value = TextEditingValue(
      text: message.text,
      selection: TextSelection.collapsed(offset: message.text.length),
    );
    _composerFocus.requestFocus();
  }

  void _clearContext() {
    if (_replyingTo == null && _editing == null) return;
    setState(() {
      _replyingTo = null;
      _editing = null;
    });
  }

  void _cancelContext() {
    final wasEditing = _editing != null;
    _clearContext();
    if (wasEditing) _composer.clear();
    _composerFocus.requestFocus();
  }

  Future<void> _copy(Message message) async {
    if (message.text.isEmpty) {
      _showStatus('There is nothing to copy.');
      return;
    }
    await Clipboard.setData(ClipboardData(text: message.text));
    if (mounted) _showNote('Message copied');
  }

  Future<void> _forward(Message message) async {
    List<ChatContact> people;
    try {
      people = await _store.contacts();
    } on ChatException catch (error) {
      if (mounted) _showStatus(error.message);
      return;
    }
    if (!mounted) return;
    if (people.isEmpty) {
      _showStatus('There is no chat to forward this to.');
      return;
    }
    final chosen = await chooseContacts(
      context,
      people: people,
      currentConversationId: widget.conversationId,
      palette: _palette(context),
    );
    if (!mounted || chosen == null || chosen.isEmpty) return;
    try {
      await _store.forward(message, chosen);
      if (!mounted) return;
      _showNote(
        chosen.length == 1
            ? 'Forwarded to ${chosen.first.name}'
            : 'Forwarded to ${chosen.length} chats',
      );
    } on ChatException catch (error) {
      if (mounted) _showStatus(error.message);
    }
  }

  Future<void> _delete(Message message) async {
    if (!await confirmDelete(context, _palette(context))) return;
    try {
      await _store.delete(widget.conversationId, message);
      if (!mounted) return;
      if (_replyingTo?.id == message.id || _editing?.id == message.id) {
        _cancelContext();
      }
      _showNote('Message deleted');
    } on ChatException catch (error) {
      if (mounted) _showStatus(error.message);
    }
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || url.isEmpty) return;
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) _showStatus('The file could not be opened.');
    } catch (_) {
      if (mounted) _showStatus('The file could not be opened.');
    }
  }

  void _openImage(String url, String name) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (context) =>
            ImageViewerPage(url: url, name: name, onDownload: () => _open(url)),
      ),
    );
  }

  /// Scroll up to a quoted message and flash it.
  Future<void> _jumpTo(int id) async {
    if (_conversation.byMessageId(id) == null) {
      _showNote('That message is no longer loaded.');
      return;
    }
    for (var step = 0; step < 80; step++) {
      final target = _rowKeys[id]?.currentContext;
      if (target != null && target.mounted) {
        await Scrollable.ensureVisible(
          target,
          alignment: 0.5,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
        if (!mounted) return;
        _flashTimer?.cancel();
        setState(() => _flashId = id);
        _flashTimer = Timer(const Duration(milliseconds: 900), () {
          if (mounted) setState(() => _flashId = null);
        });
        return;
      }
      if (!_scroll.hasClients) return;
      final position = _scroll.position;
      if (position.pixels >= position.maxScrollExtent) break;
      _scroll.jumpTo(
        math.min(
          position.pixels + position.viewportDimension * 0.8,
          position.maxScrollExtent,
        ),
      );
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
  }

  // ---------------------------------------------------------------- build

  ChatPalette _palette(BuildContext context) => ChatPalette.of(
    _store.darkThread ?? Theme.of(context).brightness == Brightness.dark,
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final palette = _palette(context);
        final conversation = _conversation;
        final title = conversation.title;

        return Theme(
          data: Theme.of(context).copyWith(
            brightness: palette.dark ? Brightness.dark : Brightness.light,
            colorScheme: ColorScheme.fromSeed(
              seedColor: ChatPalette.accent,
              brightness: palette.dark ? Brightness.dark : Brightness.light,
            ),
            textSelectionTheme: TextSelectionThemeData(
              cursorColor: ChatPalette.accent,
              selectionColor: ChatPalette.accent.withValues(alpha: 0.3),
              selectionHandleColor: ChatPalette.accent,
            ),
          ),
          child: Scaffold(
            backgroundColor: palette.panel,
            appBar: AppBar(
              backgroundColor: palette.panel,
              foregroundColor: palette.text,
              elevation: 0,
              scrolledUnderElevation: 0,
              titleSpacing: 0,
              systemOverlayStyle: palette.dark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark,
              shape: Border(bottom: BorderSide(color: palette.line)),
              title: Row(
                children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor: palette.avatar,
                    child: Text(
                      initialOf(title),
                      style: const TextStyle(
                        color: ChatPalette.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (conversation.subtitle.isNotEmpty)
                          Text(
                            conversation.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: palette.dark
                      ? 'Switch to light mode'
                      : 'Switch to dark mode',
                  onPressed: () => _store.setDarkThread(!palette.dark),
                  icon: Icon(
                    palette.dark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_rounded,
                  ),
                  color: palette.muted,
                ),
              ],
            ),
            body: Column(
              children: [
                if (_status != null)
                  Container(
                    width: double.infinity,
                    color: palette.statusBackground,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Text(
                      _status!,
                      style: TextStyle(color: palette.statusText, fontSize: 13),
                    ),
                  ),
                Expanded(child: _main(palette, conversation)),
                if (_replyingTo != null || _editing != null)
                  _contextBar(palette),
                if (_progress != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                    child: Text(
                      _progress!,
                      style: TextStyle(color: palette.muted, fontSize: 12),
                    ),
                  ),
                SafeArea(top: false, child: _form(palette)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _main(ChatPalette palette, Conversation conversation) {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _emojiOpen ? () => setState(() => _emojiOpen = false) : null,
            child: ColoredBox(
              color: palette.log,
              child: _log(palette, conversation),
            ),
          ),
        ),
        if (!_pinned)
          Positioned(
            right: 16,
            bottom: 12,
            child: _JumpButton(
              palette: palette,
              unseen: _unseen,
              onPressed: () => _scrollToBottom(smooth: true),
            ),
          ),
        if (_emojiOpen)
          Positioned(left: 8, bottom: 8, child: _emojiPanel(palette)),
      ],
    );
  }

  List<_Entry> _entries(List<Message> messages) {
    final entries = <_Entry>[];
    DateTime? day;
    for (final message in messages) {
      if (day == null || !sameDay(day, message.sentAt)) {
        day = message.sentAt;
        entries.add(_DayEntry(dayLabel(message.sentAt)));
      }
      entries.add(_MessageEntry(message));
    }
    if (messages.isNotEmpty && messages.last.isMine) {
      entries.add(_ReceiptEntry(messages.last));
    }
    return entries;
  }

  Widget _log(ChatPalette palette, Conversation conversation) {
    if (!conversation.messagesReady) {
      final error = _store.error;
      if (error != null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              error,
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.statusText, fontSize: 14),
            ),
          ),
        );
      }
      return const Center(
        child: CircularProgressIndicator(color: ChatPalette.accent),
      );
    }

    final messages = conversation.messages;
    final entries = _entries(messages);
    final live = {for (final message in messages) message.id};
    _rowKeys.removeWhere((id, _) => !live.contains(id));

    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.maxWidth * 0.05;
        final maxWidth = (constraints.maxWidth - side * 2) * 0.78;
        return ListView.builder(
          controller: _scroll,
          reverse: true,
          padding: EdgeInsets.symmetric(horizontal: side, vertical: 12),
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[entries.length - 1 - index];
            return switch (entry) {
              _DayEntry(:final label) => DayChip(
                label: label,
                palette: palette,
              ),
              _ReceiptEntry(:final message) => ReceiptLine(
                message: message,
                palette: palette,
              ),
              _MessageEntry(:final message) => Padding(
                key: _rowKeys.putIfAbsent(message.id, GlobalKey.new),
                padding: const EdgeInsets.only(top: 3),
                child: MessageBubble(
                  message: message,
                  palette: palette,
                  maxWidth: maxWidth,
                  flashing: _flashId == message.id,
                  quoteName: message.replyTo == null
                      ? ''
                      : _quoteName(message.replyTo!),
                  onMenu: (anchor) => _openMenu(message, anchor),
                  onQuoteTap: _jumpTo,
                  onOpenImage: _openImage,
                  onOpenFile: _open,
                ),
              ),
            };
          },
        );
      },
    );
  }

  Widget _contextBar(ChatPalette palette) {
    final editing = _editing;
    final replying = _replyingTo;
    final label = editing != null
        ? 'Edit message'
        : 'Replying to ${_nameOf(replying!)}';
    final text = editing != null
        ? editing.text
        : (previewText(replying!).isEmpty ? 'Message' : previewText(replying));
    return Container(
      color: palette.panel,
      padding: const EdgeInsets.fromLTRB(14, 8, 10, 0),
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Color.alphaBlend(palette.wash, palette.background),
                borderRadius: BorderRadius.circular(6),
                border: const Border(
                  left: BorderSide(color: ChatPalette.accent, width: 4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: ChatPalette.accent,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Cancel',
            onPressed: _cancelContext,
            icon: const Icon(Icons.close),
            color: palette.muted,
          ),
        ],
      ),
    );
  }

  Widget _form(ChatPalette palette) {
    final actionLabel = _recording
        ? 'Stop recording'
        : _canSend
        ? 'Send'
        : 'Record a voice message';
    final locked = _busy;

    Widget icon(String tooltip, IconData data, VoidCallback? onPressed) {
      return IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(data, size: 22),
        color: palette.muted,
        disabledColor: palette.muted.withValues(alpha: 0.5),
        constraints: const BoxConstraints.tightFor(width: 36, height: 36),
        padding: EdgeInsets.zero,
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 42),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              decoration: BoxDecoration(
                color: palette.input,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  icon(
                    'Emoji',
                    Icons.sentiment_satisfied_alt_outlined,
                    locked
                        ? null
                        : () => setState(() => _emojiOpen = !_emojiOpen),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _composer,
                      focusNode: _composerFocus,
                      enabled: !locked,
                      minLines: 1,
                      maxLines: 5,
                      maxLength: 4000,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.send,
                      textCapitalization: TextCapitalization.sentences,
                      onSubmitted: (_) => _submit(),
                      onTap: () {
                        if (_emojiOpen) setState(() => _emojiOpen = false);
                      },
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 15,
                        height: 1.4,
                      ),
                      cursorColor: ChatPalette.accent,
                      buildCounter:
                          (
                            context, {
                            required currentLength,
                            required isFocused,
                            maxLength,
                          }) => null,
                      decoration: InputDecoration(
                        hintText: 'Type a message',
                        hintStyle: TextStyle(
                          color: palette.muted,
                          fontSize: 15,
                        ),
                        filled: false,
                        isCollapsed: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 9,
                        ),
                      ),
                    ),
                  ),
                  icon(
                    'Attach a photo, video, or file',
                    Icons.attach_file_rounded,
                    locked ? null : _attach,
                  ),
                  icon(
                    'Record a video',
                    Icons.photo_camera_outlined,
                    locked ? null : _recordVideo,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: actionLabel,
            child: Material(
              color: ChatPalette.accent.withValues(
                alpha: (_busy && !_recording) ? 0.6 : 1,
              ),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: (_busy && !_recording) ? null : _onAction,
                child: SizedBox(
                  width: 42,
                  height: 42,
                  child: Icon(
                    _recording
                        ? Icons.stop_rounded
                        : _canSend
                        ? Icons.send_rounded
                        : Icons.mic_none_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emojiPanel(ChatPalette palette) {
    final width = math.min(330.0, MediaQuery.sizeOf(context).width - 16);
    return Container(
      width: width,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(
            color: Color(0x400B141A),
            blurRadius: 12,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: GridView.count(
        crossAxisCount: 8,
        shrinkWrap: true,
        mainAxisSpacing: 2,
        crossAxisSpacing: 2,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (final emoji in _emojis)
            Semantics(
              button: true,
              label: emoji,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _insertEmoji(emoji),
                child: Center(
                  child: Text(emoji, style: const TextStyle(fontSize: 22)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _JumpButton extends StatelessWidget {
  const _JumpButton({
    required this.palette,
    required this.unseen,
    required this.onPressed,
  });

  final ChatPalette palette;
  final int unseen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Go to the latest message',
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: palette.background,
            shape: const CircleBorder(),
            elevation: 2,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: SizedBox(
                width: 40,
                height: 40,
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: palette.muted,
                  size: 26,
                ),
              ),
            ),
          ),
          if (unseen > 0)
            Positioned(
              top: -6,
              right: -4,
              child: Container(
                constraints: const BoxConstraints(minWidth: 20),
                height: 20,
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: ChatPalette.accent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$unseen',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
