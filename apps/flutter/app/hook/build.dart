import 'dart:io';

import 'package:hooks/hooks.dart';

import 'dependency_files.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    final packageRoot = Directory.fromUri(input.packageRoot);
    final flutterSdk = packageRoot.uri.resolve('.fvm/flutter_sdk/');
    await _run(
      File.fromUri(
        flutterSdk.resolve(
          'bin/cache/dart-sdk/bin/dart${Platform.isWindows ? '.exe' : ''}',
        ),
      ).path,
      [
        '--packages=${File.fromUri(flutterSdk.resolve('packages/flutter_tools/.dart_tool/package_config.json')).path}',
        File.fromUri(
          flutterSdk.resolve('bin/cache/flutter_tools.snapshot'),
        ).path,
        'gen-l10n',
      ],
      workingDirectory: packageRoot.path,
    );
    output.dependencies.add(packageRoot.uri.resolve('l10n.yaml'));
    await _addFileDependencies(
      output,
      Directory.fromUri(packageRoot.uri.resolve('lib/l10n/')),
      extensions: const {'.arb'},
      excludedDirectories: const {'generated'},
    );

    final repoRoot = Directory.fromUri(input.packageRoot.resolve('../../../'));
    final pluginsRoot = Directory.fromUri(repoRoot.uri.resolve('plugins/'));
    final syncScript = File.fromUri(
      pluginsRoot.uri.resolve('tools/sync_plugin_packages.py'),
    );
    await _addFileDependencies(
      output,
      pluginsRoot,
      extensions: const {'.js', '.json', '.hjson', '.ts', '.py'},
      excludedDirectories: const {'target', 'node_modules', '.out', 'dist'},
      excludedFiles: const {'.sync_state.json', '.sync_hot_reload_state.json'},
    );
    await _addFileDependencies(
      output,
      Directory.fromUri(repoRoot.uri.resolve('core/')),
      extensions: const {'.rs'},
      fileNames: const {'Cargo.toml', 'Cargo.lock'},
      excludedDirectories: const {'target'},
    );
    output.dependencies.addAll([
      repoRoot.uri.resolve('tools/build_scripts/build_cache.py'),
      repoRoot.uri.resolve('tools/build_scripts/cargo_build.py'),
    ]);
    await _run(_pythonExecutable(repoRoot), [
      syncScript.path,
      '--source',
      'runtime',
      '--no-hot-reload',
      '--flutter-assets',
    ], workingDirectory: repoRoot.path);
  });
}

Future<void> _addFileDependencies(
  BuildOutputBuilder output,
  Directory root, {
  required Set<String> extensions,
  required Set<String> excludedDirectories,
  Set<String> fileNames = const {},
  Set<String> excludedFiles = const {},
}) async {
  await for (final file in dependencyFiles(
    root,
    excludedDirectoryNames: excludedDirectories,
  )) {
    final name = file.uri.pathSegments.last;
    if (!excludedFiles.contains(name) &&
        (fileNames.contains(name) || extensions.any(name.endsWith))) {
      output.dependencies.add(file.uri);
    }
  }
}

Future<void> _run(
  String executable,
  List<String> arguments, {
  required String workingDirectory,
}) async {
  final result = await Process.run(
    executable,
    arguments,
    workingDirectory: workingDirectory,
  );
  stdout.write(result.stdout);
  stderr.write(result.stderr);
  if (result.exitCode != 0) {
    throw ProcessException(
      executable,
      arguments,
      'command failed with exit code ${result.exitCode}',
      result.exitCode,
    );
  }
}

String _pythonExecutable(Directory repoRoot) {
  if (Platform.isWindows) {
    final venvPython = File.fromUri(
      repoRoot.uri.resolve('.venv/Scripts/python.exe'),
    );
    if (venvPython.existsSync()) {
      return venvPython.path;
    }
    return 'python.exe';
  }
  final venvPython = File.fromUri(repoRoot.uri.resolve('.venv/bin/python'));
  if (venvPython.existsSync()) {
    return venvPython.path;
  }
  return 'python3';
}
