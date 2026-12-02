import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase_auth;
import 'package:flutter/foundation.dart';

import '../models/chat_models.dart';
import '../services/chat_repository.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider(this._repository, {firebase_auth.FirebaseAuth? auth})
    : _auth = auth ?? firebase_auth.FirebaseAuth.instance {
    _user = _auth.currentUser;
    _isLoading = _user != null;
    _authSubscription = _auth.authStateChanges().listen(
      (user) {
        if (_operationInProgress || user?.uid == _user?.uid) return;
        _user = user;
        _profile = user == null ? null : AppUser.fromAuthUser(user);
        _error = null;
        _isLoading = user != null;
        notifyListeners();
        if (user != null) unawaited(_restoreProfile(user));
      },
      onError: (Object error) {
        _error = messageFor(error);
        _isLoading = false;
        notifyListeners();
      },
    );
    if (_user != null) unawaited(_restoreProfile(_user!));
  }

  final ChatRepository _repository;
  final firebase_auth.FirebaseAuth _auth;
  late final StreamSubscription<firebase_auth.User?> _authSubscription;
  firebase_auth.User? _user;
  AppUser? _profile;
  bool _isLoading = false;
  bool _operationInProgress = false;
  String? _error;

  firebase_auth.User? get user => _user;
  AppUser? get profile =>
      _user == null ? null : _profile ?? AppUser.fromAuthUser(_user!);
  bool get isLoading => _isLoading;
  String? get error => _error;

  Future<void> login({required String email, required String password}) async {
    _startOperation();
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) throw StateError('Authentication returned no user.');

      final profile = await _repository.saveUserProfile(
        user,
        isNewAccount: false,
      );
      _user = user;
      _profile = profile;
      _error = null;
    } catch (error) {
      _user = _auth.currentUser;
      _profile = _user == null ? null : AppUser.fromAuthUser(_user!);
      _error = messageFor(error);
      rethrow;
    } finally {
      _finishOperation();
    }
  }

  Future<void> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty || trimmedName.length > 50) {
      throw ArgumentError('Name must be between 1 and 50 characters.');
    }

    _startOperation();
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) throw StateError('Authentication returned no user.');

      await user.updateDisplayName(trimmedName);
      await user.reload();
      final currentUser = _auth.currentUser ?? user;
      final profile = await _repository.saveUserProfile(
        currentUser,
        name: trimmedName,
        isNewAccount: true,
      );
      _user = currentUser;
      _profile = profile;
      _error = null;
    } catch (error) {
      _user = _auth.currentUser;
      _profile = _user == null ? null : AppUser.fromAuthUser(_user!);
      _error = messageFor(error);
      rethrow;
    } finally {
      _finishOperation();
    }
  }

  Future<void> logout() async {
    _startOperation();
    try {
      await _auth.signOut();
      _user = null;
      _profile = null;
      _error = null;
    } catch (error) {
      _error = messageFor(error);
      rethrow;
    } finally {
      _finishOperation();
    }
  }

  void _startOperation() {
    _operationInProgress = true;
    _isLoading = true;
    _error = null;
    notifyListeners();
  }

  void _finishOperation() {
    _operationInProgress = false;
    _isLoading = false;
    notifyListeners();
  }

  Future<void> _restoreProfile(firebase_auth.User user) async {
    try {
      final profile = await _repository.saveUserProfile(
        user,
        isNewAccount: false,
      );
      _profile = profile;
      _error = null;
    } catch (error) {
      _error = messageFor(error);
    } finally {
      if (_user?.uid == user.uid) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  static String messageFor(Object error) {
    if (error is firebase_auth.FirebaseAuthException) {
      switch (error.code) {
        case 'user-not-found':
        case 'invalid-credential':
        case 'wrong-password':
          return 'Email or password is incorrect.';
        case 'email-already-in-use':
          return 'This email is already registered.';
        case 'weak-password':
          return 'Password must be at least 6 characters.';
        case 'invalid-email':
          return 'Enter a valid email address.';
        case 'too-many-requests':
          return 'Too many attempts. Please try again later.';
        default:
          return error.message ?? 'Authentication failed.';
      }
    }
    if (error is FirebaseException) {
      return 'Firebase error (${error.code}). Check your connection and permissions.';
    }
    if (error is ArgumentError) {
      return error.message?.toString() ?? 'Invalid input.';
    }
    if (error is StateError) return error.message;
    return 'Something went wrong. Please try again.';
  }

  @override
  void dispose() {
    unawaited(_authSubscription.cancel());
    super.dispose();
  }
}

class UserProvider extends ChangeNotifier {
  UserProvider(this._repository);

  final ChatRepository _repository;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _subscription;
  Timer? _searchTimer;
  String? _uid;
  String _search = '';
  DocumentSnapshot<Map<String, dynamic>>? _lastDocument;
  bool _hasLoadedOlder = false;
  final Map<String, AppUser> _usersById = {};
  List<String> _firstPageIds = [];
  final List<String> _olderPageIds = [];
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _error;

  List<AppUser> get users {
    final seen = <String>{};
    return [
      for (final uid in [..._firstPageIds, ..._olderPageIds])
        if (uid != _uid && seen.add(uid) && _usersById[uid] != null)
          _usersById[uid]!,
    ];
  }

  String get search => _search;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasMore => _hasMore;
  String? get error => _error;

  void setUser(firebase_auth.User? user) {
    final nextUid = user?.uid;
    if (_uid == nextUid) return;
    _uid = nextUid;
    _searchTimer?.cancel();
    _cancelSubscription();
    _reset();
    if (nextUid != null) _subscribe();
  }

  void setSearch(String value) {
    final nextSearch = value.trim().toLowerCase();
    if (_search == nextSearch) return;
    _search = nextSearch;
    _searchTimer?.cancel();
    _cancelSubscription();
    _reset();
    if (_uid != null) {
      _isLoading = true;
      notifyListeners();
      _searchTimer = Timer(const Duration(milliseconds: 250), _subscribe);
    }
  }

  void refresh() {
    _searchTimer?.cancel();
    _cancelSubscription();
    _reset();
    if (_uid != null) _subscribe();
  }

  void _subscribe() {
    final uid = _uid;
    if (uid == null) return;
    _isLoading = true;
    _error = null;
    _subscription = _repository
        .watchUsers(_search)
        .listen(
          (snapshot) {
            if (!_hasLoadedOlder) {
              _lastDocument = snapshot.docs.isEmpty ? null : snapshot.docs.last;
              _hasMore = snapshot.docs.length == ChatRepository.pageSize;
            }
            _firstPageIds = snapshot.docs
                .map((document) {
                  _usersById[document.id] = AppUser.fromDocument(document);
                  return document.id;
                })
                .where((id) => id != uid)
                .toList();
            _isLoading = false;
            _error = null;
            notifyListeners();
          },
          onError: (Object error) {
            _isLoading = false;
            _error = AuthProvider.messageFor(error);
            notifyListeners();
          },
        );
  }

  Future<void> loadMore() async {
    final uid = _uid;
    final cursor = _lastDocument;
    if (uid == null || cursor == null || !_hasMore || _isLoadingMore) return;

    _isLoadingMore = true;
    _error = null;
    notifyListeners();
    final requestedSearch = _search;
    try {
      final snapshot = await _repository.fetchMoreUsers(
        search: requestedSearch,
        after: cursor,
      );
      if (_uid != uid || _search != requestedSearch) return;
      for (final document in snapshot.docs) {
        _usersById[document.id] = AppUser.fromDocument(document);
        if (document.id != uid && !_olderPageIds.contains(document.id)) {
          _olderPageIds.add(document.id);
        }
      }
      _hasLoadedOlder = true;
      if (snapshot.docs.isNotEmpty) {
        _lastDocument = snapshot.docs.last;
      } else {
        _hasMore = false;
      }
      _hasMore = snapshot.docs.length == ChatRepository.pageSize;
    } catch (error) {
      _error = AuthProvider.messageFor(error);
    } finally {
      _isLoadingMore = false;
      notifyListeners();
    }
  }

  void _reset() {
    _usersById.clear();
    _firstPageIds = [];
    _olderPageIds.clear();
    _lastDocument = null;
    _hasLoadedOlder = false;
    _isLoading = _uid != null;
    _isLoadingMore = false;
    _hasMore = true;
    _error = null;
    notifyListeners();
  }

  void _cancelSubscription() {
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _cancelSubscription();
    super.dispose();
  }
}

class ChatProvider extends ChangeNotifier {
  ChatProvider(this._repository);

  final ChatRepository _repository;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _subscription;
  firebase_auth.User? _firebaseUser;
  AppUser? _currentUser;
  DocumentSnapshot<Map<String, dynamic>>? _lastDocument;
  bool _hasLoadedOlder = false;
  final Map<String, ChatRoom> _roomsById = {};
  List<String> _firstPageIds = [];
  final List<String> _olderPageIds = [];
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _isSaving = false;
  bool _hasMore = true;
  String? _error;

  List<ChatRoom> get rooms {
    final seen = <String>{};
    return [
      for (final id in [..._firstPageIds, ..._olderPageIds])
        if (seen.add(id) && _roomsById[id] != null) _roomsById[id]!,
    ];
  }

  AppUser? get currentUser => _currentUser;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get isSaving => _isSaving;
  bool get hasMore => _hasMore;
  String? get error => _error;

  void setUser(firebase_auth.User? user, {AppUser? profile}) {
    if (_firebaseUser?.uid == user?.uid) {
      if (user != null &&
          profile != null &&
          (_currentUser?.name != profile.name ||
              _currentUser?.email != profile.email)) {
        _currentUser = profile;
      }
      return;
    }
    _firebaseUser = user;
    _currentUser = user == null ? null : profile ?? AppUser.fromAuthUser(user);
    _cancelSubscription();
    _reset();
    if (user != null) _subscribe();
  }

  Future<ChatRoom> openDirectChat(AppUser otherUser) async {
    final user = _currentUser;
    if (user == null) throw StateError('Sign in before starting a chat.');
    if (user.uid == otherUser.uid) {
      throw ArgumentError('You cannot start a chat with yourself.');
    }
    return _runWrite(() => _repository.findOrCreateDirectRoom(user, otherUser));
  }

  Future<ChatRoom> createGroup({
    required String name,
    required List<AppUser> members,
  }) async {
    final user = _currentUser;
    if (user == null) throw StateError('Sign in before creating a group.');
    return _runWrite(
      () => _repository.createGroup(
        name: name,
        creator: user,
        selectedMembers: members,
      ),
    );
  }

  Future<void> addMembers(String roomId, List<AppUser> members) async {
    final user = _currentUser;
    if (user == null) throw StateError('You are signed out.');
    await _runWrite(
      () => _repository.addGroupMembers(
        roomId: roomId,
        actor: user,
        newMembers: members,
      ),
    );
  }

  Future<void> removeMember(String roomId, String memberUid) async {
    final user = _currentUser;
    if (user == null) throw StateError('You are signed out.');
    await _runWrite(
      () => _repository.removeGroupMember(
        roomId: roomId,
        actor: user,
        memberUid: memberUid,
      ),
    );
  }

  Future<void> renameGroup(String roomId, String name) async {
    final user = _currentUser;
    if (user == null) throw StateError('You are signed out.');
    await _runWrite(
      () => _repository.renameGroup(roomId: roomId, actor: user, name: name),
    );
  }

  Future<void> leaveGroup(String roomId) async {
    final user = _currentUser;
    if (user == null) throw StateError('You are signed out.');
    await _runWrite(() => _repository.leaveGroup(roomId: roomId, actor: user));
  }

  void refresh() {
    _cancelSubscription();
    _reset();
    if (_firebaseUser != null) _subscribe();
  }

  Future<T> _runWrite<T>(Future<T> Function() action) async {
    _isSaving = true;
    _error = null;
    notifyListeners();
    try {
      return await action();
    } catch (error) {
      _error = AuthProvider.messageFor(error);
      rethrow;
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  void _subscribe() {
    final uid = _firebaseUser?.uid;
    if (uid == null) return;
    _isLoading = true;
    _error = null;
    _subscription = _repository
        .watchChats(uid)
        .listen(
          (snapshot) {
            if (!_hasLoadedOlder) {
              _lastDocument = snapshot.docs.isEmpty ? null : snapshot.docs.last;
              _hasMore = snapshot.docs.length == ChatRepository.pageSize;
            }
            _firstPageIds = snapshot.docs.map((document) {
              _roomsById[document.id] = ChatRoom.fromDocument(document);
              return document.id;
            }).toList();
            _isLoading = false;
            _error = null;
            notifyListeners();
          },
          onError: (Object error) {
            _isLoading = false;
            _error = AuthProvider.messageFor(error);
            notifyListeners();
          },
        );
  }

  Future<void> loadMore() async {
    final uid = _firebaseUser?.uid;
    final cursor = _lastDocument;
    if (uid == null || cursor == null || !_hasMore || _isLoadingMore) return;

    _isLoadingMore = true;
    _error = null;
    notifyListeners();
    try {
      final snapshot = await _repository.fetchMoreChats(
        uid: uid,
        after: cursor,
      );
      if (_firebaseUser?.uid != uid) return;
      for (final document in snapshot.docs) {
        _roomsById[document.id] = ChatRoom.fromDocument(document);
        if (!_olderPageIds.contains(document.id)) {
          _olderPageIds.add(document.id);
        }
      }
      _hasLoadedOlder = true;
      if (snapshot.docs.isNotEmpty) {
        _lastDocument = snapshot.docs.last;
      } else {
        _hasMore = false;
      }
      _hasMore = snapshot.docs.length == ChatRepository.pageSize;
    } catch (error) {
      _error = AuthProvider.messageFor(error);
    } finally {
      _isLoadingMore = false;
      notifyListeners();
    }
  }

  void _reset() {
    _roomsById.clear();
    _firstPageIds = [];
    _olderPageIds.clear();
    _lastDocument = null;
    _hasLoadedOlder = false;
    _isLoading = _firebaseUser != null;
    _isLoadingMore = false;
    _isSaving = false;
    _hasMore = true;
    _error = null;
    notifyListeners();
  }

  void _cancelSubscription() {
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  @override
  void dispose() {
    _cancelSubscription();
    super.dispose();
  }
}

class MessageProvider extends ChangeNotifier {
  MessageProvider(this._repository);

  final ChatRepository _repository;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _subscription;
  firebase_auth.User? _user;
  String? _roomId;
  final Map<String, ChatMessage> _messagesById = {};
  DocumentSnapshot<Map<String, dynamic>>? _oldestDocument;
  AppUser? _profile;
  bool _hasLoadedOlder = false;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _isSending = false;
  bool _hasMore = false;
  String? _error;

  List<ChatMessage> get messages {
    final values = _messagesById.values.toList();
    values.sort((first, second) {
      if (first.timestamp == null && second.timestamp != null) return -1;
      if (first.timestamp != null && second.timestamp == null) return 1;
      if (first.timestamp == null || second.timestamp == null) return 0;
      return second.timestamp!.compareTo(first.timestamp!);
    });
    return values;
  }

  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get isSending => _isSending;
  bool get hasMore => _hasMore;
  String? get error => _error;

  void setUser(firebase_auth.User? user, {AppUser? profile}) {
    if (_user?.uid == user?.uid) {
      if (profile != null) _profile = profile;
      return;
    }
    _user = user;
    _profile = user == null ? null : profile ?? AppUser.fromAuthUser(user);
    _closeRoom();
  }

  Future<void> openRoom(ChatRoom room) async {
    final user = _user;
    if (user == null) throw StateError('You are signed out.');
    if (_roomId != room.id) {
      _closeRoom();
      _roomId = room.id;
      _isLoading = true;
      _error = null;
      notifyListeners();
      _subscription = _repository
          .watchMessages(room.id)
          .listen(
            (snapshot) {
              if (!_hasLoadedOlder) {
                _oldestDocument = snapshot.docs.isEmpty
                    ? null
                    : snapshot.docs.last;
                _hasMore = snapshot.docs.length == ChatRepository.pageSize;
              }
              for (final document in snapshot.docs) {
                _messagesById[document.id] = ChatMessage.fromDocument(document);
              }
              _isLoading = false;
              _error = null;
              notifyListeners();
            },
            onError: (Object error) {
              _isLoading = false;
              _error = AuthProvider.messageFor(error);
              notifyListeners();
            },
          );
    }

    try {
      await _repository.markRead(roomId: room.id, uid: user.uid);
    } catch (error) {
      _error = AuthProvider.messageFor(error);
      notifyListeners();
    }
  }

  Future<void> loadOlder() async {
    final roomId = _roomId;
    final cursor = _oldestDocument;
    if (roomId == null || cursor == null || !_hasMore || _isLoadingMore) return;

    _isLoadingMore = true;
    _error = null;
    notifyListeners();
    try {
      final snapshot = await _repository.fetchOlderMessages(
        roomId: roomId,
        before: cursor,
      );
      if (_roomId != roomId) return;
      for (final document in snapshot.docs) {
        _messagesById[document.id] = ChatMessage.fromDocument(document);
      }
      _hasLoadedOlder = true;
      if (snapshot.docs.isNotEmpty) {
        _oldestDocument = snapshot.docs.last;
      } else {
        _hasMore = false;
      }
      _hasMore = snapshot.docs.length == ChatRepository.pageSize;
    } catch (error) {
      _error = AuthProvider.messageFor(error);
    } finally {
      _isLoadingMore = false;
      notifyListeners();
    }
  }

  Future<void> sendText(ChatRoom room, String text) async {
    final user = _user;
    if (user == null) throw StateError('You are signed out.');
    final sender = _profile ?? AppUser.fromAuthUser(user);
    _isSending = true;
    _error = null;
    notifyListeners();
    try {
      await _repository.sendText(room: room, sender: sender, text: text);
    } catch (error) {
      _error = AuthProvider.messageFor(error);
      rethrow;
    } finally {
      _isSending = false;
      notifyListeners();
    }
  }

  Future<void> retry(ChatRoom room) async {
    _closeRoom();
    await openRoom(room);
  }

  void closeRoom(String roomId) {
    if (_roomId != roomId) return;
    _closeRoom();
  }

  void _closeRoom() {
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    _roomId = null;
    _messagesById.clear();
    _oldestDocument = null;
    _hasLoadedOlder = false;
    _isLoading = false;
    _isLoadingMore = false;
    _isSending = false;
    _hasMore = false;
    _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    final subscription = _subscription;
    if (subscription != null) unawaited(subscription.cancel());
    super.dispose();
  }
}
