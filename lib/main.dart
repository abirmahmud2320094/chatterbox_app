import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'firebase_options.dart';
import 'providers/app_providers.dart';
import 'screens/home_screen.dart';
import 'services/chat_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const ChatterBoxBootstrap());
}

class ChatterBoxBootstrap extends StatelessWidget {
  const ChatterBoxBootstrap({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<ChatRepository>(
          create: (_) => ChatRepository(FirebaseFirestore.instance),
        ),
        ChangeNotifierProvider<AuthProvider>(
          create: (context) => AuthProvider(context.read<ChatRepository>()),
        ),
        ChangeNotifierProxyProvider<AuthProvider, UserProvider>(
          create: (context) => UserProvider(context.read<ChatRepository>()),
          update: (_, auth, users) {
            users!.setUser(auth.user);
            return users;
          },
        ),
        ChangeNotifierProxyProvider<AuthProvider, ChatProvider>(
          create: (context) => ChatProvider(context.read<ChatRepository>()),
          update: (_, auth, chats) {
            chats!.setUser(auth.user, profile: auth.profile);
            return chats;
          },
        ),
        ChangeNotifierProxyProvider<AuthProvider, MessageProvider>(
          create: (context) => MessageProvider(context.read<ChatRepository>()),
          update: (_, auth, messages) {
            messages!.setUser(auth.user, profile: auth.profile);
            return messages;
          },
        ),
      ],
      child: const ChatterBoxApp(),
    );
  }
}

class ChatterBoxApp extends StatelessWidget {
  const ChatterBoxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ChatterBox',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF5F7FA),
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB)),
      ),
      home: const AuthGate(),
    );
  }
}
