class ChatRoom {
  final String id;
  final bool isGroup;
  final String groupName;
  final String? groupPhoto;
  final List<String> participants;
  final List<String> admins;
  final String createdBy;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String lastMessage;
  final String lastMessageType;
  final String lastMessageSenderId;
  final DateTime? lastMessageTime;
  final List<String> typingUsers;
  final List<String> deletedFor;
  final List<String> mutedBy;
  final List<String> pinnedBy;

  ChatRoom({
    required this.id,
    this.isGroup = false,
    required this.groupName,
    this.groupPhoto,
    this.participants = const [],
    this.admins = const [],
    required this.createdBy,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.lastMessage = '',
    this.lastMessageType = 'text',
    this.lastMessageSenderId = '',
    this.lastMessageTime,
    this.typingUsers = const [],
    this.deletedFor = const [],
    this.mutedBy = const [],
    this.pinnedBy = const [],
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  String get name => groupName;
  List<String> get participantIds => participants;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'isGroup': isGroup,
      'groupName': groupName,
      'groupPhoto': groupPhoto,
      'participants': participants,
      'admins': admins,
      'createdBy': createdBy,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
      'lastMessage': lastMessage,
      'lastMessageType': lastMessageType,
      'lastMessageSenderId': lastMessageSenderId,
      'lastMessageTime': lastMessageTime,
      'typingUsers': typingUsers,
      'deletedFor': deletedFor,
      'mutedBy': mutedBy,
      'pinnedBy': pinnedBy,
    };
  }

  factory ChatRoom.fromMap(Map<String, dynamic> map, String id) {
    return ChatRoom(
      id: id,
      isGroup: map['isGroup'] as bool? ?? map['isDirect'] != true,
      groupName: map['groupName'] as String? ?? map['name'] as String? ?? '',
      groupPhoto: map['groupPhoto'] as String?,
      participants: List<String>.from(
        map['participants'] as List? ?? map['participantIds'] as List? ?? [],
      ),
      admins: List<String>.from(map['admins'] as List? ?? []),
      createdBy: map['createdBy'] as String? ?? '',
      createdAt: (map['createdAt'] as dynamic)?.toDate() ?? DateTime.now(),
      updatedAt: (map['updatedAt'] as dynamic)?.toDate() ?? DateTime.now(),
      lastMessage: map['lastMessage'] as String? ?? '',
      lastMessageType: map['lastMessageType'] as String? ?? 'text',
      lastMessageSenderId: map['lastMessageSenderId'] as String? ?? '',
      lastMessageTime: (map['lastMessageTime'] as dynamic)?.toDate(),
      typingUsers: List<String>.from(map['typingUsers'] as List? ?? []),
      deletedFor: List<String>.from(map['deletedFor'] as List? ?? []),
      mutedBy: List<String>.from(map['mutedBy'] as List? ?? []),
      pinnedBy: List<String>.from(map['pinnedBy'] as List? ?? []),
    );
  }
}
