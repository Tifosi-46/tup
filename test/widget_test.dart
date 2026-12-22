import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tup/main.dart';

void main() {
  testWidgets('Follows Windows accent and system brightness', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final dispatcher = tester.platformDispatcher;
    addTearDown(dispatcher.clearPlatformBrightnessTestValue);
    dispatcher.platformBrightnessTestValue = Brightness.light;

    const channel = MethodChannel('tup/system_theme');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 0xffc83242);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const PortTester());
    await tester.pumpAndSettle();
    ColorScheme scheme() =>
        Theme.of(tester.element(find.byType(TesterPage))).colorScheme;
    expect(scheme(), ColorScheme.fromSeed(seedColor: const Color(0xffc83242)));

    dispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(scheme().brightness, Brightness.dark);

    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        const MethodCall('accentChanged', 0xff3377cc),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(
      scheme(),
      ColorScheme.fromSeed(
        seedColor: const Color(0xff3377cc),
        brightness: Brightness.dark,
      ),
    );
  });

  testWidgets('Shows endpoint controls and validates the port', (tester) async {
    await tester.pumpWidget(const PortTester());

    expect(find.text('TCP Server'), findsOneWidget);
    expect(find.text('UDP Group'), findsOneWidget);
    expect(find.text('127.0.0.1'), findsOneWidget);
    expect(find.text('暂无收发记录'), findsOneWidget);

    await tester.enterText(find.bySemanticsLabel('端口'), '65536');
    await tester.tap(find.text('启动'));
    await tester.pump();
    expect(find.textContaining('1–65535', findRichText: true), findsOneWidget);
  });
}
