#!/usr/bin/env python3
"""Confirm a built APK's DAT meta-data are strings and its signer matches the README."""

import base64
import os
import re
import subprocess
import sys
import zipfile
from pathlib import Path


def sdk_tool(name: str) -> str:
    roots = [
        os.environ.get("ANDROID_HOME"),
        os.environ.get("ANDROID_SDK_ROOT"),
        str(Path.home() / "sdks" / "android-sdk"),
        "/usr/local/lib/android/sdk",
    ]
    for root in roots:
        if not root:
            continue
        build_tools = Path(root) / "build-tools"
        if not build_tools.is_dir():
            continue
        versions = sorted(build_tools.iterdir(), reverse=True)
        for version in versions:
            tool = version / name
            if tool.is_file():
                return str(tool)
    sys.exit(f"could not find {name} under the Android SDK build-tools")


def readme_signature(readme: str) -> str:
    section = readme.split("## App signature", 1)
    if len(section) != 2:
        sys.exit("README is missing the App signature section")
    match = re.search(r"```\s*([A-Za-z0-9_-]+)\s*```", section[1])
    if not match:
        sys.exit("README App signature section has no signature value")
    return match.group(1)


def signer_base64url(apk: Path, apksigner: str) -> str:
    output = subprocess.check_output(
        [apksigner, "verify", "--print-certs", str(apk)],
        text=True,
    )
    match = re.search(r"SHA-256 digest:\s*([0-9a-fA-F]+)", output)
    if not match:
        sys.exit(f"apksigner did not print a SHA-256 digest:\n{output}")
    raw = bytes.fromhex(match.group(1))
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


def metadata_values(apk: Path, aapt: str) -> dict[str, str]:
    output = subprocess.check_output(
        [aapt, "dump", "xmltree", str(apk), "AndroidManifest.xml"],
        text=True,
    )
    values: dict[str, str] = {}
    name = None
    for line in output.splitlines():
        name_match = re.search(r'android:name\([^)]*\)="([^"]+)"', line)
        if name_match and name_match.group(1).startswith("com.meta.wearable.mwdat."):
            name = name_match.group(1)
            continue
        if name and "android:value" in line:
            values[name] = line.strip()
            name = None
    return values


def assert_arm64_only(apk: Path) -> None:
    with zipfile.ZipFile(apk) as archive:
        others = [
            name
            for name in archive.namelist()
            if name.startswith("lib/") and not name.startswith("lib/arm64-v8a/")
        ]
    if others:
        listed = "\n".join(others[:20])
        sys.exit(f"APK contains native libraries outside arm64-v8a:\n{listed}")


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit("usage: check_apk.py <apk> <README.md>")
    apk = Path(sys.argv[1])
    readme_path = Path(sys.argv[2])
    expected = readme_signature(readme_path.read_text())
    actual = signer_base64url(apk, sdk_tool("apksigner"))
    if actual != expected:
        sys.exit(f"signer SHA-256 base64url {actual} != README {expected}")
    print(f"signer SHA-256 base64url {actual}")
    assert_arm64_only(apk)

    values = metadata_values(apk, sdk_tool("aapt"))
    application_id = "com.meta.wearable.mwdat.APPLICATION_ID"
    if application_id not in values:
        sys.exit("APK manifest has no APPLICATION_ID meta-data")
    for key, line in values.items():
        if key.endswith("ANALYTICS_OPT_OUT"):
            continue
        if '(Raw: "' not in line:
            sys.exit(f"{key} is not a string in the manifest: {line}")
        print(f"{key} string {line}")
    print(f"apk bytes {apk.stat().st_size}")


if __name__ == "__main__":
    main()
