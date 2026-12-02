import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/chat_models.dart';
import '../providers/app_providers.dart';
import 'auth_screens.dart';
import 'chat_screens.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (auth.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return auth.user == null ? const LoginScreen() : const HomeScreen();
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;

  static const _titles = ['Users', 'Chats', 'Profile'];

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.profile;
    if (user == null) return const AuthGate();

    final pages = [
      UsersTab(currentUser: user, onOpenChat: _openChat),
      ChatsTab(currentUser: user, onOpenChat: _openChat),
      ProfileTab(currentUser: user),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_selectedIndex]),
        backgroundColor: const Color(0xFF2563EB),
        foregroundColor: Colors.white,
        actions: [
          if (_selectedIndex == 1)
            IconButton(
              tooltip: 'Create group',
              onPressed: () async {
                final room = await Navigator.of(context).push<ChatRoom>(
                  MaterialPageRoute(builder: (_) => const CreateGroupScreen()),
                );
                if (room != null && mounted) _openChat(room);
              },
              icon: const Icon(Icons.group_add_outlined),
            ),
        ],
      ),
      body: IndexedStack(index: _selectedIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() => _selectedIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Users',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'Chats',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }

  void _openChat(ChatRoom room) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => ChatScreen(room: room)));
  }
}

class UsersTab extends StatelessWidget {
  const UsersTab({
    required this.currentUser,
    required this.onOpenChat,
    super.key,
  });

  final AppUser currentUser;
  final ValueChanged<ChatRoom> onOpenChat;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<UserProvider>();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            onChanged: context.read<UserProvider>().setSearch,
            decoration: InputDecoration(
              hintText: 'Search users by name',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: provider.search.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      onPressed: () {
                        context.read<UserProvider>().setSearch('');
                      },
                      icon: const Icon(Icons.close),
                    ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
        Expanded(
          child: _UserList(
            provider: provider,
            onTap: (user) => _startDirectChat(context, user),
          ),
        ),
      ],
    );
  }

  Future<void> _startDirectChat(BuildContext context, AppUser user) async {
    try {
      final room = await context.read<ChatProvider>().openDirectChat(user);
      if (context.mounted) onOpenChat(room);
    } catch (error) {
      if (!context.mounted) return;
      _showError(context, AuthProvider.messageFor(error));
    }
  }
}

class _UserList extends StatelessWidget {
  const _UserList({required this.provider, required this.onTap});

  final UserProvider provider;
  final ValueChanged<AppUser> onTap;

  @override
  Widget build(BuildContext context) {
    if (provider.isLoading && provider.users.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (provider.error != null && provider.users.isEmpty) {
      return _ErrorPanel(message: provider.error!, onRetry: provider.refresh);
    }
    if (provider.users.isEmpty) {
      return Center(
        child: Text(
          provider.search.isEmpty
              ? 'No other users yet.'
              : 'No users match that name.',
        ),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 350) {
          provider.loadMore();
        }
        return false;
      },
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: provider.users.length + (provider.hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= provider.users.length) {
            return provider.isLoadingMore
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : const SizedBox(height: 32);
          }
          final user = provider.users[index];
          return ListTile(
            leading: CircleAvatar(
              child: Text(user.name.isEmpty ? '?' : user.name[0].toUpperCase()),
            ),
            title: Text(user.name),
            subtitle: Text(
              user.email,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chat_outlined),
            onTap: () => onTap(user),
          );
        },
      ),
    );
  }
}

class ChatsTab extends StatelessWidget {
  const ChatsTab({
    required this.currentUser,
    required this.onOpenChat,
    super.key,
  });

  final AppUser currentUser;
  final ValueChanged<ChatRoom> onOpenChat;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ChatProvider>();
    if (provider.isLoading && provider.rooms.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (provider.error != null && provider.rooms.isEmpty) {
      return _ErrorPanel(message: provider.error!, onRetry: provider.refresh);
    }
    if (provider.rooms.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'No conversations yet.\nChoose a user to start a chat, or create a group.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 350) provider.loadMore();
        return false;
      },
      child: ListView.builder(
        itemCount: provider.rooms.length + (provider.hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= provider.rooms.length) {
            return provider.isLoadingMore
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : const SizedBox(height: 32);
          }
          final room = provider.rooms[index];
          final unread = room.unreadFor(currentUser.uid);
          final lastMessage =
              room.lastSenderId == currentUser.uid &&
                  room.lastMessage.isNotEmpty
              ? 'You: ${room.lastMessage}'
              : room.lastMessage;
          return ListTile(
            leading: CircleAvatar(
              child: Icon(room.isGroup ? Icons.groups : Icons.person),
            ),
            title: Text(
              room.titleFor(currentUser.uid),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              lastMessage.isEmpty ? 'No messages yet' : lastMessage,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(_chatListTime(room.lastMessageAt)),
                if (unread > 0) ...[
                  const SizedBox(height: 5),
                  _UnreadBadge(count: unread),
                ],
              ],
            ),
            onTap: () => onOpenChat(room),
          );
        },
      ),
    );
  }
}

class ProfileTab extends StatelessWidget {
  const ProfileTab({required this.currentUser, super.key});

  final AppUser currentUser;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 42,
                child: Text(
                  currentUser.name.isEmpty
                      ? '?'
                      : currentUser.name[0].toUpperCase(),
                  style: const TextStyle(fontSize: 28),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                currentUser.name,
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(currentUser.email, textAlign: TextAlign.center),
              if (auth.error != null) ...[
                const SizedBox(height: 12),
                Text(
                  auth.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 28),
              FilledButton.tonalIcon(
                onPressed: auth.isLoading ? null : () => _logout(context),
                icon: const Icon(Icons.logout),
                label: const Text('Logout'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _logout(BuildContext context) async {
    try {
      await context.read<AuthProvider>().logout();
    } catch (error) {
      if (!context.mounted) return;
      _showError(context, AuthProvider.messageFor(error));
    }
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});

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
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onPrimary,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

String _chatListTime(DateTime? time) {
  if (time == null) return '';
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final date = DateTime(time.year, time.month, time.day);
  if (date == today) return DateFormat.jm().format(time);
  if (date == today.subtract(const Duration(days: 1))) return 'Yesterday';
  return DateFormat('MMM d').format(time);
}

void _showError(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
