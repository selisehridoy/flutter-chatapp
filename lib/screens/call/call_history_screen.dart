import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/call_session.dart';
import '../../models/chat_user.dart';
import '../../services/auth_service.dart';
import '../../services/call_service.dart';
import '../../services/chat_service.dart';

class CallHistoryScreen extends StatelessWidget {
  final CallService _callService = CallService();
  final AuthService _authService = AuthService();
  final ChatService _chatService = ChatService();

  CallHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meId = _authService.currentUser?.uid;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Call history'),
      ),
      body: StreamBuilder<List<CallSession>>(
        stream: _callService.streamMyCalls(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final calls = snapshot.data ?? [];
          if (calls.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.call_outlined,
                    size: 56,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No call history',
                    style: theme.textTheme.titleMedium,
                  ),
                ],
              ),
            );
          }

          return ListView.separated(
            itemCount: calls.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final call = calls[index];
              final isOutgoing = call.callerId == meId;
              final peerId = isOutgoing ? call.calleeId : call.callerId;
              final directionText = isOutgoing ? 'Outgoing' : 'Incoming';
              final icon = isOutgoing
                  ? Icons.call_made_rounded
                  : Icons.call_received_rounded;
              final isMissed = !isOutgoing && call.status == 'rejected';
              final subtitleColor = isMissed
                  ? theme.colorScheme.error
                  : theme.colorScheme.onSurfaceVariant;

              return StreamBuilder<ChatUser?>(
                stream: _chatService.streamUserById(peerId),
                builder: (context, userSnap) {
                  final peerName = userSnap.data?.name ?? 'Unknown';
                  final initials =
                      peerName.isNotEmpty ? peerName[0].toUpperCase() : 'U';
                  return ListTile(
                    leading: CircleAvatar(
                      child: Text(initials),
                    ),
                    title: Text(
                      peerName,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Row(
                      children: [
                        Icon(
                          icon,
                          size: 16,
                          color: subtitleColor,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '$directionText • ${_statusText(call, isOutgoing)}',
                          style: TextStyle(color: subtitleColor),
                        ),
                      ],
                    ),
                    trailing: Text(
                      DateFormat('d MMM, h:mm a').format(call.createdAt.toLocal()),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.end,
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  String _statusText(CallSession call, bool isOutgoing) {
    switch (call.status) {
      case 'accepted':
        return 'Connected';
      case 'ended':
        return 'Ended';
      case 'rejected':
        return isOutgoing ? 'Declined' : 'Missed';
      case 'ringing':
        return 'Ringing';
      default:
        return call.status;
    }
  }
}
