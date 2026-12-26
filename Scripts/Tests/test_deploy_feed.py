"""Tests for `lyricsx_deploy_feed` in Release.zsh, the step that pushes a release into a live feed.

Run from the repository root:

    python3 -m unittest discover -s Scripts/Tests

The clone, the commit and the push are real; git is told to find https://github.com/ in a temporary
folder, so nothing leaves this Mac.
"""
from __future__ import annotations

import base64
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from test_insert_appcast_item import LIVE_FEED, generated_feed

PROJECT_DIRECTORY = Path(__file__).resolve().parent.parent.parent
REPOSITORY = "MxIris-LyricsX-Project/Feed"
TOKEN = "secret-token-of-the-pages-site"
ENCODED_CREDENTIALS = base64.b64encode(f"x-access-token:{TOKEN}".encode()).decode()

# What AppRelease provides to Release.zsh, as far as lyricsx_deploy_feed uses it.
DEPLOY_SCRIPT = """
set -e
app_release_fail() { print -u2 -- "$1"; exit 1 }
app_release_detail() { print -- "$1" }
source "$PROJECT_DIRECTORY/Release.zsh"
app_release_project_directory=$PROJECT_DIRECTORY
app_release_tag=v1.9.1
app_release_build_number=10901999
lyricsx_deploy_feed "$GENERATED_FEED" "$CLONE_DIRECTORY" "$REPOSITORY" '' "$TOKEN"
"""

# Notes what each git command would send to GitHub and which credential helpers it would use, then
# runs it.
GIT_WRAPPER = """#!/bin/zsh -f
{
    print -r -- "arguments: $*"
    print -r -- "header: $("$REAL_GIT" config --get-all http.https://github.com/.extraheader)"
    print -r -- "helpers: [$("$REAL_GIT" config --get-all credential.helper)]"
} >> "$GIT_LOG"
exec "$REAL_GIT" "$@"
"""


class DeployFeedTests(unittest.TestCase):
    def setUp(self) -> None:
        temporary_directory = tempfile.TemporaryDirectory()
        self.addCleanup(temporary_directory.cleanup)
        self.directory = Path(temporary_directory.name)
        self.clone_directory = self.directory / "clone"
        self.git_log_path = self.directory / "git.log"
        self.real_git = shutil.which("git")

        self.git_configuration_path = self.directory / "gitconfig"
        remotes_url = f"file://{self.directory}/remotes/"
        self.git_configuration_path.write_text(
            f'[url "{remotes_url}"]\n'
            f"\tinsteadOf = https://github.com/\n"
            f"\tinsteadOf = https://x-access-token:{TOKEN}@github.com/\n"
            "[user]\n\tname = Tester\n\temail = tester@example.com\n"
            "[init]\n\tdefaultBranch = main\n",
            encoding="utf-8",
        )
        self.remote_path = self.directory / "remotes" / f"{REPOSITORY}.git"
        seed_path = self.directory / "seed"
        self.git("init", "--quiet", str(seed_path))
        (seed_path / "appcast.xml").write_text(LIVE_FEED, encoding="utf-8")
        self.git("-C", str(seed_path), "add", "appcast.xml")
        self.git("-C", str(seed_path), "commit", "--quiet", "-m", "feed")
        self.git("clone", "--quiet", "--bare", str(seed_path), str(self.remote_path))

    def environment(self) -> dict[str, str]:
        environment = {name: value for name, value in os.environ.items() if not name.startswith("GIT_")}
        environment["GIT_CONFIG_GLOBAL"] = str(self.git_configuration_path)
        environment["GIT_CONFIG_NOSYSTEM"] = "1"
        return environment

    def git(self, *arguments: str) -> str:
        return subprocess.run(
            [self.real_git, *arguments], env=self.environment(), check=True, capture_output=True, text=True
        ).stdout

    def deploy(self, on_ci: bool) -> subprocess.CompletedProcess[str]:
        generated_path = self.directory / "appcast-item.xml"
        generated_path.write_text(generated_feed("10901999", "1.9.1", "NewSignature==", None), encoding="utf-8")
        wrapper_directory = self.directory / "bin"
        wrapper_directory.mkdir()
        wrapper_path = wrapper_directory / "git"
        wrapper_path.write_text(GIT_WRAPPER, encoding="utf-8")
        wrapper_path.chmod(0o755)

        environment = self.environment()
        environment.update(
            PATH=f"{wrapper_directory}:{environment['PATH']}",
            REAL_GIT=self.real_git,
            GIT_LOG=str(self.git_log_path),
            PROJECT_DIRECTORY=str(PROJECT_DIRECTORY),
            GENERATED_FEED=str(generated_path),
            CLONE_DIRECTORY=str(self.clone_directory),
            REPOSITORY=REPOSITORY,
            TOKEN=TOKEN if on_ci else "",
        )
        environment.pop("GITHUB_ACTIONS", None)
        if on_ci:
            environment.update(
                GITHUB_ACTIONS="true",
                # As release.yml sets them: no credential helper.
                GIT_CONFIG_COUNT="1",
                GIT_CONFIG_KEY_0="credential.helper",
                GIT_CONFIG_VALUE_0="",
            )
        return subprocess.run(["/bin/zsh", "-f", "-c", DEPLOY_SCRIPT], env=environment, capture_output=True, text=True)

    def pushed_feed(self) -> str:
        return self.git("-C", str(self.remote_path), "show", "HEAD:appcast.xml")

    def test_the_release_reaches_the_feed_and_the_token_stays_off_the_disk(self) -> None:
        result = self.deploy(on_ci=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("NewSignature==", self.pushed_feed())
        # A self-hosted machine keeps the clone after the release.
        for path in self.clone_directory.rglob("*"):
            if path.is_file():
                contents = path.read_bytes()
                self.assertNotIn(TOKEN.encode(), contents, path)
                self.assertNotIn(ENCODED_CREDENTIALS.encode(), contents, path)

    def test_the_token_is_sent_to_github_but_in_no_argument(self) -> None:
        self.assertEqual(self.deploy(on_ci=True).returncode, 0)
        log = self.git_log_path.read_text(encoding="utf-8")
        for argument_line in (line for line in log.splitlines() if line.startswith("arguments: ")):
            self.assertNotIn(TOKEN, argument_line)
        self.assertEqual(
            {line for line in log.splitlines() if line.startswith("header: ")},
            {f"header: AUTHORIZATION: basic {ENCODED_CREDENTIALS}"},
        )
        # The workflow's own git setting still holds.
        self.assertEqual({line for line in log.splitlines() if line.startswith("helpers: ")}, {"helpers: []"})

    def test_a_release_on_a_mac_uses_the_users_own_credentials(self) -> None:
        result = self.deploy(on_ci=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("NewSignature==", self.pushed_feed())
        log = self.git_log_path.read_text(encoding="utf-8")
        self.assertEqual({line for line in log.splitlines() if line.startswith("header: ")}, {"header: "})


if __name__ == "__main__":
    unittest.main()
