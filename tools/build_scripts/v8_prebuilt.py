"""Install pinned V8 bundles without compiling the engine on developer machines."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import tarfile
import tempfile
import urllib.request


INDEX_PATH = Path(__file__).with_name("v8_prebuilts.json")
REPOSITORY_ENV = "ANIMABOT_ANDROID_V8_PREBUILT_REPOSITORY"
ARTIFACTS = ("librusty_v8.a", "src_binding.rs", "args.gn", "manifest.json")


def configuration_key(configuration):
    """Identify the complete target, toolchain and engine configuration."""
    encoded = json.dumps(configuration, sort_keys=True, separators=(",", ":")).encode()
    return hashlib.sha256(encoded).hexdigest()


def release_asset(configuration):
    version, recipe, target = (configuration[name] for name in ("version", "recipe", "target"))
    return (f"rusty-v8-{version}-android-r{recipe}",
            f"rusty-v8-{version}-{target}-{configuration_key(configuration)[:16]}.tar.gz")


def prebuilt_repository(value=None):
    repository = (os.environ.get(REPOSITORY_ENV, "") if value is None else value).strip()
    if not repository:
        raise RuntimeError(f"Missing {REPOSITORY_ENV}; set it or pass --prebuilt-repository. See BUILDING.md.")
    if (re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9-]*/[a-zA-Z0-9_.-]+", repository) is None
            or repository.split("/", 1)[1] in (".", "..")):
        raise RuntimeError(f"{REPOSITORY_ENV} or --prebuilt-repository must be a GitHub owner/repository pair")
    return repository


def install_prebuilt(directory, configuration, validate, *, repository, index_path=INDEX_PATH, artifacts=ARTIFACTS):
    """Download, authenticate and validate a bundle before replacing cached artifacts."""
    index = json.loads(index_path.read_text(encoding="utf-8"))
    entry = index["artifacts"].get(configuration_key(configuration))
    if entry is None:
        raise RuntimeError(
            f"No pinned V8 prebuilt for {configuration['version']} / {configuration['target']} "
            f"with this configuration. Use --from-source to build it explicitly.")
    if entry["configuration"] != configuration:
        raise RuntimeError("Pinned V8 prebuilt configuration does not match its index key")
    directory.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="v8-download-", dir=directory.parent) as temporary:
        staging = Path(temporary)
        archive = staging / "bundle.tar.gz"
        tag, name = release_asset(configuration)
        url = f"https://github.com/{repository}/releases/download/{tag}/{name}"
        request = urllib.request.Request(url, headers={"User-Agent": "Anima-Bot-V8-build"})
        print(f"Downloading verified V8 prebuilt: {url}", flush=True)
        with urllib.request.urlopen(request, timeout=300) as response, archive.open("wb") as output:
            shutil.copyfileobj(response, output, 1024 * 1024)
        with archive.open("rb") as stream:
            checksum = hashlib.file_digest(stream, "sha256").hexdigest()
        if archive.stat().st_size != entry["size"] or checksum != entry["sha256"]:
            raise RuntimeError("V8 prebuilt download failed size/SHA-256 verification")
        payload = staging / "payload"
        payload.mkdir()
        with tarfile.open(archive, "r:gz") as bundle:
            seen = set()
            total = 0
            for member in bundle:
                path = Path(member.name)
                if (not member.isfile() or path.is_absolute() or ".." in path.parts
                        or "\\" in member.name or ":" in member.name
                        or member.name in seen):
                    raise RuntimeError(f"Unsafe V8 prebuilt member: {member.name}")
                seen.add(member.name)
                total += member.size
                if total > 2 * 1024**3:
                    raise RuntimeError("V8 prebuilt exceeds the 2 GiB unpacked limit")
                destination = payload / path
                destination.parent.mkdir(parents=True, exist_ok=True)
                with bundle.extractfile(member) as source, destination.open("wb") as output:
                    shutil.copyfileobj(source, output, 1024 * 1024)
        if not set(artifacts).issubset(seen) or not validate(payload, configuration):
            raise RuntimeError("V8 prebuilt library, bindings or GN configuration failed verification")
        directory.mkdir(parents=True, exist_ok=True)
        for name in artifacts:
            (directory / name).parent.mkdir(parents=True, exist_ok=True)
            (payload / name).replace(directory / name)
