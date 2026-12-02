# ChatterBox

ChatterBox is a Flutter group and one-to-one chat app backed by Firebase
Authentication and Cloud Firestore.

## Features

- Email/password registration and login with Firestore user profiles
- Searchable user directory and deterministic one-to-one conversations
- Group creation, member management, admin permissions, and system messages
- Realtime chat and message updates, unread counts, and read receipts
- Message history pagination and responsive loading/error/empty states
- Provider-based state management and Firestore security rules

## Run locally

1. Enable **Email/Password** sign-in in Firebase Authentication.
2. Ensure the FlutterFire configuration is generated for the platforms you
   intend to run.
3. Install dependencies and launch the app:

   ```sh
   flutter pub get
   flutter run
   ```

4. Deploy the Firestore rules and chat-list index after selecting the Firebase
   project in the Firebase CLI:

   ```sh
   firebase use <project-id>
   firebase deploy --only firestore
   ```

The app stores user profiles in `users/{uid}`, chat room summaries in `chats`,
and messages in each room's `messages` subcollection. Rules restrict chat and
message access to current participants.
