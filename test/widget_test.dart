// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';

import 'package:chatterbox_app/services/chat_repository.dart';

void main() {
  test('direct room IDs are deterministic regardless of UID order', () {
    expect(ChatRepository.directRoomId('user-b', 'user-a'), 'user-a_user-b');
    expect(ChatRepository.directRoomId('user-a', 'user-b'), 'user-a_user-b');
  });

  test('a user cannot create a direct room with themselves', () {
    expect(
      () => ChatRepository.directRoomId('user-a', 'user-a'),
      throwsArgumentError,
    );
  });
}
