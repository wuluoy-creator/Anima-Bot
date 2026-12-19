// ignore_for_file: file_names

import 'WorkspaceHtmlPreviewServer_io.dart';

abstract class WorkspaceHtmlPreviewServer {
  factory WorkspaceHtmlPreviewServer({
    required WorkspaceHtmlFileReader onReadWorkspaceFileBytes,
  }) = WorkspaceHtmlPreviewServerImpl;

  Future<Uri> start(String entryPath);
  Future<void> stop();
}

typedef WorkspaceHtmlFileReader = Future<List<int>> Function(String path);
