#!/usr/bin/env python3
"""Run the Rust/Dart Markdown transport and node benchmark on Windows."""
import argparse
import json
import os
from pathlib import Path
import platform
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / 'apps/flutter/app'
MANIFEST = ROOT / 'apps/flutter/native/animabot-flutter-bridge/tests/markdown-bench/Cargo.toml'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=APP / 'build/markdown_benchmark')
    args = parser.parse_args()
    if sys.platform != 'win32':
        parser.error('This runner requires the Windows application build environment.')
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    print('Building the release fixture with production FFI/stream/codec modules...', flush=True)
    build_log = output / 'native_build.log'
    with build_log.open('w') as errors:
        build = subprocess.run([
            'cargo', 'build', '--release', '--locked', '--manifest-path', str(MANIFEST),
            '--target-dir', str(ROOT / 'core/target'), '--message-format=json',
        ], cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=errors)
    if build.returncode:
        raise SystemExit(f'Native build failed; see {build_log}')
    artifacts = [json.loads(line) for line in build.stdout.splitlines() if line.startswith('{')]
    libraries = [Path(name) for item in artifacts
                 if item.get('reason') == 'compiler-artifact'
                 and item.get('target', {}).get('name') == 'animabot_markdown_pipeline_bench'
                 for name in item.get('filenames', []) if name.endswith('.dll')]
    if len(libraries) != 1:
        raise SystemExit('Expected exactly one native benchmark DLL')
    env = dict(os.environ, CI='true', ANIMABOT_MARKDOWN_BENCH_OUTPUT=str(output))
    log = output / 'flutter_profile.log'
    print(f'Running Flutter profile benchmark; build/run log: {log}', flush=True)
    with log.open('w') as stream:
        run = subprocess.run([
            'fvm', 'flutter', 'drive', '--profile', '--ci', '--no-pub', '-d', 'windows',
            '--driver=test_driver/markdown_pipeline_driver.dart',
            '--target=integration_test/markdown_pipeline_performance_test.dart',
            f'--dart-define=ANIMABOT_MARKDOWN_BENCH_LIBRARY={libraries[0]}',
        ], cwd=APP, env=env, stdout=stream, stderr=subprocess.STDOUT)
    if run.returncode:
        raise SystemExit(f'Flutter benchmark failed; see {log}')
    report = output / 'markdown_pipeline.json'
    data = json.loads(report.read_text())
    if data.get('mode') != 'profile' or data.get('nativeMode') != 'release':
        raise SystemExit(f'Unexpected build modes in {report}')
    data['host'] = {
        'os': platform.platform(), 'arch': platform.machine(),
        'cpu': platform.processor(),
        'rustc': subprocess.check_output(['rustc', '--version'], text=True).strip(),
    }
    report.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n')
    print('bytes\tchunk_chars\tevents\tmedian_wall_ms')
    for sample in data['samples']:
        print(f"{sample['bytes']}\t{sample['chunkChars']}\t{sample['events']}\t{sample['medianWallMs']:.3f}")
    print(f'Complete report: {report}')


if __name__ == '__main__':
    main()
