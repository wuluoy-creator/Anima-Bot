import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:animabot/core/bridge/AnimaBotRuntimeBridge.dart';
import 'package:animabot/core/link/CoreLinkCodec.dart';
import 'package:animabot/core/link/CoreLinkProtocol.dart';
import 'package:animabot/core/logging/ClientLogger.dart';
import 'package:animabot/core/notifications/AppNotificationService.dart';
import 'package:animabot/core/proxy/generated/CoreProxyClients.g.dart';
import 'package:animabot/core/proxy/generated/CoreProxyModels.g.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('animabot/runtime');
  late _NotificationBridge bridge;
  late AppNotificationService service;
  var isForeground = false;

  setUpAll(ClientLogger.initialize);

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    isForeground = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expectSync(call.method, 'applicationIsForeground');
          return isForeground;
        });
    bridge = _NotificationBridge();
    service = AppNotificationService(clients: GeneratedCoreProxyClients(bridge))
      ..initialize();
    service.didChangeAppLifecycleState(AppLifecycleState.paused);
  });

  tearDown(() async {
    await service.dispose();
    await bridge.events.close();
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('background notifications preserve content and chat activation', () async {
    await bridge.notify('background');
    expect(bridge.sent, [
      {'title': 'Anima-Bot', 'message': 'Reply ready', 'chatId': 'chat-1'},
    ]);
    expect(bridge.acknowledged, ['background']);
  });

  test('completed replies get a localized title suffix', () async {
    await bridge.notify('completed', notificationType: 'ai_message_completed');
    expect(bridge.sent, [
      {
        'title': 'Anima-Bot · Completed',
        'message': 'Reply ready',
        'chatId': 'chat-1',
      },
    ]);
  });

  test('Android does not deliver events in the foreground', () async {
    service.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await bridge.notify('foreground');
    expect(bridge.sent, isEmpty);
    expect(bridge.acknowledged, ['foreground']);
  });

  test('Windows uses the native foreground state', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    isForeground = true;
    await bridge.notify('foreground');
    isForeground = false;
    await bridge.notify('background');
    expect(bridge.sent, hasLength(1));
    expect(bridge.acknowledged, ['foreground', 'background']);
  });

  test('replayed pending events share one notification and acknowledgement', () async {
    bridge.sendGate = Completer<void>();
    final done = bridge.notify('replayed');
    bridge.events.add(bridge.lastEvent!);
    await Future<void>.delayed(Duration.zero);
    expect(bridge.sent, hasLength(1));
    bridge.sendGate!.complete();
    await done;
    expect(bridge.acknowledged, ['replayed']);
  });
}

class _NotificationBridge extends AnimaBotRuntimeBridge {
  final events = StreamController<CoreEvent>();
  final sent = <Object?>[];
  final acknowledged = <String>[];
  late CoreWatchRequest watch;
  final _pending = <String, Completer<void>>{};
  Completer<void>? sendGate;
  CoreEvent? lastEvent;

  Future<void> notify(String id, {String notificationType = 'reply'}) {
    final done = Completer<void>();
    _pending[id] = done;
    lastEvent = CoreEvent.raw(
      requestId: watch.requestId,
      target: watch.target,
      propertyName: watch.propertyName,
      kind: 'Changed',
      valueBytes: encodeCoreLink({
        'requestId': id,
        'kind': RuntimeHostInteractionKind.appNotification.toJson(),
        for (final field in [
          'browserAutomation',
          'browserSession',
          'webVisit',
          'composeWebViewController',
          'composeFilePicker',
          'composeFileSave',
          'systemCaptureScreenshot',
          'systemLanguageCode',
          'systemRecognizeText',
          'systemOperation',
          'systemVideoRead',
          'fileOpen',
          'fileShare',
          'audioPlay',
          'musicPlayback',
          'bluetooth',
          'ttsSynthesis',
          'ttsPlayback',
          'localInference',
        ])
          field: null,
        'appNotification': {
          'notificationType': notificationType,
          'title': 'Anima-Bot',
          'message': 'Reply ready',
          'chatId': 'chat-1',
          'messageTimestamp': null,
        },
      }),
      decodeValue: decodeCoreLink<Object?>,
    );
    events.add(lastEvent!);
    return done.future.timeout(const Duration(seconds: 5));
  }

  @override
  Future<Uint8List> callBytes(CoreCallRequest request) async {
    switch (request.methodName) {
      case 'sendSystemNotification':
        sent.add(request.args);
        await sendGate?.future;
      case 'acknowledgeOwnerHostInteraction':
        final id = (request.args as Map)['requestId'] as String;
        acknowledged.add(id);
        _pending.remove(id)!.complete();
      default:
        throw StateError('Unexpected Core call: ${request.methodName}');
    }
    return encodeCoreLink({'Ok': null});
  }

  @override
  Stream<CoreEvent> watchStream(CoreWatchRequest request) {
    expectSync(request.propertyName, 'ownerHostInteractionEvents');
    watch = request;
    return events.stream;
  }

  @override
  Future<CoreEvent> watchSnapshot(CoreWatchRequest request) =>
      throw UnimplementedError();

  @override
  Future<CorePushSink> push(CorePushRequest request) =>
      throw UnimplementedError();
}
