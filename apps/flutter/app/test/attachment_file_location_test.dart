import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:animabot/core/bridge/AnimaBotRuntimeBridge.dart';
import 'package:animabot/core/link/CoreLinkCodec.dart';
import 'package:animabot/core/link/CoreLinkProtocol.dart';
import 'package:animabot/core/proxy/generated/CoreProxyClients.g.dart';
import 'package:animabot/l10n/generated/app_localizations.dart';
import 'package:animabot/ui/features/chat/components/attachments/AttachmentViewerDialog.dart';
import 'package:animabot/ui/features/chat/components/style/input/common/ChatAttachmentImagePreview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'attachment previews use the same VFS reader for workspace, output and historical files',
    () async {
      for (final path in [
        '/animabot/workspaces/project/.animabot/attachments/id/photo.png',
        '/animabot/outputs/family/.animabot/attachments/id/photo.png',
        '/app/data/data/chat_attachments/old/id/photo.png',
      ]) {
        final bridge = _FileBridge();
        expect(
          await readChatAttachmentFileBytes(
            path,
            sourceNodeId: 'origin',
            clients: GeneratedCoreProxyClients(bridge),
          ),
          [0, 1, 255],
        );
        expect(bridge.paths, [path]);
      }
    },
  );

  test(
    'missing synchronized attachments use their recorded source without reinterpreting native paths',
    () async {
      final bridge = _FileBridge(missingLocal: true);
      const path = '/animabot/outputs/family/.animabot/attachments/id/photo.png';
      expect(
        await readChatAttachmentFileBytes(
          path,
          sourceNodeId: 'origin',
          clients: GeneratedCoreProxyClients(bridge),
        ),
        [0, 1, 255],
      );
      expect(bridge.paths, [path]);
      bridge.paths.clear();
      expect(
        await readChatAttachmentFileBytes(
          'origin:$path',
          sourceNodeId: 'origin',
          clients: GeneratedCoreProxyClients(bridge),
        ),
        [0, 1, 255],
      );
      expect(bridge.paths, ['origin:$path']);
    },
  );

  test(
    'automatic thumbnails never fetch missing files from another device',
    () async {
      const path = '/animabot/outputs/family/.animabot/attachments/id/photo.png';
      final bridge = _FileBridge(missingLocal: true);
      final clients = GeneratedCoreProxyClients(bridge);
      for (final address in [path, 'origin:$path']) {
        bridge.paths.clear();
        await expectLater(
          readChatAttachmentFileBytes(
            address,
            sourceNodeId: 'origin',
            allowRemote: false,
            clients: clients,
          ),
          throwsStateError,
        );
        expect(bridge.paths, [address]);
      }
      bridge.paths.clear();
      await expectLater(
        readChatAttachmentFileBytes(
          'origin:/virtual/local/project/photo.png',
          allowRemote: false,
          clients: clients,
        ),
        throwsStateError,
      );
      expect(bridge.paths, ['origin:/virtual/local/project/photo.png']);
    },
  );

  testWidgets('file preview displays and copies the stable source location', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    const location =
        'origin:/animabot/outputs/family/.animabot/attachments/id/report.pdf';
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Scaffold(
          body: AttachmentViewerDialog(
            visible: true,
            attachment: const ChatAttachment(
              id: '/animabot/outputs/family/.animabot/attachments/id/report.pdf',
              path:
                  '/animabot/outputs/family/.animabot/attachments/id/report.pdf',
              nodeId: 'origin',
              filename: 'report.pdf',
              mimeType: 'application/pdf',
            ),
            onDismiss: () {},
          ),
        ),
      ),
    );
    expect(find.text('保存位置：$location'), findsOneWidget);
    await tester.tap(find.byTooltip('复制文件位置'));
    await tester.pump();
    expect(copied, location);
    expect(tester.takeException(), isNull);
  });

  test('media pool identities are not reported as storage locations', () {
    expect(
      const ChatAttachment(
        id: 'pool-id',
        filename: 'image',
        mimeType: 'image/png',
        mediaPoolType: 'image',
      ).fileLocation,
      isNull,
    );
    expect(
      const ChatAttachment(
        id: 'pool-id',
        filename: 'image',
        mimeType: 'image/png',
        mediaPoolType: 'image',
        path: '/animabot/outputs/family/photo.png',
        nodeId: 'origin',
      ).fileLocation,
      'origin:/animabot/outputs/family/photo.png',
    );
  });
}

class _FileBridge extends AnimaBotRuntimeBridge {
  _FileBridge({this.missingLocal = false});
  final bool missingLocal;
  final paths = <String>[];

  @override
  Future<Uint8List> callBytes(CoreCallRequest request) async {
    expect(request.methodName, 'readFileBytes');
    final args = request.args as Map;
    final path = args['path'] as String;
    paths.add(path);
    if (missingLocal && args['localOnly'] == true) {
      throw StateError('not downloaded');
    }
    return encodeCoreLink({
      'Ok': Uint8List.fromList([0, 1, 255]),
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
