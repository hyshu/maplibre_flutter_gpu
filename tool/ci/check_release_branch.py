"""Restrict release preparation to the channel owned by each protected branch."""

import os
from pathlib import Path
import re
import sys

from verify_release_artifact_source import GLOBE_DEV, PUBSPEC_VERSION, STABLE, _version_match


def allowed(ref, stage, version):
    if stage not in ("artifacts", "prepare"):
        return False
    if ref == "refs/heads/main":
        return bool(re.fullmatch(STABLE, version))
    if ref == "refs/heads/feat/globe":
        # Native artifacts precede the first prerelease version bump.
        return bool(re.fullmatch(GLOBE_DEV, version)) or (
            stage == "artifacts" and version == b"0.4.1"
        )
    return False


if __name__ == "__main__":
    version = _version_match(Path("pubspec.yaml").read_bytes(), PUBSPEC_VERSION)["version"]
    if not allowed(os.environ["GITHUB_REF"], sys.argv[1], version):
        sys.exit("The release branch and package version do not match.")
