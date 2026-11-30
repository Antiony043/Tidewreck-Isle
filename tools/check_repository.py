"""Check local documentation links and explicit Godot resource boundaries."""

import json
from pathlib import Path
import re
from urllib.parse import unquote, urlsplit


SOURCE_SUFFIXES = {".gd", ".tscn", ".tres"}
RESOURCE_REFERENCE = re.compile(r'''["']res://([^"']+)["']''')
MARKDOWN_LINK = re.compile(r"\]\(([^)]+)\)")


def check_repository(root: Path) -> list[str]:
    root = root.resolve()
    errors = []
    try:
        manifest = json.loads((root / "project-topology.json").read_text(encoding="utf-8"))
        if manifest["schema_version"] != 1:
            return ["manifest: unsupported schema_version"]
        modules = manifest["modules"]
        source_roots = manifest["source_roots"]
        entry_points = manifest["entry_points"]
        identifiers = [module["id"] for module in modules]
        if len(identifiers) != len(set(identifiers)):
            return ["manifest: duplicate module id"]
        for module in modules:
            if module["status"] not in {"implemented", "planned"}:
                return [f"manifest: invalid status for {module['id']}"]
            for dependency in module["depends_on"]:
                if dependency not in identifiers:
                    return [f"manifest: unknown dependency {dependency}"]
    except (OSError, ValueError, KeyError, TypeError) as error:
        return [f"manifest: {error}"]

    def local_path(relative: str) -> Path:
        path = (root / relative).resolve()
        if not path.is_relative_to(root):
            raise ValueError(f"outside repository: {relative}")
        return path

    owners = []
    try:
        for module in modules:
            for relative in module["paths"]:
                path = local_path(relative)
                owners.append((path, module))
                if module["status"] == "implemented" and not path.is_dir():
                    errors.append(f"implemented module path missing: {relative}")
        for relative in entry_points:
            if not local_path(relative).is_file():
                errors.append(f"entry point missing: {relative}")
    except (ValueError, KeyError, TypeError) as error:
        return [f"manifest: {error}"]

    def owner(path: Path):
        matches = [module for prefix, module in owners if path.is_relative_to(prefix)]
        if len(matches) == 1:
            return matches[0]
        return None

    docs = list(root.glob("*.md"))
    for markdown_root in (root / "docs", root / "assets"):
        if markdown_root.is_dir():
            docs.extend(markdown_root.rglob("*.md"))
    for path in docs:
        text = path.read_text(encoding="utf-8")
        # Code blocks may contain examples rather than navigable document links.
        text = re.sub(r"```.*?```", "", text, flags=re.DOTALL)
        for target in MARKDOWN_LINK.findall(text):
            target = target.strip().strip("<>")
            if not target or urlsplit(target).scheme:
                continue
            target, _, fragment = target.partition("#")
            target = unquote(target)
            resolved = (path.parent / target).resolve() if target else path.resolve()
            if not resolved.is_relative_to(root):
                errors.append(f"{path.relative_to(root)}: link outside repository: {target}")
            elif not resolved.exists():
                errors.append(f"{path.relative_to(root)}: broken local link: {target}")
            elif fragment and resolved.suffix == ".md":
                # Repository section links use stable explicit anchors, not heading slugs.
                anchor_text = re.sub(
                    r"```.*?```|`[^`]*`", "", resolved.read_text(encoding="utf-8"), flags=re.DOTALL
                )
                anchors = re.findall(
                    r'''<a\s+(?:id|name)=["']([^"']+)["']''',
                    anchor_text,
                )
                if unquote(fragment) not in anchors:
                    errors.append(
                        f"{path.relative_to(root)}: missing explicit anchor: {target}#{fragment}"
                    )

    for relative in source_roots:
        try:
            source_root = local_path(relative)
        except ValueError as error:
            errors.append(str(error))
            continue
        if not source_root.is_dir():
            errors.append(f"source root missing: {relative}")
            continue
        for path in source_root.rglob("*"):
            if not path.is_file() or path.suffix not in SOURCE_SUFFIXES:
                continue
            source_owner = owner(path.resolve())
            if source_owner is None:
                errors.append(f"unowned or overlapping source: {path.relative_to(root)}")
                continue
            if source_owner["status"] == "planned":
                errors.append(f"planned module contains implementation: {path.relative_to(root)}")
            text = path.read_text(encoding="utf-8")
            text = "\n".join(line for line in text.splitlines() if not line.lstrip().startswith("#"))
            for reference in RESOURCE_REFERENCE.findall(text):
                try:
                    target = local_path(reference)
                except ValueError as error:
                    errors.append(str(error))
                    continue
                if not target.exists():
                    errors.append(f"{path.relative_to(root)}: missing resource {reference}")
                    continue
                target_owner = owner(target)
                if target_owner and target_owner["id"] != source_owner["id"]:
                    if target_owner["id"] not in source_owner["depends_on"]:
                        errors.append(
                            f"undeclared dependency {source_owner['id']} -> {target_owner['id']}: "
                            f"{path.relative_to(root)}"
                        )
    return sorted(set(errors))


if __name__ == "__main__":
    problems = check_repository(Path(__file__).resolve().parents[1])
    for problem in problems:
        print(f"ERROR: {problem}")
    if problems:
        raise SystemExit(1)
    print("Repository navigation and explicit resource boundaries: PASS")
