"""Repository checks validate navigation and ownership, not game behavior."""

import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from tools.check_repository import check_repository


class RepositoryChecksTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.write("src/app/main.gd", 'extends Node\nconst Clock = preload("res://src/world/clock.gd")\n')
        self.write("src/world/clock.gd", "extends RefCounted\n")
        self.write("README.md", "# Test\n\n[World](src/world/clock.gd)\n")
        self.manifest = {
            "schema_version": 1,
            "source_roots": ["src"],
            "entry_points": ["src/app/main.gd"],
            "modules": [
                {"id": "app", "status": "implemented", "paths": ["src/app"], "depends_on": ["world"]},
                {"id": "world", "status": "implemented", "paths": ["src/world"], "depends_on": []},
            ],
        }
        self.save_manifest()

    def write(self, relative, body):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(body, encoding="utf-8")

    def save_manifest(self):
        self.write("project-topology.json", json.dumps(self.manifest))

    def test_valid_graph_and_local_link_pass(self):
        self.assertEqual(check_repository(self.root), [])

    def test_broken_document_link_is_rejected(self):
        self.write("README.md", "[Missing](docs/missing.md)\n")
        self.assertTrue(any("missing.md" in error for error in check_repository(self.root)))

    def test_explicit_local_and_cross_document_anchors_pass(self):
        self.write("README.md", '<a id="overview"></a>\n[Here](#overview)\n[Rules](docs/rules.md#rules)\n')
        self.write("docs/rules.md", '<a id="rules"></a>\n## Rules\n')
        self.assertEqual(check_repository(self.root), [])

    def test_missing_cross_document_anchor_is_rejected(self):
        self.write("README.md", "[Rules](docs/rules.md#retired)\n")
        self.write("docs/rules.md", '<a id="rules"></a>\n## Rules\n')
        self.assertTrue(any("retired" in error for error in check_repository(self.root)))

    def test_missing_same_document_anchor_is_rejected(self):
        self.write("README.md", "[Missing](#retired)\n")
        self.assertTrue(any("retired" in error for error in check_repository(self.root)))

    def test_code_example_cannot_supply_a_navigable_anchor(self):
        for example in ['`<a id="example"></a>`', '```html\n<a id="example"></a>\n```']:
            with self.subTest(example=example):
                self.write("README.md", example + "\n[Missing](#example)\n")
                self.assertTrue(any("#example" in error for error in check_repository(self.root)))

    def test_missing_entry_point_is_rejected(self):
        self.manifest["entry_points"].append("scenes/missing.tscn")
        self.save_manifest()
        self.assertTrue(any("missing.tscn" in error for error in check_repository(self.root)))

    def test_missing_source_root_is_rejected(self):
        self.manifest["source_roots"].append("deleted_sources")
        self.save_manifest()
        self.assertTrue(any("deleted_sources" in error for error in check_repository(self.root)))

    def test_undeclared_dependency_is_rejected(self):
        self.manifest["modules"][0]["depends_on"] = []
        self.save_manifest()
        self.assertTrue(any("app -> world" in error for error in check_repository(self.root)))

    def test_missing_resource_target_is_rejected(self):
        self.write("src/app/main.gd", 'extends Node\nconst Missing = preload("res://src/world/missing.gd")\n')
        self.assertTrue(any("missing.gd" in error for error in check_repository(self.root)))

    def test_unowned_source_is_rejected(self):
        self.write("src/misc/stray.gd", "extends RefCounted\n")
        self.assertTrue(any("stray.gd" in error for error in check_repository(self.root)))

    def test_missing_implemented_module_path_is_rejected(self):
        self.manifest["modules"][1]["paths"].append("src/missing")
        self.save_manifest()
        self.assertTrue(any("src/missing" in error for error in check_repository(self.root)))

    def test_planned_module_may_have_no_sources(self):
        self.manifest["modules"].append(
            {"id": "survival", "status": "planned", "paths": ["src/survival"], "depends_on": ["world"]}
        )
        self.save_manifest()
        self.assertEqual(check_repository(self.root), [])

    def test_planned_module_with_source_requires_status_update(self):
        self.manifest["modules"].append(
            {"id": "survival", "status": "planned", "paths": ["src/survival"], "depends_on": ["world"]}
        )
        self.save_manifest()
        self.write("src/survival/needs.gd", "extends RefCounted\n")
        self.assertTrue(any("planned" in error for error in check_repository(self.root)))

    def test_external_links_are_not_local_files(self):
        self.write("README.md", "[Docs](https://example.com/docs)\n[Mail](mailto:hello@example.com)\n")
        self.assertEqual(check_repository(self.root), [])

    def test_traversal_outside_repository_is_rejected(self):
        self.write("README.md", "[Outside](../outside.md)\n")
        self.assertTrue(any("outside repository" in error for error in check_repository(self.root)))

    def test_invalid_manifest_reports_failure(self):
        self.write("project-topology.json", "{bad json")
        self.assertTrue(any("manifest" in error for error in check_repository(self.root)))


if __name__ == "__main__":
    unittest.main()
