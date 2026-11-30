import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Number of event-loop turns [settlePlaybackAsync] drains.
///
/// Three turns are required for the current playback wiring: the first lets the
/// engine bridge's serialized queue-mutation chain resolve its awaited engine
/// command, the second lets the resulting state stream reach the playback
/// controller, and the third lets the persistence coordinator's write chain
/// pick up the controller's snapshot. Persistence assertions should still
/// prefer `controller.flushPendingWrites()` over relying on this count.
const int playbackSettleEventTurns = 3;

/// Lets queued microtasks and async repository/engine-bridge work settle
/// between assertions outside a widget test.
Future<void> settlePlaybackAsync() async {
  for (int i = 0; i < playbackSettleEventTurns; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Drains real async engine-bridge and repository work inside a widget test.
Future<void> settlePlaybackWidget(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() async {
    await settlePlaybackAsync();
  });
  await tester.pump();
}

/// Restores the test binding to `resumed` through valid lifecycle transitions.
void resumeFromPaused(WidgetTester tester) {
  final TestWidgetsFlutterBinding binding = tester.binding;

  if (binding.lifecycleState == AppLifecycleState.paused) {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  }

  if (binding.lifecycleState == AppLifecycleState.hidden) {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  }

  if (binding.lifecycleState == AppLifecycleState.inactive) {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }
}
