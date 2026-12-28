import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookbook_app/models/in_app_notification.dart';
import 'package:lookbook_app/services/in_app_notification_service.dart';
import 'package:lookbook_app/widgets/in_app_notification_host.dart';

void main() {
  testWidgets('shows and dismisses an in-app notification', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: const Scaffold(body: Text('home')),
        builder: (context, child) {
          return InAppNotificationHost(child: child ?? const SizedBox.shrink());
        },
      ),
    );

    InAppNotificationService.instance.show(
      const InAppNotification(
        title: 'Student',
        message: 'this is a test message',
        type: InAppNotificationType.message,
        duration: Duration(seconds: 1),
      ),
    );
    await tester.pump();

    expect(find.text('Student'), findsOneWidget);
    expect(find.text('this is a test message'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('this is a test message'), findsNothing);
  });
}
