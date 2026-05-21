class CallSession {
  final String id;
  final String callerId;
  final String calleeId;
  final String roomId;
  final String type;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? endedBy;
  final Map<String, dynamic>? offer;
  final Map<String, dynamic>? answer;

  const CallSession({
    required this.id,
    required this.callerId,
    required this.calleeId,
    required this.roomId,
    this.type = 'audio',
    this.status = 'ringing',
    required this.createdAt,
    required this.updatedAt,
    this.endedBy,
    this.offer,
    this.answer,
  });

  factory CallSession.fromMap(Map<String, dynamic> map, String id) {
    DateTime parseDate(dynamic value) {
      if (value is DateTime) return value;
      final converted = (value as dynamic).toDate();
      return converted is DateTime ? converted : DateTime.now();
    }

    return CallSession(
      id: id,
      callerId: map['callerId'] as String? ?? '',
      calleeId: map['calleeId'] as String? ?? '',
      roomId: map['roomId'] as String? ?? '',
      type: map['type'] as String? ?? 'audio',
      status: map['status'] as String? ?? 'ringing',
      createdAt: parseDate(map['createdAt']),
      updatedAt: parseDate(map['updatedAt']),
      endedBy: map['endedBy'] as String?,
      offer: (map['offer'] as Map?)?.cast<String, dynamic>(),
      answer: (map['answer'] as Map?)?.cast<String, dynamic>(),
    );
  }
}
