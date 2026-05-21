class ChatUser {
  final String uid;
  final String name;
  final String email;
  final String? photoUrl;
  final String bio;
  final String phoneNumber;
  final bool isOnline;
  final DateTime? lastSeen;
  final String fcmToken;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? typingTo;
  final bool profileSetupDone;

  ChatUser({
    required this.uid,
    required this.name,
    required this.email,
    this.photoUrl,
    this.bio = '',
    this.phoneNumber = '',
    this.isOnline = false,
    this.lastSeen,
    this.fcmToken = '',
    DateTime? createdAt,
    DateTime? updatedAt,
    this.typingTo,
    this.profileSetupDone = false,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'name': name,
      'email': email,
      'photoUrl': photoUrl,
      'bio': bio,
      'phoneNumber': phoneNumber,
      'isOnline': isOnline,
      'lastSeen': lastSeen,
      'fcmToken': fcmToken,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
      'typingTo': typingTo,
      'profileSetupDone': profileSetupDone,
    };
  }

  factory ChatUser.fromMap(Map<String, dynamic> map, String uid) {
    final rawLastSeen = map['lastSeen'];
    final rawCreatedAt = map['createdAt'];
    final rawUpdatedAt = map['updatedAt'];

    DateTime? parseDate(dynamic value) {
      if (value == null) return null;
      if (value is DateTime) return value;
      return (value as dynamic).toDate() as DateTime?;
    }

    return ChatUser(
      uid: uid,
      name: map['name'] as String? ?? map['displayName'] as String? ?? 'Unknown',
      email: map['email'] as String? ?? '',
      photoUrl: map['photoUrl'] as String?,
      bio: map['bio'] as String? ?? '',
      phoneNumber: map['phoneNumber'] as String? ?? '',
      isOnline: map['isOnline'] as bool? ?? false,
      lastSeen: parseDate(rawLastSeen),
      fcmToken: map['fcmToken'] as String? ?? '',
      createdAt: parseDate(rawCreatedAt) ?? DateTime.now(),
      updatedAt: parseDate(rawUpdatedAt) ?? DateTime.now(),
      typingTo: map['typingTo'] as String?,
      profileSetupDone: map['profileSetupDone'] as bool? ?? false,
    );
  }
}
