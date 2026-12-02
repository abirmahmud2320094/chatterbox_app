import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth;

DateTime? _dateValue(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return null;
}

class AppUser {
  const AppUser({
    required this.uid,
    required this.name,
    required this.email,
    this.createdAt,
  });

  final String uid;
  final String name;
  final String email;
  final DateTime? createdAt;

  factory AppUser.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data() ?? const <String, dynamic>{};
    final name = data['name'];
    final email = data['email'];

    return AppUser(
      uid: document.id,
      name: name is String && name.trim().isNotEmpty
          ? name.trim()
          : 'Unknown user',
      email: email is String ? email : '',
      createdAt: _dateValue(data['createdAt']),
    );
  }

  factory AppUser.fromAuthUser(auth.User user) {
    final name = user.displayName?.trim();
    return AppUser(
      uid: user.uid,
      name: name != null && name.isNotEmpty
          ? name
          : user.email?.split('@').first ?? 'Unknown user',
      email: user.email ?? '',
      createdAt: user.metadata.creationTime,
    );
  }
}

enum ChatType { direct, group }

class ChatRoom {
  const ChatRoom({
    required this.id,
    required this.type,
    required this.participants,
    required this.participantNames,
    required this.adminIds,
    required this.createdBy,
    required this.lastMessage,
    required this.lastMessageId,
    required this.lastSenderId,
    required this.unreadCounts,
    required this.readOnly,
    this.groupName,
    this.createdAt,
    this.lastMessageAt,
  });

  final String id;
  final ChatType type;
  final List<String> participants;
  final Map<String, String> participantNames;
  final List<String> adminIds;
  final String createdBy;
  final String? groupName;
  final String lastMessage;
  final String lastMessageId;
  final String lastSenderId;
  final DateTime? createdAt;
  final DateTime? lastMessageAt;
  final Map<String, int> unreadCounts;
  final bool readOnly;

  bool get isGroup => type == ChatType.group;

  String titleFor(String uid) {
    if (isGroup) {
      return groupName?.trim().isNotEmpty == true
          ? groupName!.trim()
          : 'Unnamed group';
    }

    final otherUid = participants.where((participant) => participant != uid);
    if (otherUid.isEmpty) return 'Unknown user';
    return participantNames[otherUid.first] ?? 'Unknown user';
  }

  int unreadFor(String uid) => unreadCounts[uid] ?? 0;

  factory ChatRoom.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data() ?? const <String, dynamic>{};
    final names = data['participantNames'];
    final unread = data['unreadCounts'];

    return ChatRoom(
      id: document.id,
      type: data['type'] == 'group' ? ChatType.group : ChatType.direct,
      participants: _stringList(data['participants']),
      participantNames: names is Map
          ? names.map<String, String>(
              (key, value) => MapEntry(key.toString(), value.toString()),
            )
          : const <String, String>{},
      adminIds: _stringList(data['adminIds']),
      createdBy: data['createdBy'] is String ? data['createdBy'] as String : '',
      groupName: data['groupName'] is String
          ? data['groupName'] as String
          : null,
      lastMessage: data['lastMessage'] is String
          ? data['lastMessage'] as String
          : '',
      lastMessageId: data['lastMessageId'] is String
          ? data['lastMessageId'] as String
          : '',
      lastSenderId: data['lastSenderId'] is String
          ? data['lastSenderId'] as String
          : '',
      createdAt: _dateValue(data['createdAt']),
      lastMessageAt: _dateValue(data['lastMessageAt']),
      unreadCounts: unread is Map
          ? unread.map<String, int>(
              (key, value) =>
                  MapEntry(key.toString(), value is num ? value.toInt() : 0),
            )
          : const <String, int>{},
      readOnly: data['readOnly'] == true,
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.text,
    required this.kind,
    this.timestamp,
  });

  final String id;
  final String senderId;
  final String senderName;
  final String text;
  final String kind;
  final DateTime? timestamp;

  bool get isSystem => kind == 'system';

  factory ChatMessage.fromDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();
    return ChatMessage(
      id: document.id,
      senderId: data['senderId'] is String ? data['senderId'] as String : '',
      senderName: data['senderName'] is String
          ? data['senderName'] as String
          : '',
      text: data['text'] is String ? data['text'] as String : '',
      kind: data['kind'] is String ? data['kind'] as String : 'text',
      timestamp: _dateValue(data['timestamp']),
    );
  }
}

List<String> _stringList(Object? value) {
  if (value is! Iterable) return const [];
  return value.whereType<String>().toList(growable: false);
}
