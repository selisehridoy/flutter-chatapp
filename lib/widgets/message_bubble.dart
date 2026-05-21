import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/chat_message.dart';

class MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool isMe;
  final String? myUserId;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final Future<void> Function(String emoji)? onReact;

  const MessageBubble({
    super.key,
    required this.message,
    required this.isMe,
    this.myUserId,
    this.onEdit,
    this.onDelete,
    this.onReact,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final timeStr = DateFormat('h:mm a').format(message.timestamp);
    const sentBubble = Color(0xFFDCF8C6);
    final reactionCounts = _reactionCounts(message.reaction);
    final myReaction = myUserId == null
        ? null
        : message.reaction[myUserId] as String?;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Column(
        crossAxisAlignment:
            isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (!isMe)
            Padding(
              padding: const EdgeInsets.only(left: 12, bottom: 2),
              child: Text(
                message.senderId,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Row(
            mainAxisAlignment:
                isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
            children: [
              if (!isMe) const SizedBox(width: 8),
              Flexible(
                child: MouseRegion(
                  cursor: (onReact != null || onEdit != null || onDelete != null)
                      ? SystemMouseCursors.click
                      : MouseCursor.defer,
                  child: GestureDetector(
                    onTap: onReact != null ||
                            (isMe && (onEdit != null || onDelete != null))
                        ? () => _showActions(
                              context,
                              includeEditDelete:
                                  isMe && (onEdit != null || onDelete != null),
                            )
                        : null,
                    onLongPress: onReact != null
                        ? () => _showActions(
                              context,
                              includeEditDelete:
                                  isMe && (onEdit != null || onDelete != null),
                            )
                        : (isMe && (onEdit != null || onDelete != null)
                            ? () => _showActions(
                                  context,
                                  includeEditDelete: true,
                                )
                            : null),
                    onDoubleTap: onReact != null
                        ? () => onReact?.call('❤️')
                        : (isMe && (onEdit != null || onDelete != null)
                            ? () => _showActions(
                                  context,
                                  includeEditDelete: true,
                                )
                            : null),
                    child: Container(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.of(context).size.width * 0.78,
                    ),
                    decoration: BoxDecoration(
                      color: isMe ? sentBubble : Colors.white,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(10),
                        topRight: const Radius.circular(10),
                        bottomLeft: Radius.circular(isMe ? 10 : 2),
                        bottomRight: Radius.circular(isMe ? 2 : 10),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          message.content,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: message.messageType == 'deleted'
                                ? Colors.black45
                                : Colors.black87,
                            fontStyle: message.messageType == 'deleted'
                                ? FontStyle.italic
                                : FontStyle.normal,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (message.isEdited && message.messageType != 'deleted')
                              Text(
                                'edited · ',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: Colors.black54,
                                  fontSize: 10,
                                ),
                              ),
                            Text(
                              timeStr,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: Colors.black54,
                                fontSize: 10,
                              ),
                            ),
                            if (isMe) ...[
                              const SizedBox(width: 3),
                              Icon(
                                _statusIcon(message),
                                size: 14,
                                color: _statusColor(message),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                    ),
                  ),
                ),
              ),
              if (isMe) const SizedBox(width: 8),
            ],
          ),
          if (reactionCounts.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(
                top: 3,
                left: isMe ? 0 : 28,
                right: isMe ? 28 : 0,
              ),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                alignment: isMe ? WrapAlignment.end : WrapAlignment.start,
                children: reactionCounts.entries.map((entry) {
                  final emoji = entry.key;
                  final count = entry.value;
                  final highlighted = myReaction == emoji;
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: highlighted
                          ? theme.colorScheme.primaryContainer
                          : Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: highlighted
                            ? theme.colorScheme.primary.withValues(alpha: 0.4)
                            : Colors.black.withValues(alpha: 0.1),
                      ),
                    ),
                    child: Text(
                      '$emoji $count',
                      style: theme.textTheme.labelSmall,
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }

  IconData _statusIcon(ChatMessage message) {
    if (message.isSeen || message.seenBy.length > 1) {
      return Icons.done_all;
    }
    if (message.deliveredTo.length > 1) {
      return Icons.done_all;
    }
    return Icons.done;
  }

  Color _statusColor(ChatMessage message) {
    if (message.isSeen || message.seenBy.length > 1) {
      return const Color(0xFF53BDEB);
    }
    return Colors.black45;
  }

  Map<String, int> _reactionCounts(Map<String, dynamic> reactionMap) {
    final counts = <String, int>{};
    for (final value in reactionMap.values) {
      final emoji = value?.toString().trim() ?? '';
      if (emoji.isEmpty) continue;
      counts[emoji] = (counts[emoji] ?? 0) + 1;
    }
    return counts;
  }

  void _showActions(BuildContext context, {required bool includeEditDelete}) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onReact != null && message.messageType != 'deleted')
              ListTile(
                leading: const Icon(Icons.emoji_emotions_outlined),
                title: const Text('React'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _showReactionPicker(context);
                },
              ),
            if (includeEditDelete &&
                onEdit != null &&
                message.messageType != 'deleted')
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Edit message'),
                onTap: () {
                  Navigator.pop(ctx);
                  onEdit?.call();
                },
              ),
            if (includeEditDelete && onDelete != null)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Delete message'),
                onTap: () {
                  Navigator.pop(ctx);
                  onDelete?.call();
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showReactionPicker(BuildContext context) async {
    final reactions = ['👍', '❤️', '😂', '😮', '😢', '🙏', '🔥', '🎉'];
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: reactions.map((emoji) {
              return InkWell(
                onTap: () async {
                  Navigator.pop(ctx);
                  await onReact?.call(emoji);
                },
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.black.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Text(
                    emoji,
                    style: const TextStyle(fontSize: 24),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}
