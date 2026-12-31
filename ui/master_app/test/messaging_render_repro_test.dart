import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shamiit_core/providers/messaging_provider.dart';
import 'package:shamiit_core/screens/messaging/messaging_screen.dart';
import 'package:shamiit_core/services/api_service.dart';
import 'package:shamiit_core/services/supabase_service.dart';

class _FakeMessagingNotifier extends MessagingNotifier {
  _FakeMessagingNotifier(super.api);

  @override
  Future<void> fetchMessages({bool useCache = true}) async {
    state = state.copyWith(
      isLoading: false,
      conversations: [
        ChatConversation(
          id: '11111111-1111-1111-1111-111111111111',
          name: 'Saksham',
          role: 'Platform Super Admin',
          phone: '',
          email: 'saksham@shamiit.com',
          type: 'direct',
          lastMessage: 'Hello from team',
          lastMessageTime: DateTime.now(),
          unreadCount: 0,
        ),
        ChatConversation(
          id: '22222222-2222-2222-2222-222222222222',
          name: 'Empty Role User',
          role: '',
          phone: null,
          email: 'empty@shamiit.com',
          type: 'direct',
          lastMessage: '',
          lastMessageTime: DateTime.now(),
          unreadCount: 0,
        ),
      ],
    );
  }

  @override
  Future<void> fetchChatHistory(String chatId, {bool refreshConversations = true, int limit = 50}) async {
    state = state.copyWith(isLoading: false, chatHistory: []);
  }

  @override
  Future<Map<String, dynamic>?> fetchContactDetails(String contactId) async => null;

  @override
  Future<List<Map<String, dynamic>>> searchUsers(String query) async => [
        {
          'id': '11111111-1111-1111-1111-111111111111',
          'full_name': 'Saksham',
          'email': 'saksham@shamiit.com',
          'role': 'Platform Super Admin',
        },
      ];
}

void main() {
  testWidgets('MessagingScreen center pane renders cleanly without Supabase realtime initialization', (tester) async {
    ApiService.isPlatformMode = true;
    ApiService.platformUser = {
      'id': '00000000-0000-0000-0000-000000000010',
      'full_name': 'Naresh Upadhyay',
      'role': 'platform_owner',
      'email': 'naresh@shamiit.com',
    };
    final prevRealtime = SupabaseService.enableRealtime;
    SupabaseService.enableRealtime = false;
    addTearDown(() {
      ApiService.isPlatformMode = false;
      ApiService.platformUser = null;
      SupabaseService.enableRealtime = prevRealtime;
    });

    await tester.binding.setSurfaceSize(const Size(1440, 900));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          messagingProvider.overrideWith((ref) => _FakeMessagingNotifier(ApiService())),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SelectionArea(
              child: MessagingScreen(role: 'platform_owner'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Verify no ErrorWidget ("Something went wrong") and all 3 columns rendered cleanly
    expect(find.text('Something went wrong while rendering this view.'), findsNothing);
    expect(find.text('Saksham'), findsWidgets);
    expect(find.text('Type your message...'), findsOneWidget);
    expect(find.text('Contact Details'), findsOneWidget);
    expect(find.textContaining('Staff ('), findsOneWidget);

    // Select second conversation with empty role & null phone to verify no RangeError
    await tester.tap(find.text('Empty Role User').first);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Something went wrong while rendering this view.'), findsNothing);
    expect(find.text('empty@shamiit.com'), findsWidgets);

    // Dispose timer cleanly before ending test
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });
}
