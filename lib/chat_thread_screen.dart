import 'dart:async';

import 'package:flutter/material.dart';

import 'chat_api.dart';
import 'chat_store.dart';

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
  bool _canSend = false;
  Timer? _liveTimer;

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
    if (text.trim().isEmpty) return;
    _composer.clear();
    try {
      await widget.store.send(widget.conversationId, text);
    } on ChatException catch (error) {
      if (!mounted) return;
      _composer.text = text;
      _composer.selection = TextSelection.collapsed(offset: text.length);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final conversation = widget.store.byId(widget.conversationId);

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: conversation.color,
                  child: Text(
                    conversation.initials,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        conversation.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        conversation.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          body: Column(
            children: [
              Expanded(child: _threadBody(context, conversation)),
              Divider(height: 1, color: scheme.outlineVariant),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _composer,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: const InputDecoration(
                            hintText: 'Message',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        tooltip: 'Send',
                        onPressed: _canSend ? _send : null,
                        icon: const Icon(Icons.send_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _threadBody(BuildContext context, Conversation conversation) {
    if (!conversation.messagesReady) {
      final error = widget.store.error;
      if (error != null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              error,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(color: Theme.of(context).colorScheme.error),
            ),
          ),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }

    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: conversation.messages.length,
      itemBuilder: (context, index) {
        final message =
            conversation.messages[conversation.messages.length - 1 - index];
        final showSender =
            !message.isMine &&
            message.senderName.isNotEmpty &&
            message.senderName != conversation.title;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: _MessageBubble(message: message, showSender: showSender),
        );
      },
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message, required this.showSender});

  final Message message;
  final bool showSender;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isMine = message.isMine;
    final sender = message.senderName;
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(18),
      topRight: const Radius.circular(18),
      bottomLeft: Radius.circular(isMine ? 18 : 6),
      bottomRight: Radius.circular(isMine ? 6 : 18),
    );

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Column(
          crossAxisAlignment: isMine
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (showSender)
              Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 4),
                child: Text(
                  sender,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: isMine ? scheme.primary : scheme.surfaceContainerHigh,
                borderRadius: radius,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Text(
                  message.text,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: isMine ? scheme.onPrimary : scheme.onSurface,
                    height: 1.3,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              formatChatTime(message.sentAt),
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
