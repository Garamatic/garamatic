"""Regression tests for the AI scorecard's evidence semantics.

The scorecard's job is to be hard to fool: a row may only report CLOSED when a
positive check holds, must report OPEN when the code contradicts it, and must say
SKIP rather than guessing when the evidence needed is missing.
"""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[2]


class ScorecardTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        for relative in (
            "agentic-service/src/agentic_service",
            "ticket-masala/src/TicketMasala.Web",
            "demo/docker-compose.yml",
            "agentic-service/docker-compose.yml",
            "security-review/proofs/ai_scorecard.sh",
        ):
            source = REPO / relative
            target = self.root / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            if source.is_dir():
                shutil.copytree(source, target)
            else:
                shutil.copy2(source, target)
        self.script = self.root / "security-review/proofs/ai_scorecard.sh"

    def run_scorecard(self, *, env=None, strict=False):
        return subprocess.run(
            ["bash", str(self.script), *(["--strict"] if strict else [])],
            env=env, capture_output=True, text=True, check=False,
        )

    def test_node_failure_is_skipped(self):
        """Without node the load-bearing leg cannot run, so the row must not close."""
        bindir = self.root / "bin"
        bindir.mkdir()
        node = bindir / "node"
        node.write_text("#!/bin/sh\nexit 1\n")
        node.chmod(0o755)
        env = {**os.environ, "PATH": f"{bindir}{os.pathsep}{os.environ['PATH']}"}
        result = self.run_scorecard(env=env)
        self.assertRegex(result.stdout, r"AI-01\s+High\s+SKIP")

    def test_restoring_the_defect_reports_open_not_closed(self):
        """Removing a fix must flip its row to OPEN — never silently to CLOSED."""
        server = self.root / "agentic-service/src/agentic_service/server.py"
        server.write_text(
            server.read_text().replace(
                '"API authentication is not configured"', '"unused"'
            )
        )
        result = self.run_scorecard()
        self.assertRegex(result.stdout, r"AI-06\s+Critical\s+OPEN")

    def test_a_comment_does_not_close_a_row(self):
        """Text that merely mentions a control must not satisfy a check.

        The attribute is commented out, not deleted: the string is still present
        in the file, so a grep for its name would report the control as shipped.
        """
        controller = self.root / "ticket-masala/src/TicketMasala.Web/Controllers/TicketController.cs"
        controller.write_text(
            controller.read_text().replace(
                '    [EnableRateLimiting("ai")]', '    // [EnableRateLimiting("ai")]'
            )
        )
        result = self.run_scorecard()
        self.assertRegex(result.stdout, r"AI-07\s+Low\s+OPEN")

    def test_missing_tree_never_reports_closed(self):
        shutil.rmtree(self.root / "agentic-service/src/agentic_service")
        shutil.rmtree(self.root / "ticket-masala/src/TicketMasala.Web")
        (self.root / "agentic-service/docker-compose.yml").write_text("")
        (self.root / "demo/docker-compose.yml").write_text("")
        result = self.run_scorecard(strict=True)
        self.assertNotIn("CLOSED  ", result.stdout)
        self.assertRegex(result.stdout, r"closed=0\b")
        self.assertEqual(result.returncode, 1)


if __name__ == "__main__":
    unittest.main()
