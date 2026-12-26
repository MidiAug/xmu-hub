import unittest

import docs_check as docs


class DocsCheckTests(unittest.TestCase):
    def test_public_repository(self):
        self.assertEqual([], list(docs.check()))

    def test_capture_directory(self):
        issues = list(docs.capture_errors({"api-reference/Captures/a.json", ".github/captures/b.bin",
                                           "api-reference/captures.md"}))
        self.assertEqual(len(issues), 2)
        self.assertIn("b.bin", str(issues))
        self.assertIn("a.json", str(issues))

    def test_destinations(self):
        source = """[a](Dir/File.md#topic) ![b](image%201.png)
[remote](https://example.org/) [heading](#section)
<img src="images/Icon.png">
[ref]: ../README.md "title"
```
[ignored](example)
```
"""
        self.assertEqual(list(docs.links(source)), [
            (1, "Dir/File.md"), (1, "image 1.png"), (3, "images/Icon.png"), (4, "../README.md")
        ])

    def test_index_structure_paths_and_coverage(self):
        body = """# Index
## 1. Routes
| a | b | c |
## 2. Modules
| a | lib/features/auth/login.dart | test/Wrong.dart | c | d |
unstructured
## 3. Checks
Run these commands
"""
        errors = list(docs.index_errors(body, {"lib/features/auth/login.dart", "test/wrong.dart"},
                                        {"auth", "campus"}))
        self.assertEqual(len(errors), 3)
        for item in ("test/Wrong.dart", "table row", "unindexed feature campus"):
            self.assertIn(item, str(errors))

    def test_local_guards(self):
        files = {"AGENTS.md": "甲" * 2100 + "\n" * 201 + "Flutter 1.2.3",
                 "docs/decisions/ADR-001-a.md": "", "docs/decisions/ADR-1-b.md": "",
                 "docs/packet-x": "", "docs/log.jsonl": "", "docs/log.LOG": "",
                 "docs/history/archive.log": ""}
        issues = list(docs.local_errors(set(files), files.__getitem__, set(), "3.47.9"))
        for item in ("6 KiB", "200 lines", "duplicate ADR", "Flutter 3.47.9",
                     "packet-x", "log.jsonl", "log.LOG"):
            self.assertIn(item, str(issues))
        self.assertNotIn("archive.log", str(issues))
