import 'package:flutter/material.dart';
import 'dart:async';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';

class ChatInputBar extends StatefulWidget {
  final Future<void> Function(String text) onSend;
  final ValueChanged<bool>? onTypingChanged;

  const ChatInputBar({
    super.key,
    required this.onSend,
    this.onTypingChanged,
  });

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  final _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _hasText = false;
  bool _sending = false;
  bool _isTypingActive = false;
  bool _showEmojiPicker = false;
  Timer? _typingTimer;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final hasText = _controller.text.trim().isNotEmpty;
      if (hasText != _hasText) {
        setState(() => _hasText = hasText);
      }
      _handleTypingState(hasText);
    });
  }

  @override
  void dispose() {
    _stopTyping();
    _typingTimer?.cancel();
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _toggleEmojiPicker() {
    if (_showEmojiPicker) {
      setState(() => _showEmojiPicker = false);
      _focusNode.requestFocus();
    } else {
      _focusNode.unfocus();
      setState(() => _showEmojiPicker = true);
    }
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;

    setState(() => _sending = true);
    try {
      await widget.onSend(text);
      _controller.clear();
      _stopTyping();
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  void _handleTypingState(bool hasText) {
    if (!hasText) {
      _stopTyping();
      return;
    }

    if (!_isTypingActive) {
      _isTypingActive = true;
      widget.onTypingChanged?.call(true);
    }

    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 3), () {
      _stopTyping();
    });
  }

  void _stopTyping() {
    _typingTimer?.cancel();
    if (_isTypingActive) {
      _isTypingActive = false;
      widget.onTypingChanged?.call(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canSend = _hasText && !_sending;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: EdgeInsets.only(
            left: 8,
            right: 8,
            top: 6,
            bottom: MediaQuery.of(context).padding.bottom + 6,
          ),
          decoration: const BoxDecoration(
            color: Color(0xFFF0EFEA),
          ),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(26),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 4),
                      IconButton(
                        onPressed: _toggleEmojiPicker,
                        icon: Icon(
                          _showEmojiPicker
                              ? Icons.keyboard_outlined
                              : Icons.emoji_emotions_outlined,
                        ),
                        color: Colors.grey.shade600,
                      ),
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _focusNode,
                          textInputAction: TextInputAction.send,
                          maxLines: 5,
                          minLines: 1,
                          decoration: const InputDecoration(
                            hintText: 'Message',
                            border: InputBorder.none,
                            isCollapsed: true,
                          ),
                          onTap: () {
                            if (_showEmojiPicker) {
                              setState(() => _showEmojiPicker = false);
                            }
                          },
                          onSubmitted: _hasText ? (_) => _send() : null,
                        ),
                      ),
                      IconButton(
                        onPressed: () {},
                        icon: const Icon(Icons.attach_file),
                        color: Colors.grey.shade600,
                      ),
                      IconButton(
                        onPressed: () {},
                        icon: const Icon(Icons.camera_alt_outlined),
                        color: Colors.grey.shade600,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              CircleAvatar(
                radius: 24,
                backgroundColor: theme.colorScheme.primary,
                child: IconButton(
                  onPressed: canSend ? _send : null,
                  icon: _sending
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          canSend ? Icons.send_rounded : Icons.mic_rounded,
                          color: Colors.white,
                        ),
                ),
              ),
            ],
          ),
        ),
        if (_showEmojiPicker)
          EmojiPicker(
            textEditingController: _controller,
            config: Config(
              height: 280,
              checkPlatformCompatibility: true,
              emojiViewConfig: const EmojiViewConfig(
                columns: 8,
                emojiSizeMax: 28,
              ),
              categoryViewConfig: const CategoryViewConfig(),
              bottomActionBarConfig: const BottomActionBarConfig(),
              searchViewConfig: const SearchViewConfig(),
            ),
          ),
      ],
    );
  }
}
