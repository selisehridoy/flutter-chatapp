import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'dart:async';
import '../../services/auth_service.dart';
import '../../services/call_service.dart';
import '../../services/chat_service.dart';
import '../../models/chat_room.dart';
import '../../models/chat_user.dart';
import '../../models/call_session.dart';
import '../call/call_history_screen.dart';
import '../chat/chat_room_screen.dart';
import '../auth/login_screen.dart';
import '../call/audio_call_screen.dart';
import '../call/video_call_screen.dart';
import '../profile/profile_setup_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _authService = AuthService();
  final _chatService = ChatService();
  final _callService = CallService();
  bool _loggingOut = false;
  StreamSubscription<List<CallSession>>? _incomingCallSub;
  String? _activeIncomingCallId;

  @override
  void initState() {
    super.initState();
    _incomingCallSub = _callService.incomingRingingCalls().listen((calls) {
      if (!mounted || calls.isEmpty) return;
      final call = calls.first;
      if (_activeIncomingCallId == call.id) return;
      _activeIncomingCallId = call.id;
      _showIncomingCallDialog(call);
    });
  }

  @override
  void dispose() {
    _incomingCallSub?.cancel();
    super.dispose();
  }

  Future<void> _signOut() async {
    if (_loggingOut) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('You will need to log in again to continue.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() => _loggingOut = true);
    try {
      await _authService.signOut();
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to sign out. Please try again.')),
      );
    } finally {
      if (mounted) {
        setState(() => _loggingOut = false);
      }
    }
  }

  Future<void> _createRoom() async {
    final nameController = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Chat Room'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Room name',
            hintText: 'e.g. General Chat',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (value) => Navigator.pop(ctx, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, nameController.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (name != null && name.isNotEmpty) {
      try {
        await _chatService.createRoom(name);
      } catch (e) {
        if (mounted) {
          final message = _mapCreateRoomError(e);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
        }
      }
    }
  }

  String _mapCreateRoomError(Object error) {
    if (error is FirebaseAuthException &&
        error.code == 'not-authenticated') {
      return 'Session expired. Please log in again.';
    }

    if (error is FirebaseException) {
      switch (error.code) {
        case 'permission-denied':
          return 'Permission denied. Check Firestore security rules.';
        case 'invalid-argument':
          return 'Please enter a valid room name.';
        case 'unavailable':
          return 'Network unavailable. Please try again.';
        default:
          return error.message ?? 'Failed to create room.';
      }
    }

    return 'Failed to create room. Please try again.';
  }

  Future<void> _startDirectMessage() async {
    final selected = await showModalBottomSheet<ChatUser>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ListTile(
                  title: Text(
                    'Start new chat',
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

                      final users = snapshot.data ?? [];
                      if (users.isEmpty) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('No users found'),
                          ),
                        );
                      }

                      return ListView.builder(
                        shrinkWrap: true,
                        itemCount: users.length,
                        itemBuilder: (context, index) {
                          final user = users[index];
                          final initials = user.name.isNotEmpty
                              ? user.name[0].toUpperCase()
                              : 'U';

                          return ListTile(
                            onTap: () => Navigator.pop(context, user),
                            leading: CircleAvatar(child: Text(initials)),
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
              ],
            ),
          ),
        );
      },
    );

    if (selected == null || !mounted) return;

    try {
      final room = await _chatService.createOrGetDirectRoom(selected);
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ChatRoomScreen(room: room)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to start chat: $e')),
      );
    }
  }

  Future<void> _showIncomingCallDialog(CallSession call) async {
    final callerName = await _chatService.getUserName(call.callerId);
    if (!mounted) return;
    final isVideo = call.type == 'video';

    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(isVideo ? 'Incoming video call' : 'Incoming audio call'),
        content: Text('$callerName is calling you.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Decline'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Accept'),
          ),
        ],
      ),
    );

    try {
      if (accepted == true) {
        await _callService.acceptCall(call.id);
        if (!mounted) return;
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => isVideo
                ? VideoCallScreen(
                    callId: call.id,
                    peerUserId: call.callerId,
                    isCaller: false,
                  )
                : AudioCallScreen(
                    callId: call.id,
                    peerUserId: call.callerId,
                    isCaller: false,
                  ),
          ),
        );
      } else {
        await _callService.rejectCall(call.id);
      }
    } catch (_) {
      // Ignore failures and keep UI responsive.
    } finally {
      if (mounted && _activeIncomingCallId == call.id) {
        _activeIncomingCallId = null;
      }
    }
  }

  Future<void> _deleteChatFromMyList(ChatRoom room) async {
    final noun = room.isGroup ? 'group chat' : 'conversation';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete from chat list?'),
        content: Text(
          'This $noun will be removed only for you. Other users will still see it.',
        ),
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

    if (confirmed != true || !mounted) return;

    try {
      await _chatService.deleteChatForMe(room.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chat removed from your list')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to delete chat: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'MNEChat',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Call history',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => CallHistoryScreen()),
              );
            },
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            onPressed: _startDirectMessage,
            icon: const Icon(Icons.chat_bubble_outline_rounded),
          ),
          PopupMenuButton<String>(
            enabled: !_loggingOut,
            onSelected: (value) {
              if (value == 'profile') {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ProfileSetupScreen()),
                );
              } else if (value == 'signout') {
                _signOut();
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'profile',
                child: Text('Profile'),
              ),
              const PopupMenuItem(
                value: 'signout',
                child: Text('Sign out'),
              ),
            ],
          ),
        ],
      ),
      body: StreamBuilder<List<ChatRoom>>(
        stream: _chatService.getRooms(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline, size: 48,
                      color: theme.colorScheme.error),
                  const SizedBox(height: 16),
                  Text('Something went wrong'),
                  TextButton(
                    onPressed: () => setState(() {}),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            );
          }

          final rooms = snapshot.data ?? [];

          if (rooms.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.forum_outlined, size: 64,
                      color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(height: 16),
                  Text(
                    'No chat rooms yet',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tap + to create the first room',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 90, top: 8),
            itemCount: rooms.length,
            itemBuilder: (context, index) {
              final room = rooms[index];
              return _RoomCard(
                room: room,
                currentUserId: _authService.currentUser?.uid,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ChatRoomScreen(room: room),
                    ),
                  );
                },
                onDeleteForMe: () => _deleteChatFromMyList(room),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _createRoom,
        tooltip: 'Create Room',
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _RoomCard extends StatelessWidget {
  final ChatRoom room;
  final String? currentUserId;
  final VoidCallback onTap;
  final VoidCallback onDeleteForMe;
  final ChatService _chatService = ChatService();

  _RoomCard({
    required this.room,
    required this.currentUserId,
    required this.onTap,
    required this.onDeleteForMe,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final timeStr = room.lastMessageTime != null
        ? '${room.lastMessageTime!.hour}:${room.lastMessageTime!.minute.toString().padLeft(2, '0')}'
        : null;

    final otherUserId = room.isGroup
        ? ''
        : room.participants.firstWhere(
            (id) => id != currentUserId,
            orElse: () => '',
          );

    return StreamBuilder<ChatUser?>(
      stream: otherUserId.isEmpty
          ? Stream.value(null)
          : _chatService.streamUserById(otherUserId),
      builder: (context, snapshot) {
        final liveName = snapshot.data?.name;
        final displayName =
            (!room.isGroup && liveName != null && liveName.isNotEmpty)
                ? liveName
                : room.name;
        final initials = displayName.isNotEmpty
            ? displayName[0].toUpperCase()
            : 'C';

        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Card(
            color: theme.colorScheme.surfaceContainerLow,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.65),
              ),
            ),
            child: ListTile(
              onTap: onTap,
              onLongPress: onDeleteForMe,
              minVerticalPadding: 10,
              horizontalTitleGap: 12,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 2,
              ),
              leading: CircleAvatar(
                radius: 22,
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Text(
                  initials,
                  style: TextStyle(
                    color: theme.colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              title: Text(
                displayName,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                room.lastMessage.trim().isNotEmpty
                    ? room.lastMessage
                    : 'No messages yet',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              trailing: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    timeStr ?? '',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  PopupMenuButton<String>(
                    tooltip: 'Chat actions',
                    padding: EdgeInsets.zero,
                    child: Icon(
                      Icons.more_vert_rounded,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    onSelected: (value) {
                      if (value == 'delete_for_me') {
                        onDeleteForMe();
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem<String>(
                        value: 'delete_for_me',
                        child: Text('Delete'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
