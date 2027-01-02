"""Check that app and Windows release labels match pubspec.yaml."""

from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]


def match(path: str, pattern: str) -> tuple[str, ...]:
    found = re.search(pattern, (root / path).read_text(encoding="utf-8"))
    if not found:
        raise ValueError(f"Missing version in {path}")
    return found.groups()


try:
    version, build = match("pubspec.yaml", r"(?m)^version: (\d+\.\d+\.\d+)\+(\d+)")
    app, app_build = match(
        "lib/core/app_version.dart",
        r"const appVersion = '([^']+)';\s*const appBuild = (\d+);",
    )
    installer, = match("windows/installer.iss", r'#define AppRelease "([^"]+)"')
    fallback, = match("windows/runner/Runner.rc", r'#define VERSION_AS_STRING "([^"]+)"')
    if (app, app_build, installer, fallback) != (version, build, version, version):
        raise ValueError("Application and Windows version labels differ")
except ValueError as error:
    print(error, file=sys.stderr)
    sys.exit(1)

print(f"Version labels match {version}+{build}")
