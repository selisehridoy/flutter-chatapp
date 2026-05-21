class ChatMessage {
  final String id;
  final String senderId;
  final String receiverId;
  final String text;
  final String? fileUrl;
  final String? thumbnailUrl;
  final String messageType;
  final String? replyMessageId;
  final Map<String, dynamic> reaction;
  final bool isEdited;
  final bool isSeen;
  final List<String> seenBy;
  final List<String> deliveredTo;
  final List<String> deletedFor;
  final DateTime createdAt;
  final DateTime updatedAt;

  ChatMessage({
    required this.id,
    required this.senderId,
    required this.receiverId,
    required this.text,
    this.fileUrl,
    this.thumbnailUrl,
    this.messageType = 'text',
    this.replyMessageId,
    this.reaction = const {},
    this.isEdited = false,
    this.isSeen = false,
    this.seenBy = const [],
    this.deliveredTo = const [],
    this.deletedFor = const [],
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  String get content => text;
  DateTime get timestamp => createdAt;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'senderId': senderId,
      'receiverId': receiverId,
      'text': text,
      'fileUrl': fileUrl,
      'thumbnailUrl': thumbnailUrl,
      'messageType': messageType,
      'replyMessageId': replyMessageId,
      'reaction': reaction,
      'isEdited': isEdited,
      'isSeen': isSeen,
      'seenBy': seenBy,
      'deliveredTo': deliveredTo,
      'deletedFor': deletedFor,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
    };
  }

  factory ChatMessage.fromMap(Map<String, dynamic> map, String id) {
    return ChatMessage(
      id: id,
      senderId: map['senderId'] as String? ?? '',
      receiverId: map['receiverId'] as String? ?? '',
      text: map['text'] as String? ?? map['content'] as String? ?? '',
      fileUrl: map['fileUrl'] as String?,
      thumbnailUrl: map['thumbnailUrl'] as String?,
      messageType: map['messageType'] as String? ?? 'text',
      replyMessageId: map['replyMessageId'] as String?,
      reaction: Map<String, dynamic>.from(map['reaction'] as Map? ?? {}),
      isEdited: map['isEdited'] as bool? ?? false,
      isSeen: map['isSeen'] as bool? ?? false,
      seenBy: List<String>.from(map['seenBy'] as List? ?? []),
      deliveredTo: List<String>.from(map['deliveredTo'] as List? ?? []),
      deletedFor: List<String>.from(map['deletedFor'] as List? ?? []),
      createdAt: (map['createdAt'] as dynamic)?.toDate() ??
          (map['timestamp'] as dynamic)?.toDate() ??
          DateTime.now(),
      updatedAt: (map['updatedAt'] as dynamic)?.toDate() ?? DateTime.now(),
    );
  }
}
