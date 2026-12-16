import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';

import 'chat_api.dart';
import 'chat_store.dart';

const _maxFileBytes = 100 * 1024 * 1024;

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
  final ImagePicker _picker = ImagePicker();
  bool _canSend = false;
  bool _busy = false;
  bool _recording = false;
  String? _status;
  Timer? _liveTimer;
  AudioRecorder? _recorder;

  @override
  void initState() {
    super.initState();
    _composer.addListener(_onComposerChanged);
    if (widget.store.api != null) {
      _liveTimer = Timer.periodic(liveRefreshInterval, (_) {
        widget.store.syncThread(widget.conversationId);
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await widget.store.loadMessages(widget.conversationId);
      if (!mounted) return;
      await widget.store.markRead(widget.conversationId);
    });
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    final recorder = _recorder;
    if (recorder != null) unawaited(recorder.dispose());
    _composer.removeListener(_onComposerChanged);
    _composer.dispose();
    super.dispose();
  }

  void _onComposerChanged() {
    final next = _composer.text.trim().isNotEmpty;
    if (next != _canSend) setState(() => _canSend = next);
  }

  Future<void> _send() async {
    final text = _composer.text;
    if (text.trim().isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    _composer.clear();
    try {
      await widget.store.send(widget.conversationId, text);
    } on ChatException catch (error) {
      if (!mounted) return;
      _composer.text = text;
      _composer.selection = TextSelection.collapsed(offset: text.length);
      setState(() => _status = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _attach() async {
    if (_busy || _recording) return;
    setState(() => _status = null);
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const [
          'jpg',
          'jpeg',
          'png',
          'gif',
          'webp',
          'heic',
          'mp3',
          'm4a',
          'aac',
          'wav',
          'mp4',
          'mov',
          'webm',
          'mkv',
          '3gp',
        ],
      );
      if (!mounted || picked == null) return;
      final type = contentTypeFor(picked.name, null);
      if (mediaKind(type) == null) {
        setState(() => _status = 'Choose an image, an audio file, or a video.');
        return;
      }
      await _sendBytes(
        filename: picked.name,
        contentType: type,
        length: await picked.length(),
        read: picked.readAsBytes,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _status = 'Choose an image, an audio file, or a video.');
    }
  }

  Future<void> _recordVideo() async {
    if (_busy || _recording) return;
    setState(() => _status = null);
    try {
      final file = await _picker.pickVideo(source: ImageSource.camera);
      if (!mounted || file == null) return;
      await _sendXFile(file, fallbackName: 'video.mp4');
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _status = 'Allow the camera and microphone to record a video.',
      );
    }
  }

  Future<void> _onAction() async {
    if (_recording) {
      await _stopRecording();
      return;
    }
    if (_canSend) {
      await _send();
      return;
    }
    await _startRecording();
  }

  Future<void> _startRecording() async {
    if (_busy) return;
    final recorder = _recorder ??= AudioRecorder();
    try {
      final allowed = await recorder.hasPermission();
      if (!mounted) return;
      if (!allowed) {
        setState(
          () => _status = 'Allow the microphone to record a voice message.',
        );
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
      setState(() {
        _recording = true;
        _status = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _status = 'Allow the microphone to record a voice message.',
      );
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
    if (path == null || path.isEmpty) return;
    await _sendXFile(
      XFile(path, mimeType: 'audio/mp4', name: 'voice.m4a'),
      fallbackName: 'voice.m4a',
    );
  }

  Future<void> _sendXFile(XFile file, {required String fallbackName}) async {
    final name = file.name.isEmpty ? fallbackName : file.name;
    await _sendBytes(
      filename: name,
      contentType: contentTypeFor(name, file.mimeType),
      length: await file.length(),
      read: file.readAsBytes,
    );
  }

  Future<void> _sendBytes({
    required String filename,
    required String contentType,
    required int? length,
    required Future<List<int>> Function() read,
  }) async {
    if (mediaKind(contentType) == null) {
      setState(() => _status = 'Choose an image, an audio file, or a video.');
      return;
    }
    if (length != null && length > _maxFileBytes) {
      setState(() => _status = 'That file is too large to store.');
      return;
    }
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final bytes = await read();
      if (bytes.length > _maxFileBytes) {
        throw const ChatException('That file is too large to store.');
      }
      await widget.store.sendFile(
        widget.conversationId,
        bytes: bytes,
        filename: filename,
        contentType: contentType,
      );
    } on ChatException catch (error) {
      if (!mounted) return;
      setState(() => _status = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = _FairleadColors(Theme.of(context).brightness);

    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final conversation = widget.store.byId(widget.conversationId);
        final actionLabel = _recording
            ? 'Stop'
            : _canSend
            ? 'Send'
            : 'Record a voice message';

        return Scaffold(
          backgroundColor: colors.background,
          appBar: AppBar(
            backgroundColor: colors.background,
            foregroundColor: colors.text,
            elevation: 0,
            scrolledUnderElevation: 0,
            titleSpacing: 0,
            shape: Border(bottom: BorderSide(color: colors.line)),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  conversation.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
                Text(
                  conversation.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          body: Column(
            children: [
              if (_status != null)
                Container(
                  width: double.infinity,
                  color: colors.statusBackground,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Text(
                    _status!,
                    style: TextStyle(color: colors.statusText, fontSize: 13),
                  ),
                ),
              Expanded(child: _threadBody(colors, conversation)),
              SizedBox(
                height: 20,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      _recording ? 'Recording…' : '',
                      style: TextStyle(color: colors.muted, fontSize: 12),
                    ),
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.line)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    child: Row(
                      children: [
                        Expanded(child: _composerField(colors)),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: actionLabel,
                          child: Material(
                            color: colors.mine,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: _busy ? null : _onAction,
                              child: SizedBox(
                                width: 44,
                                height: 44,
                                child: Icon(
                                  _recording
                                      ? Icons.stop_rounded
                                      : _canSend
                                      ? Icons.arrow_upward
                                      : Icons.mic_none,
                                  color: colors.mineText,
                                  size: 22,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _composerField(_FairleadColors colors) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.composer,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: _canSend || _recording ? colors.mine : colors.line,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _composer,
                  enabled: !_busy && !_recording,
                  maxLength: 4000,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 14,
                    height: 1.4,
                  ),
                  cursorColor: colors.mine,
                  cursorWidth: 1.5,
                  buildCounter: (
                    context, {
                    required currentLength,
                    required isFocused,
                    maxLength,
                  }) => null,
                  decoration: InputDecoration(
                    hintText: 'Message',
                    hintStyle: TextStyle(color: colors.muted, fontSize: 14),
                    filled: false,
                    fillColor: Colors.transparent,
                    isCollapsed: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Attach a file',
                onPressed: _busy || _recording ? null : _attach,
                icon: const Icon(Icons.attach_file, size: 20),
                color: colors.muted,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                padding: EdgeInsets.zero,
              ),
              IconButton(
                tooltip: 'Record a video',
                onPressed: _busy || _recording ? null : _recordVideo,
                icon: const Icon(Icons.photo_camera_outlined, size: 20),
                color: _recording ? colors.mine : colors.muted,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _threadBody(_FairleadColors colors, Conversation conversation) {
    if (!conversation.messagesReady) {
      final error = widget.store.error;
      if (error != null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              error,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.statusText, fontSize: 14),
            ),
          ),
        );
      }
      return Center(child: CircularProgressIndicator(color: colors.mine));
    }

    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.all(12),
      itemCount: conversation.messages.length,
      itemBuilder: (context, index) {
        final message =
            conversation.messages[conversation.messages.length - 1 - index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _FairleadMessage(message: message, colors: colors),
        );
      },
    );
  }
}

class _FairleadColors {
  _FairleadColors(Brightness brightness) : dark = brightness == Brightness.dark;

  final bool dark;

  Color get background => dark ? const Color(0xFF0F172A) : Colors.white;
  Color get text => dark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
  Color get muted => dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
  Color get line => dark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
  Color get mine => dark ? const Color(0xFF2DD4BF) : const Color(0xFF0F766E);
  Color get mineText => dark ? const Color(0xFF042F2E) : Colors.white;
  Color get theirs => dark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
  Color get composer =>
      dark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
  Color get statusBackground =>
      dark ? const Color(0xFF450A0A) : const Color(0xFFFEF2F2);
  Color get statusText =>
      dark ? const Color(0xFFFECACA) : const Color(0xFF991B1B);
}

class _FairleadMessage extends StatelessWidget {
  const _FairleadMessage({required this.message, required this.colors});

  final Message message;
  final _FairleadColors colors;

  @override
  Widget build(BuildContext context) {
    final isMine = message.isMine;
    final bubble = isMine ? colors.mine : colors.theirs;
    final foreground = isMine ? colors.mineText : colors.text;
    final visibleFiles = message.files
        .where((file) => !file.isDeleted)
        .toList();

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bubble,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var index = 0; index < visibleFiles.length; index++) ...[
                  if (index > 0) const SizedBox(height: 6),
                  _FairleadMedia(
                    file: visibleFiles[index],
                    color: foreground,
                    label: message.text.isNotEmpty ? message.text : 'Image',
                  ),
                ],
                if (message.text.isNotEmpty) ...[
                  if (visibleFiles.isNotEmpty) const SizedBox(height: 6),
                  Text(
                    message.text,
                    style: TextStyle(
                      color: foreground,
                      fontSize: 15,
                      height: 1.35,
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

class _FairleadMedia extends StatelessWidget {
  const _FairleadMedia({
    required this.file,
    required this.color,
    required this.label,
  });

  final ChatFile file;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    if (file.url.isEmpty) {
      return Text(
        mediaLabel(file.type),
        style: TextStyle(color: color, fontSize: 14),
      );
    }
    return switch (file.type) {
      'image' => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          file.url,
          height: 180,
          width: double.infinity,
          fit: BoxFit.cover,
          semanticLabel: label,
          errorBuilder: (context, error, stackTrace) =>
              Text('Image', style: TextStyle(color: color, fontSize: 14)),
        ),
      ),
      'audio' => _VoiceNote(url: file.url, color: color),
      'video' => _VideoNote(url: file.url, color: color),
      _ => Text(
        mediaLabel(file.type),
        style: TextStyle(color: color, fontSize: 14),
      ),
    };
  }
}

class _VoiceNote extends StatefulWidget {
  const _VoiceNote({required this.url, required this.color});

  final String url;
  final Color color;

  @override
  State<_VoiceNote> createState() => _VoiceNoteState();
}

class _VoiceNoteState extends State<_VoiceNote> {
  final AudioPlayer _player = AudioPlayer();
  var _failed = false;
  var _playing = false;
  StreamSubscription<PlayerState>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = _player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() => _playing = state.playing);
    });
    _player.setUrl(widget.url).catchError((Object _) {
      if (mounted) setState(() => _failed = true);
      return null;
    });
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Text(
        'Voice recording',
        style: TextStyle(color: widget.color, fontSize: 14),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: _playing ? 'Pause' : 'Play',
          onPressed: () {
            if (_playing) {
              _player.pause();
            } else {
              _player.play();
            }
          },
          icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
          color: widget.color,
          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
          padding: EdgeInsets.zero,
        ),
        Text(
          'Voice recording',
          style: TextStyle(color: widget.color, fontSize: 14),
        ),
      ],
    );
  }
}

class _VideoNote extends StatefulWidget {
  const _VideoNote({required this.url, required this.color});

  final String url;
  final Color color;

  @override
  State<_VideoNote> createState() => _VideoNoteState();
}

class _VideoNoteState extends State<_VideoNote> {
  late final VideoPlayerController _controller;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _controller.addListener(() {
      if (mounted) setState(() {});
    });
    _controller
        .initialize()
        .then((_) {
          if (mounted) setState(() {});
        })
        .catchError((Object _) {
          if (mounted) setState(() => _failed = true);
        });
  }

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed || !_controller.value.isInitialized) {
      return Text('Video', style: TextStyle(color: widget.color, fontSize: 14));
    }
    final aspect = _controller.value.aspectRatio == 0
        ? 16 / 9
        : _controller.value.aspectRatio;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 180),
        child: AspectRatio(
          aspectRatio: aspect,
          child: Stack(
            alignment: Alignment.center,
            children: [
              VideoPlayer(_controller),
              IconButton(
                tooltip: _controller.value.isPlaying ? 'Pause' : 'Play',
                onPressed: () {
                  if (_controller.value.isPlaying) {
                    _controller.pause();
                  } else {
                    _controller.play();
                  }
                },
                color: Colors.white,
                icon: Icon(
                  _controller.value.isPlaying ? Icons.pause : Icons.play_arrow,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
