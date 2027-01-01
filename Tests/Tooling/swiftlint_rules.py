"""Run in the lint job so the tooling job needs no SwiftLint installation."""
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class SwiftLintRulesTests(unittest.TestCase):
    def lint(self, files):
        with tempfile.TemporaryDirectory() as directory:
            paths = []
            for name, source in files.items():
                path = Path(directory) / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(source + "\n")
                paths.append(path)
            return subprocess.run(["./script/lint.sh", *paths], cwd=ROOT, text=True,
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

    def test_project_boundaries_fail_the_job(self):
        result = self.lint({
            "Sources/SpinnetCore/Model.swift": "@preconcurrency import AppKit",
            "Sources/SpinnetHost/Panel.swift": "import struct SwiftUI.Text",
            "Tests/SpinnetHostTests/Example.swift": """
                import XCTest
                import XCTest
                let defaults = UserDefaults.standard
                let saved: UserDefaults = .standard
                configure(defaults: .standard)
                let board = NSPasteboard.general
                let named = NSPasteboard(name: .general)
                try XCTSkipUnless(enabled)
            """,
        })
        self.assertNotEqual(result.returncode, 0, result.stdout)
        errors = re.findall(r"error: .+ \((\w+)\)$", result.stdout, re.MULTILINE)
        self.assertCountEqual(errors, ["core_ui_import", "appkit_only", "duplicate_imports",
                                       "test_defaults", "test_defaults", "test_defaults",
                                       "test_pasteboard", "test_pasteboard", "unexplained_test_skip"], result.stdout)

    def test_scoped_fixtures_comments_and_literal_examples_are_allowed(self):
        result = self.lint({
            "Sources/SpinnetCore/Model.swift": 'let example = "import AppKit"',
            "Sources/SpinnetHost/Panel.swift": "import AppKit",
            "Tools/AXInsertionProbe/Sources/Fixture.swift": "import SwiftUI",
            "Tests/SpinnetHostTests/Example.swift": """
                // UserDefaults.standard
                let sample = "NSPasteboard.general"
                let defaults = TestDefaults.open()
                let board = NSPasteboard(name: .init(UUID().uuidString))
                try XCTSkipUnless(enabled, "Requires a fixture")
            """,
        })
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertNotRegex(result.stdout, r"warning:|error:")

    def test_performance_warnings_do_not_fail_the_job(self):
        result = self.lint({"Sources/SpinnetCore/Example.swift": "let empty = a.intersection(b).isEmpty"})
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertRegex(result.stdout, r"warning: .+ \(is_disjoint\)")

    def test_invalid_paths_cannot_silently_lint_the_default_sources(self):
        for path in ("Sources", "missing.swift"):
            with self.subTest(path=path):
                result = subprocess.run(["./script/lint.sh", path], cwd=ROOT, text=True, capture_output=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Invalid path", result.stderr)


if __name__ == "__main__":
    unittest.main()
