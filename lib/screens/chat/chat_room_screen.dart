import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'dart:math' as math;
import '../../models/chat_room.dart';
import '../../models/chat_message.dart';
import '../../models/chat_user.dart';
import '../../services/auth_service.dart';
import '../../services/chat_service.dart';
import '../../services/call_service.dart';
import '../../widgets/message_bubble.dart';
import '../../widgets/chat_input_bar.dart';
import '../call/audio_call_screen.dart';
import '../call/video_call_screen.dart';

class ChatRoomScreen extends StatefulWidget {
  final ChatRoom room;

  const ChatRoomScreen({super.key, required this.room});

  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen> {
  final ChatService _chatService = ChatService();
  final CallService _callService = CallService();
  final AuthService _authService = AuthService();
  final ScrollController _scrollController = ScrollController();
  int _lastMessageCount = 0;

  @override
  void initState() {
    super.initState();
    _chatService.openRoom(widget.room.id);
    _chatService.markMessagesSeen(widget.room.id);
  }

  Future<void> _startAudioCall(ChatRoom room) async {
    if (room.isGroup) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Audio call is available for direct chats only.')),
      );
      return;
    }

    final meId = _authService.currentUser?.uid;
    if (meId == null) return;
    final peerId = room.participants.firstWhere(
      (id) => id != meId,
      orElse: () => '',
    );
    if (peerId.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not identify call receiver.')),
      );
      return;
    }

    try {
      final call = await _callService.startAudioCall(
        calleeId: peerId,
        roomId: room.id,
      );
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AudioCallScreen(
            callId: call.id,
            peerUserId: peerId,
            isCaller: true,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to start call: $e')),
      );
    }
  }

  Future<void> _startVideoCall(ChatRoom room) async {
    if (room.isGroup) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Video call is available for direct chats only.')),
      );
      return;
    }

    final meId = _authService.currentUser?.uid;
    if (meId == null) return;
    final peerId = room.participants.firstWhere(
      (id) => id != meId,
      orElse: () => '',
    );
    if (peerId.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not identify call receiver.')),
      );
      return;
    }

    try {
      final call = await _callService.startVideoCall(
        calleeId: peerId,
        roomId: room.id,
      );
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => VideoCallScreen(
            callId: call.id,
            peerUserId: peerId,
            isCaller: true,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to start video call: $e')),
      );
    }
  }

  @override
  void dispose() {
    _chatService.setTyping(widget.room.id, false);
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage(String text) async {
    try {
      await _chatService.sendMessage(
        roomId: widget.room.id,
        content: text,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to send: $e')),
      );
    }
  }

  Future<void> _editMessage(ChatMessage message) async {
    final controller = TextEditingController(text: message.text);
    final updatedText = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit message'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 4,
          minLines: 1,
          decoration: const InputDecoration(
            hintText: 'Type updated message',
          ),
          onSubmitted: (_) => Navigator.pop(ctx, controller.text.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (updatedText == null || updatedText.trim().isEmpty || !mounted) return;
    try {
      await _chatService.editMessage(
        roomId: widget.room.id,
        messageId: message.id,
        newText: updatedText,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Message updated')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to edit message: $e')),
      );
    }
  }

  Future<void> _deleteMessage(ChatMessage message) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete message?'),
        content: const Text('This message will be deleted for everyone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;
    try {
      await _chatService.deleteMessage(
        roomId: widget.room.id,
        messageId: message.id,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Message deleted')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to delete message: $e')),
      );
    }
  }

  Future<void> _reactToMessage(ChatMessage message, String emoji) async {
    try {
      await _chatService.reactToMessage(
        roomId: widget.room.id,
        messageId: message.id,
        emoji: emoji,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to react: $e')),
      );
    }
  }

  Future<void> _addMembersToGroup() async {
    final room = await _chatService.getRoomById(widget.room.id) ?? widget.room;
    final me = _authService.currentUser;
    if (!room.isGroup) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Members can only be added to groups.')),
      );
      return;
    }
    if (me == null) return;
    if (room.admins.isNotEmpty && !room.admins.contains(me.uid)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Only group admins can add members.')),
      );
      return;
    }
    if (!mounted) return;

    final selectedUsers = await showModalBottomSheet<List<ChatUser>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final selectedIds = <String>{};
        List<ChatUser> availableUsers = [];

        return StatefulBuilder(
          builder: (context, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const ListTile(
                      title: Text(
                        'Add members',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Flexible(
                      child: StreamBuilder<List<ChatUser>>(
                        stream: _chatService.getOtherUsers(),
                        builder: (context, snapshot) {
                          if (snapshot.connectionState == ConnectionState.waiting) {
                            return const Center(child: CircularProgressIndicator());
                          }

                          final users = (snapshot.data ?? [])
                              .where((u) => !room.participants.contains(u.uid))
                              .toList();
                          availableUsers = users;
                          if (users.isEmpty) {
                            return const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text('No more users to add'),
                              ),
                            );
                          }

                          return ListView.builder(
                            shrinkWrap: true,
                            itemCount: users.length,
                            itemBuilder: (context, index) {
                              final user = users[index];
                              final isSelected = selectedIds.contains(user.uid);
                              final initials =
                                  user.name.isNotEmpty ? user.name[0] : 'U';

                              return CheckboxListTile(
                                value: isSelected,
                                onChanged: (value) {
                                  setModalState(() {
                                    if (value == true) {
                                      selectedIds.add(user.uid);
                                    } else {
                                      selectedIds.remove(user.uid);
                                    }
                                  });
                                },
                                secondary: CircleAvatar(
                                  child: Text(initials.toUpperCase()),
                                ),
                                title: Text(user.name),
                                subtitle: Text(
                                  user.email,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () {
                          final selected = availableUsers
                              .where((u) => selectedIds.contains(u.uid))
                              .toList();
                          Navigator.pop(context, selected);
                        },
                        child: const Text('Add selected'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (selectedUsers == null || selectedUsers.isEmpty || !mounted) return;

    try {
      await _chatService.addMembersToGroup(
        roomId: widget.room.id,
        users: selectedUsers,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${selectedUsers.length} member(s) added')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to add members: $e')),
      );
    }
  }

  Future<void> _showMembersList() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: StreamBuilder<ChatRoom?>(
              stream: _chatService.streamRoom(widget.room.id),
              builder: (context, snapshot) {
                final room = snapshot.data ?? widget.room;
                final participants = room.participants;
                final meId = _authService.currentUser?.uid;
                final isCurrentUserAdmin =
                    meId != null &&
                    (room.admins.contains(meId) || room.createdBy == meId);

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      title: Text(
                        room.isGroup ? 'Group members' : 'Chat participants',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text('${participants.length} member(s)'),
                    ),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: participants.length,
                        itemBuilder: (context, index) {
                          final uid = participants[index];
                          return StreamBuilder<ChatUser?>(
                            stream: _chatService.streamUserById(uid),
                            builder: (context, userSnap) {
                              final user = userSnap.data;
                              final name = user?.name ?? 'Unknown user';
                              final email = user?.email ?? '';
                              final initials =
                                  name.isNotEmpty ? name[0].toUpperCase() : 'U';
                              final isAdmin = room.admins.contains(uid);
                              final status = user == null
                                  ? 'offline'
                                  : (user.isOnline ? 'online' : 'offline');
                              final canPromote =
                                  isCurrentUserAdmin && uid != meId && !isAdmin;
                              final canRemove =
                                  isCurrentUserAdmin && uid != meId;
                              final hasActions = canPromote || canRemove;

                              return ListTile(
                                leading: CircleAvatar(child: Text(initials)),
                                title: Row(
                                  children: [
                                    Expanded(child: Text(name)),
                                    if (isAdmin)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(8),
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primaryContainer,
                                        ),
                                        child: Text(
                                          'admin',
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                  ],
                                ),
                                subtitle: Text(
                                  email.isNotEmpty ? '$email • $status' : status,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: room.isGroup && hasActions
                                    ? PopupMenuButton<String>(
                                        onSelected: (value) async {
                                          final messenger =
                                              ScaffoldMessenger.of(context);
                                          try {
                                            if (value == 'make_admin') {
                                              await _chatService.makeAdmin(
                                                roomId: room.id,
                                                targetUserId: uid,
                                              );
                                              if (!context.mounted) return;
                                              messenger.showSnackBar(
                                                const SnackBar(
                                                  content: Text('Member promoted to admin'),
                                                ),
                                              );
                                            } else if (value == 'remove_member') {
                                              await _chatService.removeMember(
                                                roomId: room.id,
                                                targetUserId: uid,
                                              );
                                              if (!context.mounted) return;
                                              messenger.showSnackBar(
                                                const SnackBar(
                                                  content: Text('Member removed'),
                                                ),
                                              );
                                            }
                                          } catch (e) {
                                            if (!context.mounted) return;
                                            messenger.showSnackBar(
                                              SnackBar(content: Text('Action failed: $e')),
                                            );
                                          }
                                        },
                                        itemBuilder: (_) => [
                                          if (canPromote)
                                            const PopupMenuItem(
                                              value: 'make_admin',
                                              child: Text('Make admin'),
                                            ),
                                          if (canRemove)
                                            const PopupMenuItem(
                                              value: 'remove_member',
                                              child: Text('Remove member'),
                                            ),
                                        ],
                                      )
                                    : null,
                              );
                            },
                          );
                        },
                      ),
                    ),
                    if (room.isGroup && room.participants.contains(meId))
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final navigator = Navigator.of(context);
                              final messenger = ScaffoldMessenger.of(context);
                              final confirm = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Leave group?'),
                                  content: const Text(
                                    'You will no longer receive messages from this group.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(ctx, false),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('Leave'),
                                    ),
                                  ],
                                ),
                              );

                              if (confirm != true) return;
                              try {
                                await _chatService.leaveGroup(room.id);
                                if (!context.mounted) return;
                                navigator.pop(); // close members sheet
                                navigator.pop(); // leave chat room screen
                              } catch (e) {
                                if (!context.mounted) return;
                                messenger.showSnackBar(
                                  SnackBar(content: Text('Failed to leave group: $e')),
                                );
                              }
                            },
                            icon: const Icon(Icons.exit_to_app),
                            label: const Text('Leave group'),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final me = _authService.currentUser;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: StreamBuilder<ChatRoom?>(
          stream: _chatService.streamRoom(widget.room.id),
          builder: (context, snapshot) {
            final room = snapshot.data ?? widget.room;
            final hasTypingOther = room.typingUsers.any((id) => id != me?.uid);
            final otherUserId = room.participants.firstWhere(
              (id) => id != me?.uid,
              orElse: () => '',
            );

            if (room.isGroup) {
              final memberIds = room.participants.where((id) => id != me?.uid).toList();
              return StreamBuilder<List<ChatUser>>(
                stream: _chatService.streamUsersByIds(memberIds),
                builder: (context, usersSnap) {
                  final users = usersSnap.data ?? const <ChatUser>[];
                  final typingUsers = users
                      .where((u) => room.typingUsers.contains(u.uid))
                      .toList();
                  final subtitle = typingUsers.isNotEmpty
                      ? _groupTypingText(typingUsers)
                      : 'group chat';
                  return _buildAppBarTitle(
                    title: room.name,
                    subtitle: subtitle,
                  );
                },
              );
            }

            return StreamBuilder<ChatUser?>(
              stream: otherUserId.isEmpty
                  ? Stream.value(null)
                  : _chatService.streamUserById(otherUserId),
              builder: (context, userSnap) {
                final otherUser = userSnap.data;
                final title = otherUser?.name.isNotEmpty == true
                    ? otherUser!.name
                    : room.name;
                final subtitle = hasTypingOther
                    ? 'typing...'
                    : _presenceText(otherUser, false);
                return _buildAppBarTitle(
                  title: title,
                  subtitle: subtitle,
                );
              },
            );
          },
        ),
        actions: [
          StreamBuilder<ChatRoom?>(
            stream: _chatService.streamRoom(widget.room.id),
            builder: (context, snapshot) {
              final room = snapshot.data ?? widget.room;
              if (!room.isGroup) return const SizedBox.shrink();
              return IconButton(
                tooltip: 'View members',
                onPressed: _showMembersList,
                icon: const Icon(Icons.group_outlined),
              );
            },
          ),
          StreamBuilder<ChatRoom?>(
            stream: _chatService.streamRoom(widget.room.id),
            builder: (context, snapshot) {
              final room = snapshot.data ?? widget.room;
              if (!room.isGroup) return const SizedBox.shrink();
              return IconButton(
                tooltip: 'Add member',
                onPressed: _addMembersToGroup,
                icon: const Icon(Icons.person_add_alt_1_outlined),
              );
            },
          ),
          StreamBuilder<ChatRoom?>(
            stream: _chatService.streamRoom(widget.room.id),
            builder: (context, snapshot) {
              final room = snapshot.data ?? widget.room;
              return IconButton(
                tooltip: 'Video call',
                onPressed: () => _startVideoCall(room),
                icon: const Icon(Icons.videocam_outlined),
              );
            },
          ),
          const SizedBox(width: 12),
          StreamBuilder<ChatRoom?>(
            stream: _chatService.streamRoom(widget.room.id),
            builder: (context, snapshot) {
              final room = snapshot.data ?? widget.room;
              return IconButton(
                tooltip: 'Audio call',
                onPressed: () => _startAudioCall(room),
                icon: const Icon(Icons.call_outlined),
              );
            },
          ),
          const SizedBox(width: 12),
          const Icon(Icons.more_vert),
          const SizedBox(width: 8),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFEDE5DA),
          gradient: LinearGradient(
            colors: [
              theme.colorScheme.primary.withValues(alpha: 0.04),
              const Color(0xFFEDE5DA),
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: StreamBuilder<List<ChatMessage>>(
                stream: _chatService.getMessages(widget.room.id),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  if (snapshot.hasError) {
                    return Center(
                      child: Text(
                        'Could not load messages',
                        style: theme.textTheme.bodyMedium,
                      ),
                    );
                  }

                  final messages = snapshot.data ?? [];
                  if (messages.length > _lastMessageCount) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      _scrollToBottom();
                    });
                  }
                  if (messages.isNotEmpty) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      _chatService.openRoom(widget.room.id);
                      _chatService.markMessagesSeen(widget.room.id);
                    });
                  }
                  _lastMessageCount = messages.length;

                  if (messages.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.chat_bubble_outline,
                            size: 64,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'No messages yet',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Send the first message!',
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  return ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final message = messages[index];
                      final isMe = message.senderId == _authService.currentUser?.uid;
                      return MessageBubble(
                        message: message,
                        isMe: isMe,
                        myUserId: _authService.currentUser?.uid,
                        onEdit: isMe ? () => _editMessage(message) : null,
                        onDelete: isMe ? () => _deleteMessage(message) : null,
                        onReact: (emoji) => _reactToMessage(message, emoji),
                      );
                    },
                  );
                },
              ),
            ),
            StreamBuilder<ChatRoom?>(
              stream: _chatService.streamRoom(widget.room.id),
              builder: (context, snapshot) {
                final room = snapshot.data ?? widget.room;
                final showTyping = room.typingUsers.any((id) => id != me?.uid);
                if (!room.isGroup) {
                  return AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: showTyping
                        ? const Padding(
                            key: ValueKey('typing-bubble'),
                            padding: EdgeInsets.only(left: 12, right: 12, bottom: 6),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: _TypingIndicatorBubble(),
                            ),
                          )
                        : const SizedBox.shrink(key: ValueKey('typing-hidden')),
                  );
                }

                final memberIds =
                    room.participants.where((id) => id != me?.uid).toList();
                return StreamBuilder<List<ChatUser>>(
                  stream: _chatService.streamUsersByIds(memberIds),
                  builder: (context, usersSnap) {
                    final users = usersSnap.data ?? const <ChatUser>[];
                    final typingUsers = users
                        .where((u) => room.typingUsers.contains(u.uid))
                        .toList();
                    final typingText = typingUsers.isNotEmpty
                        ? _groupTypingText(typingUsers)
                        : null;

                    return AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: typingText != null
                          ? Padding(
                              key: const ValueKey('typing-bubble-group'),
                              padding:
                                  const EdgeInsets.only(left: 12, right: 12, bottom: 6),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: _TypingIndicatorBubble(label: typingText),
                              ),
                            )
                          : const SizedBox.shrink(
                              key: ValueKey('typing-hidden-group'),
                            ),
                    );
                  },
                );
              },
            ),
            ChatInputBar(
              onSend: _sendMessage,
              onTypingChanged: (typing) {
                _chatService.setTyping(widget.room.id, typing);
              },
            ),
          ],
        ),
      ),
    );
  }

  String _presenceText(ChatUser? user, bool isGroup) {
    if (isGroup) return 'group chat';
    if (user == null) return 'offline';
    if (user.isOnline) return 'online';
    if (user.lastSeen == null) return 'offline';
    return 'last seen ${_formatLastSeen(user.lastSeen!)}';
  }

  String _formatLastSeen(DateTime dt) {
    final now = DateTime.now();
    final local = dt.toLocal();
    final sameDay = now.year == local.year &&
        now.month == local.month &&
        now.day == local.day;
    if (sameDay) {
      return 'today at ${DateFormat('h:mm a').format(local)}';
    }
    return DateFormat('d MMM, h:mm a').format(local);
  }

  Widget _buildAppBarTitle({
    required String title,
    required String subtitle,
  }) {
    final theme = Theme.of(context);
    return Row(
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: Colors.white24,
          child: Text(
            title.isNotEmpty ? title[0].toUpperCase() : 'C',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title),
            Text(
              subtitle,
              style: theme.textTheme.labelSmall?.copyWith(
                color: Colors.white70,
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _groupTypingText(List<ChatUser> typingUsers) {
    if (typingUsers.isEmpty) return 'group chat';
    if (typingUsers.length == 1) return '${typingUsers.first.name} is typing...';
    if (typingUsers.length == 2) {
      return '${typingUsers[0].name} and ${typingUsers[1].name} are typing...';
    }
    return '${typingUsers[0].name} and ${typingUsers.length - 1} others are typing...';
  }
}

class _TypingIndicatorBubble extends StatefulWidget {
  final String? label;

  const _TypingIndicatorBubble({this.label});

  @override
  State<_TypingIndicatorBubble> createState() => _TypingIndicatorBubbleState();
}

class _TypingIndicatorBubbleState extends State<_TypingIndicatorBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ...List.generate(3, (index) {
                final phase = _controller.value * 2 * math.pi - (index * 0.7);
                final dy = math.sin(phase) * 3;
                final opacity = 0.45 + ((math.sin(phase) + 1) / 2) * 0.55;

                return Padding(
                  padding: EdgeInsets.only(right: index == 2 ? 0 : 4),
                  child: Transform.translate(
                    offset: Offset(0, -dy),
                    child: Opacity(
                      opacity: opacity,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: Color(0xFF6B6B6B),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                );
              }),
              if (widget.label != null) ...[
                const SizedBox(width: 8),
                Text(
                  widget.label!,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: const Color(0xFF5C5C5C),
                        fontWeight: FontWeight.w500,
                      ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
