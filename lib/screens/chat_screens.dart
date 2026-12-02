import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/chat_models.dart';
import '../providers/app_providers.dart';

class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _nameController = TextEditingController();
  final Map<String, AppUser> _selectedMembers = {};
  bool _isSaving = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _createGroup() async {
    final name = _nameController.text.trim();
    if (name.isEmpty || name.length > 50 || _selectedMembers.length < 2) {
      _showMessage(
        name.isEmpty || name.length > 50
            ? 'Enter a group name of 1–50 characters.'
            : 'Select at least two other members.',
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final room = await context.read<ChatProvider>().createGroup(
        name: name,
        members: _selectedMembers.values.toList(),
      );
      if (mounted) Navigator.of(context).pop(room);
    } catch (error) {
      if (mounted) _showMessage(AuthProvider.messageFor(error));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final userProvider = context.watch<UserProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Create group')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                TextField(
                  controller: _nameController,
                  maxLength: 50,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Group name',
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                TextField(
                  onChanged: userProvider.setSearch,
                  decoration: const InputDecoration(
                    hintText: 'Find members by name',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${_selectedMembers.length} selected · select at least 2 other members',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _SelectableUserList(
              provider: userProvider,
              selectedIds: _selectedMembers.keys.toSet(),
              onChanged: (user, selected) {
                setState(() {
                  if (selected) {
                    _selectedMembers[user.uid] = user;
                  } else {
                    _selectedMembers.remove(user.uid);
                  }
                });
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isSaving ? null : _createGroup,
                  icon: _isSaving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.group_add),
                  label: const Text('Create group'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({required this.room, super.key});

  final ChatRoom room;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late MessageProvider _messageProvider;
  bool _opened = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messageProvider = context.read<MessageProvider>();
    if (!_opened) {
      _opened = true;
      unawaited(_messageProvider.openRoom(widget.room));
    }
  }

  @override
  void dispose() {
    _messageProvider.closeRoom(widget.room.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().profile;
    final rooms = context.watch<ChatProvider>().rooms;
    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final room = rooms.cast<ChatRoom?>().firstWhere(
      (item) => item?.id == widget.room.id,
      orElse: () => widget.room,
    )!;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              room.titleFor(user.uid),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (room.isGroup)
              Text(
                '${room.participants.length} members',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: Colors.white70),
              ),
          ],
        ),
        actions: [
          if (room.isGroup)
            IconButton(
              tooltip: 'Group details',
              icon: const Icon(Icons.info_outline),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => GroupDetailsScreen(room: widget.room),
                  ),
                );
              },
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _MessageList(room: room, currentUser: user),
          ),
          _MessageComposer(room: room),
        ],
      ),
    );
  }
}

class _MessageList extends StatefulWidget {
  const _MessageList({required this.room, required this.currentUser});

  final ChatRoom room;
  final AppUser currentUser;

  @override
  State<_MessageList> createState() => _MessageListState();
}

class _MessageListState extends State<_MessageList> {
  final _scrollController = ScrollController();
  String? _newestMessageId;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<MessageProvider>();
    final messages = provider.messages;
    final newestId = messages.isEmpty ? null : messages.first.id;
    if (newestId != _newestMessageId) {
      final wasNearBottom =
          !_scrollController.hasClients ||
          _scrollController.position.pixels < 100;
      _newestMessageId = newestId;
      if (wasNearBottom) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) _scrollController.jumpTo(0);
        });
      }
    }

    if (provider.isLoading && messages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (provider.error != null && messages.isEmpty) {
      return _ChatErrorPanel(
        message: provider.error!,
        onRetry: () => provider.retry(widget.room),
      );
    }
    if (messages.isEmpty) {
      return const Center(child: Text('No messages yet. Say hello!'));
    }

    return Column(
      children: [
        if (provider.error != null)
          MaterialBanner(
            content: Text(provider.error!),
            actions: [
              TextButton(
                onPressed: () => provider.retry(widget.room),
                child: const Text('Retry'),
              ),
            ],
          ),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification.metrics.pixels >=
                  notification.metrics.maxScrollExtent - 250) {
                provider.loadOlder();
              }
              return false;
            },
            child: ListView.builder(
              controller: _scrollController,
              reverse: true,
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
              itemCount: messages.length + (provider.isLoadingMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= messages.length) {
                  return const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final message = messages[index];
                final showDate =
                    message.timestamp != null &&
                    (index == messages.length - 1 ||
                        !_sameDay(
                          message.timestamp!,
                          messages[index + 1].timestamp,
                        ));
                return Column(
                  children: [
                    if (showDate) _DateSeparator(date: message.timestamp!),
                    _MessageBubble(
                      message: message,
                      isMine: message.senderId == widget.currentUser.uid,
                      showSender:
                          widget.room.isGroup &&
                          message.senderId != widget.currentUser.uid &&
                          !message.isSystem,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.isMine,
    required this.showSender,
  });

  final ChatMessage message;
  final bool isMine;
  final bool showSender;

  @override
  Widget build(BuildContext context) {
    if (message.isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Text(
                message.text,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        ),
      );
    }

    final alignment = isMine ? Alignment.centerRight : Alignment.centerLeft;
    final color = isMine
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.surfaceContainerHighest;
    final foreground = isMine
        ? Theme.of(context).colorScheme.onPrimary
        : Theme.of(context).colorScheme.onSurface;

    return Align(
      alignment: alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(isMine ? 16 : 4),
              bottomRight: Radius.circular(isMine ? 4 : 16),
            ),
          ),
          child: Column(
            crossAxisAlignment: isMine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              if (showSender)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    message.senderName.isEmpty
                        ? 'Unknown user'
                        : message.senderName,
                    style: TextStyle(
                      color: foreground.withValues(alpha: 0.75),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              Text(
                message.text,
                softWrap: true,
                style: TextStyle(color: foreground),
              ),
              const SizedBox(height: 3),
              Text(
                message.timestamp == null
                    ? 'Sending…'
                    : DateFormat.jm().format(message.timestamp!),
                style: TextStyle(
                  color: foreground.withValues(alpha: 0.7),
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DateSeparator extends StatelessWidget {
  const _DateSeparator({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final day = DateTime(date.year, date.month, date.day);
    final currentDay = DateTime(today.year, today.month, today.day);
    final label = day == currentDay
        ? 'Today'
        : day == currentDay.subtract(const Duration(days: 1))
        ? 'Yesterday'
        : DateFormat.yMMMd().format(date);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Text(label, style: Theme.of(context).textTheme.labelSmall),
      ),
    );
  }
}

class _MessageComposer extends StatefulWidget {
  const _MessageComposer({required this.room});

  final ChatRoom room;

  @override
  State<_MessageComposer> createState() => _MessageComposerState();
}

class _MessageComposerState extends State<_MessageComposer> {
  final _controller = TextEditingController();
  bool _hasText = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || widget.room.readOnly) return;
    try {
      await context.read<MessageProvider>().sendText(widget.room, text);
      _controller.clear();
      if (mounted) setState(() => _hasText = false);
    } catch (error) {
      if (mounted) _showMessage(AuthProvider.messageFor(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<MessageProvider>();
    final disabled = !_hasText || provider.isSending || widget.room.readOnly;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                minLines: 1,
                maxLines: 5,
                maxLength: 4000,
                enabled: !provider.isSending && !widget.room.readOnly,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: widget.room.readOnly
                      ? 'This chat is read-only'
                      : 'Message',
                  counterText: '',
                  filled: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                ),
                onChanged: (value) =>
                    setState(() => _hasText = value.trim().isNotEmpty),
                onSubmitted: (_) => _send(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: 'Send message',
              onPressed: disabled ? null : _send,
              icon: provider.isSending
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send),
            ),
          ],
        ),
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class GroupDetailsScreen extends StatelessWidget {
  const GroupDetailsScreen({required this.room, super.key});

  final ChatRoom room;

  @override
  Widget build(BuildContext context) {
    final currentUser = context.watch<AuthProvider>().profile;
    final chatProvider = context.watch<ChatProvider>();
    if (currentUser == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final currentRoom = chatProvider.rooms.cast<ChatRoom?>().firstWhere(
      (item) => item?.id == room.id,
      orElse: () => room,
    )!;
    final isAdmin = currentRoom.adminIds.contains(currentUser.uid);

    return Scaffold(
      appBar: AppBar(title: const Text('Group details')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  currentRoom.titleFor(currentUser.uid),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              if (isAdmin)
                IconButton(
                  tooltip: 'Rename group',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _renameGroup(context, currentRoom),
                ),
            ],
          ),
          Text('${currentRoom.participants.length} members'),
          if (isAdmin)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: chatProvider.isSaving
                    ? null
                    : () => _addMembers(context, currentRoom),
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Add members'),
              ),
            ),
          const Divider(height: 24),
          for (final uid in currentRoom.participants)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                child: Text(_initialFor(currentRoom.participantNames[uid])),
              ),
              title: Text(currentRoom.participantNames[uid] ?? 'Unknown user'),
              subtitle: currentRoom.adminIds.contains(uid)
                  ? const Text('Admin')
                  : null,
              trailing: isAdmin && uid != currentUser.uid
                  ? IconButton(
                      tooltip: 'Remove member',
                      icon: const Icon(Icons.person_remove_outlined),
                      onPressed: chatProvider.isSaving
                          ? null
                          : () => _removeMember(context, currentRoom, uid),
                    )
                  : null,
            ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: chatProvider.isSaving
                ? null
                : () => _leaveGroup(context, currentRoom),
            icon: const Icon(Icons.exit_to_app),
            label: const Text('Leave group'),
          ),
        ],
      ),
    );
  }

  Future<void> _renameGroup(BuildContext context, ChatRoom room) async {
    final controller = TextEditingController(text: room.groupName ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename group'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 50,
          decoration: const InputDecoration(
            labelText: 'Group name',
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || !context.mounted) return;
    try {
      await context.read<ChatProvider>().renameGroup(room.id, name);
    } catch (error) {
      if (context.mounted) {
        _showMessage(context, AuthProvider.messageFor(error));
      }
    }
  }

  Future<void> _addMembers(BuildContext context, ChatRoom room) async {
    final selected = await showDialog<List<AppUser>>(
      context: context,
      builder: (_) =>
          MemberSelectionDialog(excludedIds: room.participants.toSet()),
    );
    if (selected == null || selected.isEmpty || !context.mounted) return;
    try {
      await context.read<ChatProvider>().addMembers(room.id, selected);
    } catch (error) {
      if (context.mounted) {
        _showMessage(context, AuthProvider.messageFor(error));
      }
    }
  }

  Future<void> _removeMember(
    BuildContext context,
    ChatRoom room,
    String memberUid,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove member?'),
        content: Text(
          'Remove ${room.participantNames[memberUid] ?? 'this user'} from the group?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await context.read<ChatProvider>().removeMember(room.id, memberUid);
    } catch (error) {
      if (context.mounted) {
        _showMessage(context, AuthProvider.messageFor(error));
      }
    }
  }

  Future<void> _leaveGroup(BuildContext context, ChatRoom room) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave group?'),
        content: const Text(
          'You will no longer receive messages from this group.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await context.read<ChatProvider>().leaveGroup(room.id);
      if (context.mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (error) {
      if (context.mounted) {
        _showMessage(context, AuthProvider.messageFor(error));
      }
    }
  }
}

class MemberSelectionDialog extends StatefulWidget {
  const MemberSelectionDialog({required this.excludedIds, super.key});

  final Set<String> excludedIds;

  @override
  State<MemberSelectionDialog> createState() => _MemberSelectionDialogState();
}

class _MemberSelectionDialogState extends State<MemberSelectionDialog> {
  final Map<String, AppUser> _selectedUsers = {};

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<UserProvider>();
    return AlertDialog(
      title: const Text('Select members'),
      content: SizedBox(
        width: 420,
        height: 480,
        child: Column(
          children: [
            TextField(
              onChanged: provider.setSearch,
              decoration: const InputDecoration(
                hintText: 'Search users',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _SelectableUserList(
                provider: provider,
                selectedIds: _selectedUsers.keys.toSet(),
                excludedIds: widget.excludedIds,
                onChanged: (user, selected) {
                  setState(() {
                    if (selected) {
                      _selectedUsers[user.uid] = user;
                    } else {
                      _selectedUsers.remove(user.uid);
                    }
                  });
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _selectedUsers.isEmpty
              ? null
              : () => Navigator.pop(context, _selectedUsers.values.toList()),
          child: Text('Add (${_selectedUsers.length})'),
        ),
      ],
    );
  }
}

class _SelectableUserList extends StatelessWidget {
  const _SelectableUserList({
    required this.provider,
    required this.selectedIds,
    required this.onChanged,
    this.excludedIds = const {},
  });

  final UserProvider provider;
  final Set<String> selectedIds;
  final Set<String> excludedIds;
  final void Function(AppUser user, bool selected) onChanged;

  @override
  Widget build(BuildContext context) {
    final users = provider.users
        .where((user) => !excludedIds.contains(user.uid))
        .toList();
    if (provider.isLoading && users.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (provider.error != null && users.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(provider.error!, textAlign: TextAlign.center),
            TextButton(onPressed: provider.refresh, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (users.isEmpty) {
      return Center(
        child: Text(
          provider.search.isEmpty ? 'No users available.' : 'No users found.',
        ),
      );
    }
    return ListView.builder(
      itemCount: users.length + (provider.hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= users.length) {
          if (provider.hasMore && !provider.isLoadingMore) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              provider.loadMore();
            });
          }
          return provider.isLoadingMore
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: CircularProgressIndicator()),
                )
              : const SizedBox(height: 20);
        }
        final user = users[index];
        final selected = selectedIds.contains(user.uid);
        return CheckboxListTile(
          value: selected,
          title: Text(user.name),
          subtitle: Text(
            user.email,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onChanged: (value) => onChanged(user, value == true),
        );
      },
    );
  }
}

class _ChatErrorPanel extends StatelessWidget {
  const _ChatErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

bool _sameDay(DateTime first, DateTime? second) {
  if (second == null) return false;
  return first.year == second.year &&
      first.month == second.month &&
      first.day == second.day;
}

void _showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

String _initialFor(String? value) {
  final name = value?.trim() ?? '';
  return name.isEmpty ? 'U' : name.substring(0, 1).toUpperCase();
}
