"""Find verified packages by Mozilla repository, source commit and target."""

import hashlib
import json
import lzma
import os
from pathlib import Path
import re
import shutil
import subprocess
import struct
import tarfile
import tempfile
import zipfile

from verify import verify


FORMATS = {
    "linux": ("tar.xz", ["amd64", "aarch64"]),
    "macos": ("dmg", ["amd64", "aarch64"]),
    "windows": ("zip", ["amd64", "aarch64"]),
    "android": ("apk", ["arm64-v8a", "armeabi-v7a", "x86_64"]),
    "ios": ("ipa", ["aarch64"]),
}
FILES = {f"{os_name}-{arch}": f"firefox-{os_name}-{arch}.{ext}"
         for os_name, (ext, arches) in FORMATS.items() for arch in arches}
ERRORS = (OSError, ValueError, KeyError, EOFError, lzma.LZMAError, struct.error,
          subprocess.CalledProcessError, tarfile.TarError, zipfile.BadZipFile)


def matches(target, requested, previous):
    platform = target.split("-", 1)[0]
    key = platform if platform in ("ios", "android") else "desktop"
    current = requested[key]
    prior = previous.get(key, {})
    return (bool(re.fullmatch("[0-9a-f]{40}", current["sha"]))
            and current["repo"] == prior.get("repo")
            and current["sha"] == prior.get("sha"))


def api(path, *args):
    return json.loads(subprocess.check_output(
        ["gh", "api", "repos/{owner}/{repo}/" + path, *args]))


def artifact_file(artifact, directory, name):
    # Verify the GitHub archive before extracting the one expected member.
    with tempfile.TemporaryFile() as archive:
        endpoint = f"repos/{{owner}}/{{repo}}/actions/artifacts/{artifact['id']}/zip"
        subprocess.run(["gh", "api", endpoint], stdout=archive, check=True)
        archive.seek(0)
        digest = hashlib.file_digest(archive, "sha256").hexdigest()
        if artifact["digest"] != "sha256:" + digest:
            raise ValueError("Actions artifact digest mismatch")
        path = directory / name
        with zipfile.ZipFile(archive) as package, package.open(name) as src, path.open("wb") as dst:
            shutil.copyfileobj(src, dst)
        return path


def action_runs(preferred):
    runs = {}
    for page in api("actions/artifacts?per_page=100", "--paginate", "--slurp"):
        for artifact in page["artifacts"]:
            run = artifact.get("workflow_run") or {}
            if (artifact["expired"] or run.get("head_branch") != "main"
                    or run["head_repository_id"] != run["repository_id"]
                    or str(run["id"]) == os.environ["GITHUB_RUN_ID"]):
                continue
            runs.setdefault(run["id"], {})[artifact["name"]] = artifact
    for run_id in dict.fromkeys([*preferred, *runs]):
        artifacts = runs.get(run_id, {})
        if "revisions" not in artifacts:
            continue
        targets = {name: artifacts["firefox-" + name] for name in FILES
                   if "firefox-" + name in artifacts}
        if not targets:
            continue
        run = api(f"actions/runs/{run_id}")
        if (run["path"] != ".github/workflows/firefox.yml"
                or run["event"] not in ("schedule", "workflow_dispatch")):
            continue
        with tempfile.TemporaryDirectory() as tmp:
            try:
                manifest = artifact_file(artifacts["revisions"], Path(tmp), "sources.json")
                revisions = json.loads(manifest.read_text())
            except ERRORS as error:
                print(f"Skipping run {run_id}: {error}")
                continue
            jobs = api(f"actions/runs/{run_id}/jobs?per_page=100")["jobs"]
            for job in jobs:
                target = job["name"]
                if job["conclusion"] == "success" and target in targets:
                    yield target, revisions, f"run {run_id}", targets[target]


def release_file(tag, directory, name):
    subprocess.run(["gh", "release", "download", tag, "--pattern", name,
                    "--dir", directory], check=True)
    return directory / name


def releases():
    for page in api("releases?per_page=100", "--paginate", "--slurp"):
        for release in page:
            tag = release["tag_name"]
            if release["draft"] or release["prerelease"] or not tag.startswith("firefox-"):
                continue
            with tempfile.TemporaryDirectory() as tmp:
                try:
                    sums = release_file(tag, Path(tmp), "SHA512SUMS").read_text()
                    hashes = {name: digest for digest, name in
                              (line.split() for line in sums.splitlines())}
                    manifest = release_file(tag, Path(tmp), "sources.json").read_bytes()
                    if hashlib.sha512(manifest).hexdigest() != hashes["sources.json"]:
                        raise ValueError("Source manifest checksum mismatch")
                    revisions = json.loads(manifest)
                except ERRORS as error:
                    print(f"Skipping release {tag}: {error}")
                    continue
                for target, name in FILES.items():
                    if name in hashes:
                        yield target, revisions, tag, hashes[name]


def collect(requested, missing, candidates, destination):
    for target, prior, origin, metadata in candidates:
        if target not in missing or not matches(target, requested, prior):
            continue
        name = FILES[target]
        with tempfile.TemporaryDirectory() as tmp:
            try:
                if isinstance(metadata, dict):
                    package = artifact_file(metadata, Path(tmp), name)
                else:
                    package = release_file(origin, Path(tmp), name)
                    with package.open("rb") as stream:
                        if hashlib.file_digest(stream, "sha512").hexdigest() != metadata:
                            raise ValueError("Release checksum mismatch")
                verify(package)
                shutil.move(package, destination / name)
            except ERRORS as error:
                print(f"Skipping {name} from {origin}: {error}")
                continue
        print(f"Reused {name} from {origin}")
        missing.remove(target)
        if not missing:
            break


def main():
    requested = json.loads(Path("sources.json").read_text())
    targets = set(os.environ.get("TARGETS", "").split()) or set(FILES)
    if not targets.issubset(FILES):
        raise ValueError(f"Unknown targets: {targets.difference(FILES)}")
    preferred = [int(run) for run in os.environ.get("RUNS", "").split()]
    missing = targets.copy()
    destination = Path("reused")
    destination.mkdir()
    candidates = [releases(), action_runs(preferred)]
    if preferred:
        candidates.reverse()
    for source in candidates:
        if not missing:
            break
        try:
            collect(requested, missing, source, destination)
        except ERRORS as error:
            print(f"::warning::Could not finish searching previous builds: {error}")
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        print("names=" + " ".join(sorted(targets - missing)), file=output)


if __name__ == "__main__":
    main()
