import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/chat_room.dart';
import '../models/chat_message.dart';
import '../models/chat_user.dart';

class ChatService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _rooms =>
      _firestore.collection('chat_rooms');
  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');
  CollectionReference<Map<String, dynamic>> get _userChats =>
      _firestore.collection('user_chats');

  /// Creates a new chat room and returns its ID.
  Future<String> createRoom(String roomName) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'not-authenticated',
        message: 'Please log in again.',
      );
    }

    final normalizedName = roomName.trim();
    if (normalizedName.isEmpty) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'invalid-argument',
        message: 'Room name is required.',
      );
    }

    final doc = await _rooms.add({
      'id': '',
      'isGroup': true,
      'groupName': normalizedName,
      'groupPhoto': null,
      'participants': [user.uid],
      'admins': [user.uid],
      'createdBy': user.uid,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'lastMessage': '',
      'lastMessageType': 'text',
      'lastMessageSenderId': user.uid,
      'lastMessageTime': FieldValue.serverTimestamp(),
      'typingUsers': [],
      'deletedFor': [],
      'mutedBy': [],
      'pinnedBy': [],
    });
    await doc.set({'id': doc.id}, SetOptions(merge: true));
    await _setUserChatMeta(user.uid, doc.id, unreadCount: 0);

    return doc.id;
  }

  /// Returns a stream of all chat rooms, ordered by most recent activity.
  Stream<List<ChatRoom>> getRooms() {
    return _rooms
        .snapshots()
        .map((snap) {
      final userId = _auth.currentUser?.uid;
      final rooms = snap.docs.map((doc) {
        return ChatRoom.fromMap(doc.data(), doc.id);
      }).where((room) {
        if (userId == null) return true;
        return room.participants.contains(userId) &&
            !room.deletedFor.contains(userId);
      }).toList();
      _sortRoomsByRecent(rooms);
      return rooms;
    });
  }

  /// Returns a list of chat rooms (single read, for display).
  Future<List<ChatRoom>> getRoomsOnce() async {
    final userId = _auth.currentUser?.uid;
    final snap = await _rooms.get();

    final rooms = snap.docs.map((doc) {
      return ChatRoom.fromMap(doc.data(), doc.id);
    }).where((room) {
      if (userId == null) return true;
      return room.participants.contains(userId) &&
          !room.deletedFor.contains(userId);
    }).toList();
    _sortRoomsByRecent(rooms);
    return rooms;
  }

  /// Sends a message to a specific room.
  Future<void> sendMessage({
    required String roomId,
    required String content,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('Not authenticated');
    final text = content.trim();
    if (text.isEmpty) return;

    final roomDoc = await _rooms.doc(roomId).get();
    if (!roomDoc.exists) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'not-found',
        message: 'Chat room not found.',
      );
    }
    final room = ChatRoom.fromMap(roomDoc.data() ?? {}, roomId);
    final participants = room.participants;
    if (!participants.contains(user.uid)) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'You are no longer a member of this chat.',
      );
    }
    final receiverId = participants.firstWhere(
      (id) => id != user.uid,
      orElse: () => '',
    );

    final messageRef = _rooms.doc(roomId).collection('messages').doc();
    final batch = _firestore.batch();
    batch.set(messageRef, {
      'id': messageRef.id,
      'senderId': user.uid,
      'receiverId': receiverId,
      'text': text,
      'fileUrl': null,
      'thumbnailUrl': null,
      'messageType': 'text',
      'replyMessageId': null,
      'reaction': {},
      'isEdited': false,
      'isSeen': false,
      'seenBy': [user.uid],
      'deliveredTo': [user.uid],
      'deletedFor': [],
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(_rooms.doc(roomId), {
      'updatedAt': FieldValue.serverTimestamp(),
      'lastMessage': text,
      'lastMessageType': 'text',
      'lastMessageSenderId': user.uid,
      'lastMessageTime': FieldValue.serverTimestamp(),
      // A new message should restore this chat for participants
      // who previously removed it from their own list.
      'deletedFor': FieldValue.arrayRemove(participants),
    }, SetOptions(merge: true));
    await batch.commit();

    // Update per-user chat metadata (unread counters).
    for (final participantId in participants) {
      if (participantId == user.uid) {
        await _setUserChatMeta(participantId, roomId, unreadCount: 0);
      } else {
        await _incrementUnread(participantId, roomId);
      }
    }
  }

  /// Ensures the current user is a room participant.
  Future<void> joinRoom(String roomId) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('Not authenticated');

    await _rooms.doc(roomId).set({
      'participants': FieldValue.arrayUnion([user.uid]),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Returns all users except the currently authenticated user.
  Stream<List<ChatUser>> getOtherUsers() {
    return _users.snapshots().map((snap) {
      final currentUserId = _auth.currentUser?.uid;
      final users = snap.docs
          .map((doc) => ChatUser.fromMap(doc.data(), doc.id))
          .where((user) => user.uid != currentUserId)
          .toList();
      users.sort((a, b) => a.name.compareTo(b.name));
      return users;
    });
  }

  Stream<ChatUser?> streamUserById(String uid) {
    return _users.doc(uid).snapshots().map((doc) {
      if (!doc.exists || doc.data() == null) return null;
      return ChatUser.fromMap(doc.data()!, doc.id);
    });
  }

  Stream<List<ChatUser>> streamUsersByIds(List<String> userIds) {
    if (userIds.isEmpty) return Stream.value(const []);
    final wanted = userIds.toSet();

    return _users.snapshots().map((snap) {
      final users = snap.docs
          .where((doc) => wanted.contains(doc.id))
          .map((doc) => ChatUser.fromMap(doc.data(), doc.id))
          .toList();
      users.sort((a, b) => a.name.compareTo(b.name));
      return users;
    });
  }

  /// Creates or returns an existing 1:1 room between current user and [other].
  Future<ChatRoom> createOrGetDirectRoom(ChatUser other) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'not-authenticated',
        message: 'Please log in again.',
      );
    }

    final roomsSnap = await _rooms
        .where('participants', arrayContains: user.uid)
        .where('isGroup', isEqualTo: false)
        .get();

    for (final doc in roomsSnap.docs) {
      final data = doc.data();
      final ids = List<String>.from(data['participants'] as List? ?? []);
      if (ids.length == 2 && ids.contains(other.uid)) {
        await doc.reference.set({
          'deletedFor': FieldValue.arrayRemove([user.uid]),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        return ChatRoom.fromMap(data, doc.id);
      }
    }

    final myName = user.displayName ?? user.email ?? 'User';
    final roomName = '$myName, ${other.name}';
    final roomRef = await _rooms.add({
      'id': '',
      'isGroup': false,
      'groupName': roomName,
      'groupPhoto': null,
      'participants': [user.uid, other.uid],
      'admins': [user.uid],
      'createdBy': user.uid,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'lastMessage': '',
      'lastMessageType': 'text',
      'lastMessageSenderId': '',
      'lastMessageTime': FieldValue.serverTimestamp(),
      'typingUsers': [],
      'deletedFor': [],
      'mutedBy': [],
      'pinnedBy': [],
    });
    await roomRef.set({'id': roomRef.id}, SetOptions(merge: true));
    await _setUserChatMeta(user.uid, roomRef.id, unreadCount: 0);
    await _setUserChatMeta(other.uid, roomRef.id, unreadCount: 0);

    final created = await roomRef.get();
    return ChatRoom.fromMap(created.data() ?? {}, roomRef.id);
  }

  Stream<ChatRoom?> streamRoom(String roomId) {
    return _rooms.doc(roomId).snapshots().map((doc) {
      if (!doc.exists || doc.data() == null) return null;
      return ChatRoom.fromMap(doc.data()!, doc.id);
    });
  }

  Future<ChatRoom?> getRoomById(String roomId) async {
    final doc = await _rooms.doc(roomId).get();
    if (!doc.exists || doc.data() == null) return null;
    return ChatRoom.fromMap(doc.data()!, doc.id);
  }

  Future<void> addMembersToGroup({
    required String roomId,
    required List<ChatUser> users,
  }) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) {
      throw FirebaseAuthException(
        code: 'not-authenticated',
        message: 'Please log in again.',
      );
    }
    if (users.isEmpty) return;

    final room = await getRoomById(roomId);
    if (room == null) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'not-found',
        message: 'Chat room not found.',
      );
    }
    if (!room.isGroup) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'failed-precondition',
        message: 'Cannot add members to a direct chat.',
      );
    }

    final memberIds = users.map((u) => u.uid).toList();
    await _rooms.doc(roomId).set({
      'participants': FieldValue.arrayUnion(memberIds),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    for (final user in users) {
      await _setUserChatMeta(user.uid, roomId, unreadCount: 0);
    }
  }

  Future<void> makeAdmin({
    required String roomId,
    required String targetUserId,
  }) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) {
      throw FirebaseAuthException(
        code: 'not-authenticated',
        message: 'Please log in again.',
      );
    }

    final room = await getRoomById(roomId);
    if (room == null) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'not-found',
        message: 'Chat room not found.',
      );
    }
    if (!room.isGroup) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'failed-precondition',
        message: 'This is not a group chat.',
      );
    }
    if (!room.admins.contains(currentUser.uid) && room.createdBy != currentUser.uid) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Only admins can promote members.',
      );
    }
    if (!room.participants.contains(targetUserId)) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'invalid-argument',
        message: 'Target user is not in this group.',
      );
    }

    await _rooms.doc(roomId).set({
      'admins': FieldValue.arrayUnion([targetUserId]),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> removeMember({
    required String roomId,
    required String targetUserId,
  }) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) {
      throw FirebaseAuthException(
        code: 'not-authenticated',
        message: 'Please log in again.',
      );
    }

    final roomRef = _rooms.doc(roomId);
    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(roomRef);
      if (!snap.exists || snap.data() == null) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'not-found',
          message: 'Chat room not found.',
        );
      }

      final room = ChatRoom.fromMap(snap.data()!, snap.id);
      if (!room.isGroup) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'failed-precondition',
          message: 'This is not a group chat.',
        );
      }
      if (!room.admins.contains(currentUser.uid) &&
          room.createdBy != currentUser.uid) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Only admins can remove members.',
        );
      }
      if (!room.participants.contains(targetUserId)) {
        return;
      }
      if (targetUserId == currentUser.uid) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'invalid-argument',
          message: 'Use leave group for yourself.',
        );
      }

      final newParticipants = room.participants
          .where((id) => id != targetUserId)
          .toList();
      final newAdmins = room.admins.where((id) => id != targetUserId).toList();
      if (newParticipants.isNotEmpty && newAdmins.isEmpty) {
        newAdmins.add(newParticipants.first);
      }

      tx.set(roomRef, {
        'participants': newParticipants,
        'admins': newAdmins,
        'typingUsers': FieldValue.arrayRemove([targetUserId]),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });

    await _deleteUserChatMeta(targetUserId, roomId);
  }

  Future<void> leaveGroup(String roomId) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) {
      throw FirebaseAuthException(
        code: 'not-authenticated',
        message: 'Please log in again.',
      );
    }

    final roomRef = _rooms.doc(roomId);
    var shouldDeleteRoom = false;
    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(roomRef);
      if (!snap.exists || snap.data() == null) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'not-found',
          message: 'Chat room not found.',
        );
      }

      final room = ChatRoom.fromMap(snap.data()!, snap.id);
      if (!room.isGroup) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'failed-precondition',
          message: 'This is not a group chat.',
        );
      }
      if (!room.participants.contains(currentUser.uid)) {
        return;
      }

      final newParticipants =
          room.participants.where((id) => id != currentUser.uid).toList();
      final newAdmins =
          room.admins.where((id) => id != currentUser.uid).toList();
      if (newParticipants.isNotEmpty && newAdmins.isEmpty) {
        newAdmins.add(newParticipants.first);
      }

      shouldDeleteRoom = newParticipants.isEmpty;
      if (shouldDeleteRoom) {
        tx.delete(roomRef);
      } else {
        tx.set(roomRef, {
          'participants': newParticipants,
          'admins': newAdmins,
          'typingUsers': FieldValue.arrayRemove([currentUser.uid]),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    });

    await _deleteUserChatMeta(currentUser.uid, roomId);
    if (shouldDeleteRoom) return;
  }

  Future<void> setTyping(String roomId, bool isTyping) async {
    final user = _auth.currentUser;
    if (user == null) return;

    await _users.doc(user.uid).set({
      'typingTo': isTyping ? roomId : null,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await _rooms.doc(roomId).set({
      'typingUsers': isTyping
          ? FieldValue.arrayUnion([user.uid])
          : FieldValue.arrayRemove([user.uid]),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> markMessagesSeen(String roomId) async {
    final user = _auth.currentUser;
    if (user == null) return;

    final recent = await _rooms
        .doc(roomId)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .limit(100)
        .get();

    final batch = _firestore.batch();
    var hasUpdates = false;
    for (final doc in recent.docs) {
      final data = doc.data();
      final senderId = data['senderId'] as String? ?? '';
      if (senderId == user.uid) continue;

      final seenBy = List<String>.from(data['seenBy'] as List? ?? []);
      if (seenBy.contains(user.uid)) continue;

      batch.set(doc.reference, {
        'isSeen': true,
        'seenBy': FieldValue.arrayUnion([user.uid]),
        'deliveredTo': FieldValue.arrayUnion([user.uid]),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      hasUpdates = true;
    }
    if (hasUpdates) {
      await batch.commit();
    }

    await _setUserChatMeta(user.uid, roomId, unreadCount: 0);
  }

  Future<void> openRoom(String roomId) async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _rooms.doc(roomId).set({
      'deletedFor': FieldValue.arrayRemove([user.uid]),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await _setUserChatMeta(user.uid, roomId, unreadCount: 0, openedNow: true);
  }

  Future<void> deleteChatForMe(String roomId) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'not-authenticated',
        message: 'Please log in again.',
      );
    }

    await _rooms.doc(roomId).set({
      'deletedFor': FieldValue.arrayUnion([user.uid]),
      'typingUsers': FieldValue.arrayRemove([user.uid]),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await _deleteUserChatMeta(user.uid, roomId);
  }

  /// Stream of messages for a given room, ordered by timestamp.
  Stream<List<ChatMessage>> getMessages(String roomId) {
    return _rooms
        .doc(roomId)
        .collection('messages')
        .orderBy('createdAt', descending: false)
        .snapshots()
        .map((snap) {
      return snap.docs.map((doc) {
        return ChatMessage.fromMap(doc.data(), doc.id);
      }).toList();
    });
  }

  Future<void> editMessage({
    required String roomId,
    required String messageId,
    required String newText,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('Not authenticated');
    final trimmed = newText.trim();
    if (trimmed.isEmpty) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'invalid-argument',
        message: 'Message cannot be empty.',
      );
    }

    final messageRef = _rooms.doc(roomId).collection('messages').doc(messageId);
    final snap = await messageRef.get();
    if (!snap.exists || snap.data() == null) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'not-found',
        message: 'Message not found.',
      );
    }

    final message = ChatMessage.fromMap(snap.data()!, snap.id);
    if (message.senderId != user.uid) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'You can only edit your own messages.',
      );
    }
    if (message.messageType == 'deleted') {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'failed-precondition',
        message: 'Deleted messages cannot be edited.',
      );
    }

    await messageRef.set({
      'text': trimmed,
      'isEdited': true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // Best-effort room preview update. Do not fail edit if this fails.
    try {
      final latest = await _rooms
          .doc(roomId)
          .collection('messages')
          .orderBy('createdAt', descending: true)
          .limit(1)
          .get();
      if (latest.docs.isNotEmpty && latest.docs.first.id == messageId) {
        await _rooms.doc(roomId).set({
          'lastMessage': trimmed,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    } catch (_) {}
  }

  Future<void> deleteMessage({
    required String roomId,
    required String messageId,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('Not authenticated');

    final messageRef = _rooms.doc(roomId).collection('messages').doc(messageId);
    final snap = await messageRef.get();
    if (!snap.exists || snap.data() == null) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'not-found',
        message: 'Message not found.',
      );
    }

    final message = ChatMessage.fromMap(snap.data()!, snap.id);
    if (message.senderId != user.uid) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'You can only delete your own messages.',
      );
    }
    if (message.messageType == 'deleted') return;

    await messageRef.set({
      'text': 'This message was deleted',
      'messageType': 'deleted',
      'isEdited': false,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // Best-effort room preview update. Do not fail delete if this fails.
    try {
      final latest = await _rooms
          .doc(roomId)
          .collection('messages')
          .orderBy('createdAt', descending: true)
          .limit(1)
          .get();
      if (latest.docs.isNotEmpty && latest.docs.first.id == messageId) {
        await _rooms.doc(roomId).set({
          'lastMessage': 'This message was deleted',
          'lastMessageType': 'deleted',
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    } catch (_) {}
  }

  Future<void> reactToMessage({
    required String roomId,
    required String messageId,
    required String emoji,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('Not authenticated');
    final cleanEmoji = emoji.trim();
    if (cleanEmoji.isEmpty) return;

    final roomDoc = await _rooms.doc(roomId).get();
    if (!roomDoc.exists || roomDoc.data() == null) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'not-found',
        message: 'Chat room not found.',
      );
    }
    final room = ChatRoom.fromMap(roomDoc.data()!, roomId);
    if (!room.participants.contains(user.uid)) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'You are no longer a member of this chat.',
      );
    }

    final messageRef = _rooms.doc(roomId).collection('messages').doc(messageId);
    await _firestore.runTransaction((tx) async {
      final messageDoc = await tx.get(messageRef);
      if (!messageDoc.exists || messageDoc.data() == null) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'not-found',
          message: 'Message not found.',
        );
      }

      final message = ChatMessage.fromMap(messageDoc.data()!, messageId);
      if (message.messageType == 'deleted') return;

      final nextReactions = Map<String, dynamic>.from(message.reaction);
      final existing = nextReactions[user.uid]?.toString();
      if (existing == cleanEmoji) {
        nextReactions.remove(user.uid);
      } else {
        nextReactions[user.uid] = cleanEmoji;
      }

      tx.set(messageRef, {
        'reaction': nextReactions,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });
  }

  /// Fetches user display name by uid (used when not cached locally).
  Future<String> getUserName(String uid) async {
    final doc = await _users.doc(uid).get();
    if (doc.exists) {
      return doc.data()?['name'] as String? ??
          doc.data()?['displayName'] as String? ??
          'Unknown';
    }
    return 'Unknown';
  }

  void _sortRoomsByRecent(List<ChatRoom> rooms) {
    rooms.sort((a, b) {
      final aTime = a.lastMessageTime ?? a.createdAt;
      final bTime = b.lastMessageTime ?? b.createdAt;
      return bTime.compareTo(aTime);
    });
  }

  Future<void> _setUserChatMeta(
    String userId,
    String roomId, {
    required int unreadCount,
    bool openedNow = false,
  }) async {
    await _userChats.doc(userId).collection('chats').doc(roomId).set({
      'chatRoomId': roomId,
      'unreadCount': unreadCount,
      'archived': false,
      'pinned': false,
      'muted': false,
      'lastOpenedAt': openedNow ? FieldValue.serverTimestamp() : null,
    }, SetOptions(merge: true));
  }

  Future<void> _incrementUnread(String userId, String roomId) async {
    await _userChats.doc(userId).collection('chats').doc(roomId).set({
      'chatRoomId': roomId,
      'unreadCount': FieldValue.increment(1),
      'archived': false,
      'pinned': false,
      'muted': false,
    }, SetOptions(merge: true));
  }

  Future<void> _deleteUserChatMeta(String userId, String roomId) async {
    await _userChats.doc(userId).collection('chats').doc(roomId).delete();
  }
}
