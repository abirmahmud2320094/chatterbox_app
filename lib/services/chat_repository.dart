import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;

import '../models/chat_models.dart';

class ChatRepository {
  ChatRepository(this._firestore);

  static const pageSize = 30;

  final FirebaseFirestore _firestore;

  Future<AppUser> saveUserProfile(
    User user, {
    String? name,
    required bool isNewAccount,
  }) async {
    final userRef = _firestore.collection('users').doc(user.uid);
    final existing = await userRef.get();
    final trimmedName = name?.trim();
    final existingName = existing.data()?['name'];
    final displayName = trimmedName != null && trimmedName.isNotEmpty
        ? trimmedName
        : existingName is String && existingName.trim().isNotEmpty
        ? existingName.trim()
        : user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : user.email?.split('@').first ?? 'Unknown user';
    final profile = <String, dynamic>{
      'uid': user.uid,
      'name': displayName,
      'nameLower': displayName.toLowerCase(),
      'email': user.email ?? '',
      'updatedAt': FieldValue.serverTimestamp(),
      if (!isNewAccount) 'lastSeenAt': FieldValue.serverTimestamp(),
    };

    if (isNewAccount ||
        !existing.exists ||
        existing.data()?['createdAt'] == null) {
      profile['createdAt'] = FieldValue.serverTimestamp();
    }

    await userRef.set(profile, SetOptions(merge: true));

    return AppUser(
      uid: user.uid,
      name: displayName,
      email: user.email ?? '',
      createdAt: user.metadata.creationTime,
    );
  }

  Query<Map<String, dynamic>> _usersQuery(String search) {
    Query<Map<String, dynamic>> query = _firestore
        .collection('users')
        .orderBy('nameLower');

    if (search.isNotEmpty) {
      query = query
          .where('nameLower', isGreaterThanOrEqualTo: search)
          .where('nameLower', isLessThanOrEqualTo: '$search\uf8ff');
    }

    return query.limit(pageSize);
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchUsers(String search) {
    return _usersQuery(search).snapshots();
  }

  Future<QuerySnapshot<Map<String, dynamic>>> fetchMoreUsers({
    required String search,
    required DocumentSnapshot<Map<String, dynamic>> after,
  }) {
    return _usersQuery(search).startAfterDocument(after).get();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchChats(String uid) {
    return _chatsQuery(uid).snapshots();
  }

  Future<QuerySnapshot<Map<String, dynamic>>> fetchMoreChats({
    required String uid,
    required DocumentSnapshot<Map<String, dynamic>> after,
  }) {
    return _chatsQuery(uid).startAfterDocument(after).get();
  }

  Query<Map<String, dynamic>> _chatsQuery(String uid) {
    return _firestore
        .collection('chats')
        .where('participants', arrayContains: uid)
        .orderBy('lastMessageAt', descending: true)
        .limit(pageSize);
  }

  static String directRoomId(String firstUid, String secondUid) {
    if (firstUid == secondUid) {
      throw ArgumentError('A user cannot start a direct chat with themselves.');
    }
    final ids = [firstUid, secondUid]..sort();
    return ids.join('_');
  }

  Future<ChatRoom> findOrCreateDirectRoom(
    AppUser currentUser,
    AppUser otherUser,
  ) async {
    final roomId = directRoomId(currentUser.uid, otherUser.uid);
    final roomRef = _firestore.collection('chats').doc(roomId);
    final participants = [currentUser.uid, otherUser.uid]..sort();

    await _firestore.runTransaction<void>((transaction) async {
      final existing = await transaction.get(roomRef);
      if (existing.exists) {
        final data = existing.data();
        if (data?['type'] != 'direct' ||
            !_strings(data?['participants']).contains(currentUser.uid) ||
            !_strings(data?['participants']).contains(otherUser.uid)) {
          throw StateError('The direct chat room has invalid membership data.');
        }
        return;
      }

      transaction.set(roomRef, {
        'type': 'direct',
        'participants': participants,
        'participantNames': {
          currentUser.uid: currentUser.name,
          otherUser.uid: otherUser.name,
        },
        'adminIds': <String>[],
        'createdBy': currentUser.uid,
        'createdAt': FieldValue.serverTimestamp(),
        'lastMessage': '',
        'lastMessageAt': FieldValue.serverTimestamp(),
        'lastMessageId': '',
        'lastSenderId': '',
        'unreadCounts': {currentUser.uid: 0, otherUser.uid: 0},
        'readOnly': false,
      });
    });

    final snapshot = await roomRef.get();
    if (!snapshot.exists) {
      throw StateError('The direct chat room could not be created.');
    }
    return ChatRoom.fromDocument(snapshot);
  }

  Future<ChatRoom> createGroup({
    required String name,
    required AppUser creator,
    required List<AppUser> selectedMembers,
  }) async {
    final groupName = name.trim();
    if (groupName.isEmpty || groupName.length > 50) {
      throw ArgumentError('Group name must be between 1 and 50 characters.');
    }

    final membersById = <String, AppUser>{
      for (final member in selectedMembers)
        if (member.uid != creator.uid) member.uid: member,
    };
    if (membersById.length < 2) {
      throw ArgumentError('Select at least two other members.');
    }

    final participants = [creator.uid, ...membersById.keys];
    final roomRef = _firestore.collection('chats').doc();
    final participantNames = {
      creator.uid: creator.name,
      for (final member in membersById.values) member.uid: member.name,
    };

    await roomRef.set({
      'type': 'group',
      'participants': participants,
      'participantNames': participantNames,
      'groupName': groupName,
      'adminIds': [creator.uid],
      'createdBy': creator.uid,
      'createdAt': FieldValue.serverTimestamp(),
      'lastMessage': 'Group created',
      'lastMessageAt': FieldValue.serverTimestamp(),
      'lastMessageId': '',
      'lastSenderId': creator.uid,
      'unreadCounts': {for (final uid in participants) uid: 0},
      'readOnly': false,
    });

    final snapshot = await roomRef.get();
    return ChatRoom.fromDocument(snapshot);
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchMessages(String roomId) {
    return _messagesQuery(roomId).snapshots(includeMetadataChanges: true);
  }

  Future<QuerySnapshot<Map<String, dynamic>>> fetchOlderMessages({
    required String roomId,
    required DocumentSnapshot<Map<String, dynamic>> before,
  }) {
    return _messagesQuery(roomId).startAfterDocument(before).get();
  }

  Query<Map<String, dynamic>> _messagesQuery(String roomId) {
    return _firestore
        .collection('chats')
        .doc(roomId)
        .collection('messages')
        .orderBy('timestamp', descending: true)
        .limit(pageSize);
  }

  Future<void> sendText({
    required ChatRoom room,
    required AppUser sender,
    required String text,
  }) async {
    final trimmedText = text.trim();
    if (trimmedText.isEmpty) {
      throw ArgumentError('Message cannot be empty.');
    }
    if (trimmedText.length > 4000) {
      throw ArgumentError('Message must be 4000 characters or fewer.');
    }

    await _writeMessage(
      roomId: room.id,
      actor: sender,
      text: trimmedText,
      kind: 'text',
    );
  }

  Future<void> _writeMessage({
    required String roomId,
    required AppUser actor,
    required String text,
    required String kind,
  }) async {
    final roomRef = _firestore.collection('chats').doc(roomId);
    final messageRef = roomRef.collection('messages').doc();

    await _firestore.runTransaction<void>((transaction) async {
      final roomSnapshot = await transaction.get(roomRef);
      final data = roomSnapshot.data();
      if (data == null) throw StateError('This conversation no longer exists.');

      final participants = _strings(data['participants']);
      if (!participants.contains(actor.uid)) {
        throw StateError('You are no longer a member of this conversation.');
      }
      if (data['readOnly'] == true) {
        throw StateError('This conversation is read-only.');
      }

      final unreadCounts = _incrementUnreadCounts(
        data['unreadCounts'],
        participants,
        actor.uid,
      );
      transaction.set(messageRef, {
        'senderId': actor.uid,
        'senderName': actor.name,
        'text': text,
        'kind': kind,
        'timestamp': FieldValue.serverTimestamp(),
      });
      transaction.update(roomRef, {
        'lastMessage': text,
        'lastMessageAt': FieldValue.serverTimestamp(),
        'lastMessageId': messageRef.id,
        'lastSenderId': actor.uid,
        'unreadCounts': unreadCounts,
      });
    });
  }

  Future<void> markRead({required String roomId, required String uid}) async {
    final roomRef = _firestore.collection('chats').doc(roomId);

    await _firestore.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(roomRef);
      final data = snapshot.data();
      if (data == null) return;

      final participants = _strings(data['participants']);
      if (!participants.contains(uid)) {
        throw StateError('You are no longer a member of this conversation.');
      }

      final unreadCounts = _intMap(data['unreadCounts']);
      if ((unreadCounts[uid] ?? 0) == 0) return;
      unreadCounts[uid] = 0;
      transaction.update(roomRef, {'unreadCounts': unreadCounts});
    });
  }

  Future<void> addGroupMembers({
    required String roomId,
    required AppUser actor,
    required List<AppUser> newMembers,
  }) async {
    final roomRef = _firestore.collection('chats').doc(roomId);
    final messageRef = roomRef.collection('messages').doc();

    await _firestore.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(roomRef);
      final data = snapshot.data();
      if (data == null) throw StateError('This group no longer exists.');
      _requireGroupAdmin(data, actor.uid);

      final oldParticipants = _strings(data['participants']);
      final additions = <AppUser>[
        for (final member in newMembers)
          if (!oldParticipants.contains(member.uid) && member.uid != actor.uid)
            member,
      ];
      final uniqueAdditions = {
        for (final member in additions) member.uid: member,
      }.values.toList();
      if (uniqueAdditions.isEmpty) {
        throw StateError('Select at least one new member.');
      }

      final participants = [...oldParticipants];
      final names = _stringMap(data['participantNames']);
      final unreadCounts = _intMap(data['unreadCounts']);
      for (final member in uniqueAdditions) {
        participants.add(member.uid);
        names[member.uid] = member.name;
        unreadCounts[member.uid] = 0;
      }

      final text =
          '${actor.name} added ${uniqueAdditions.map((user) => user.name).join(', ')}';
      final summary = _writeSystemMessageInTransaction(
        transaction,
        messageRef: messageRef,
        participants: participants,
        unreadCounts: unreadCounts,
        actor: actor,
        text: text,
      );
      transaction.update(roomRef, {
        ...summary,
        'participants': participants,
        'participantNames': names,
      });
    });
  }

  Future<void> removeGroupMember({
    required String roomId,
    required AppUser actor,
    required String memberUid,
  }) async {
    if (actor.uid == memberUid) {
      throw ArgumentError('Use Leave group to remove yourself.');
    }

    final roomRef = _firestore.collection('chats').doc(roomId);
    final messageRef = roomRef.collection('messages').doc();

    await _firestore.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(roomRef);
      final data = snapshot.data();
      if (data == null) throw StateError('This group no longer exists.');
      _requireGroupAdmin(data, actor.uid);

      final participants = _strings(data['participants']);
      if (!participants.contains(memberUid)) {
        throw StateError('That user is not a member of this group.');
      }

      final names = _stringMap(data['participantNames']);
      final removedName = names[memberUid] ?? 'Unknown user';
      participants.remove(memberUid);
      names.remove(memberUid);

      final admins = _strings(data['adminIds'])..remove(memberUid);
      if (admins.isEmpty && participants.isNotEmpty) {
        admins.add(participants.first);
      }
      final unreadCounts = _intMap(data['unreadCounts'])..remove(memberUid);
      final text = '${actor.name} removed $removedName';

      final summary = _writeSystemMessageInTransaction(
        transaction,
        messageRef: messageRef,
        participants: participants,
        unreadCounts: unreadCounts,
        actor: actor,
        text: text,
      );
      transaction.update(roomRef, {
        ...summary,
        'participants': participants,
        'participantNames': names,
        'adminIds': admins,
      });
    });
  }

  Future<void> renameGroup({
    required String roomId,
    required AppUser actor,
    required String name,
  }) async {
    final groupName = name.trim();
    if (groupName.isEmpty || groupName.length > 50) {
      throw ArgumentError('Group name must be between 1 and 50 characters.');
    }

    final roomRef = _firestore.collection('chats').doc(roomId);
    final messageRef = roomRef.collection('messages').doc();
    await _firestore.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(roomRef);
      final data = snapshot.data();
      if (data == null) throw StateError('This group no longer exists.');
      _requireGroupAdmin(data, actor.uid);

      final participants = _strings(data['participants']);
      final unreadCounts = _intMap(data['unreadCounts']);
      final summary = _writeSystemMessageInTransaction(
        transaction,
        messageRef: messageRef,
        participants: participants,
        unreadCounts: unreadCounts,
        actor: actor,
        text: '${actor.name} renamed the group to $groupName',
      );
      transaction.update(roomRef, {...summary, 'groupName': groupName});
    });
  }

  Future<void> leaveGroup({
    required String roomId,
    required AppUser actor,
  }) async {
    final roomRef = _firestore.collection('chats').doc(roomId);
    final messageRef = roomRef.collection('messages').doc();

    await _firestore.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(roomRef);
      final data = snapshot.data();
      if (data == null) throw StateError('This group no longer exists.');
      if (data['type'] != 'group') {
        throw StateError('Only group members can leave a group.');
      }

      final participants = _strings(data['participants']);
      if (!participants.contains(actor.uid)) {
        throw StateError('You are no longer a member of this group.');
      }

      participants.remove(actor.uid);
      final names = _stringMap(data['participantNames'])..remove(actor.uid);
      final wasAdmin = _strings(data['adminIds']).contains(actor.uid);
      final admins = _strings(data['adminIds'])..remove(actor.uid);
      if (wasAdmin && participants.isNotEmpty) {
        admins
          ..clear()
          ..add(participants.first);
      } else if (admins.isEmpty && participants.isNotEmpty) {
        admins.add(participants.first);
      }
      final unreadCounts = _intMap(data['unreadCounts'])..remove(actor.uid);
      final isReadOnly = participants.isEmpty;

      final summary = _writeSystemMessageInTransaction(
        transaction,
        messageRef: messageRef,
        participants: participants,
        unreadCounts: unreadCounts,
        actor: actor,
        text: '${actor.name} left the group',
      );
      transaction.update(roomRef, {
        ...summary,
        'participants': participants,
        'participantNames': names,
        'adminIds': admins,
        'readOnly': isReadOnly,
      });
    });
  }

  void _requireGroupAdmin(Map<String, dynamic> data, String uid) {
    if (data['type'] != 'group' ||
        !_strings(data['participants']).contains(uid) ||
        !_strings(data['adminIds']).contains(uid)) {
      throw StateError('Only a current group admin can do this.');
    }
    if (data['readOnly'] == true) {
      throw StateError('This group is read-only.');
    }
  }

  Map<String, dynamic> _writeSystemMessageInTransaction(
    Transaction transaction, {
    required DocumentReference<Map<String, dynamic>> messageRef,
    required List<String> participants,
    required Map<String, int> unreadCounts,
    required AppUser actor,
    required String text,
  }) {
    transaction.set(messageRef, {
      'senderId': actor.uid,
      'senderName': actor.name,
      'text': text,
      'kind': 'system',
      'timestamp': FieldValue.serverTimestamp(),
    });
    return {
      'lastMessage': text,
      'lastMessageAt': FieldValue.serverTimestamp(),
      'lastMessageId': messageRef.id,
      'lastSenderId': actor.uid,
      'unreadCounts': _incrementUnreadCounts(
        unreadCounts,
        participants,
        actor.uid,
      ),
    };
  }

  Map<String, int> _incrementUnreadCounts(
    Object? source,
    List<String> participants,
    String senderUid,
  ) {
    final counts = _intMap(source);
    for (final participant in participants) {
      counts[participant] = participant == senderUid
          ? 0
          : (counts[participant] ?? 0) + 1;
    }
    return counts;
  }

  List<String> _strings(Object? value) {
    if (value is! Iterable) return <String>[];
    return value.whereType<String>().toList();
  }

  Map<String, int> _intMap(Object? value) {
    if (value is! Map) return <String, int>{};
    return {
      for (final entry in value.entries)
        if (entry.key is String)
          entry.key as String: entry.value is num
              ? (entry.value as num).toInt()
              : 0,
    };
  }

  Map<String, String> _stringMap(Object? value) {
    if (value is! Map) return <String, String>{};
    return {
      for (final entry in value.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    };
  }
}
