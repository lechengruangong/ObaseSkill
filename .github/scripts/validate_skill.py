#!/usr/bin/env python3
"""校验 ObaseSkill 技能结构、版本号与变更记录（本地与 CI 共用）。"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SKILL_DIR = ROOT / "skills" / "obase-odm-config"
ENTRY = SKILL_DIR / "SKILL.md"
RELEASE_VERSION_RE = re.compile(r"^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$")
MAX_ENTRY_LINES = 300
MAX_ENTRY_BYTES = 40000


def main() -> int:
    errors: list[str] = []

    # 1. 版本号与变更记录
    version_file = ROOT / "version.txt"
    version = version_file.read_text(encoding="utf-8").strip() if version_file.exists() else ""
    if not RELEASE_VERSION_RE.match(version):
        errors.append(f"version.txt 的版本号无效: {version!r}")
    changelog = ROOT / "ChangeLogs" / f"{version}.md"
    if not changelog.exists():
        errors.append(f"缺少变更记录文件: {changelog.relative_to(ROOT)}")
    else:
        lines = changelog.read_text(encoding="utf-8").splitlines()
        if not lines or lines[0].strip() != f"# {version}":
            errors.append(f"{changelog.relative_to(ROOT)} 第一行必须是 '# {version}'")
        if len("\n".join(lines[1:]).strip()) < 20:
            errors.append(f"{changelog.relative_to(ROOT)} 的变更记录内容为空")

    # 2. SKILL.md 入口与 frontmatter
    if not ENTRY.exists():
        errors.append("缺少 skills/obase-odm-config/SKILL.md")
        for e in errors:
            print("ERROR:", e)
        return 1
    entry_text = ENTRY.read_text(encoding="utf-8")
    entry_bytes = len(entry_text.encode("utf-8"))
    entry_lines = len(entry_text.splitlines())
    if entry_lines > MAX_ENTRY_LINES or entry_bytes > MAX_ENTRY_BYTES:
        errors.append(
            f"SKILL.md 超出入口预算: {entry_lines} 行 / {entry_bytes} 字节 "
            f"(上限 {MAX_ENTRY_LINES} 行 / {MAX_ENTRY_BYTES} 字节)；请把长内容放入 references/"
        )
    lines = entry_text.splitlines()
    if not lines or lines[0].strip() != "---":
        errors.append("SKILL.md 缺少 opening frontmatter '---'")
    else:
        try:
            end = next(i for i in range(1, len(lines)) if lines[i].strip() == "---")
        except StopIteration:
            errors.append("SKILL.md frontmatter 缺少 closing '---'")
        else:
            fm = lines[1:end]
            names = [l for l in fm if l.startswith("name:")]
            descs = [l for l in fm if l.startswith("description:")]
            if names != ["name: obase-odm-config"]:
                errors.append("SKILL.md frontmatter 必须只有一行 'name: obase-odm-config'")
            if len(descs) != 1:
                errors.append("SKILL.md frontmatter 必须有一行单行 'description:'")
            elif len(descs[0].strip()) <= len("description:"):
                errors.append("SKILL.md frontmatter 的 description 为空")

    # 3. references 索引、引用文件、代码围栏
    refs = sorted((SKILL_DIR / "references").glob("*.md"))
    ref_names = {p.name for p in refs}
    for p in refs:
        if f"references/{p.name}" not in entry_text:
            errors.append(f"SKILL.md 的资源索引缺少 references/{p.name}")

    for p in [ENTRY] + refs:
        text = p.read_text(encoding="utf-8")
        if len(re.findall(r"^```", text, re.M)) % 2 != 0:
            errors.append(f"{p.relative_to(ROOT)} 的代码围栏不成对")
        dir_of = p.parent
        for m in re.finditer(r"\]\(([^)]+)\)", text):
            target = m.group(1).split("#")[0].strip()
            if not target or target.startswith(("http://", "https://", "mailto:")):
                continue
            if not (dir_of / target).resolve().exists():
                errors.append(f"{p.relative_to(ROOT)} 中的相对链接不存在: {target}")

    cited = set()
    for p in [ENTRY] + refs:
        cited.update(re.findall(r"references/([A-Za-z0-9_.-]+\.md)", p.read_text(encoding="utf-8")))
    for name in sorted(cited - ref_names):
        errors.append(f"正文引用了不存在的 references/{name}")

    if errors:
        for e in errors:
            print("ERROR:", e)
        print(f"FAILED ({len(errors)} errors)")
        return 1

    print(f"Version: {version}")
    print(f"Changelog: ChangeLogs/{version}.md")
    print(f"SKILL.md: {entry_lines} lines / {entry_bytes} bytes (budget {MAX_ENTRY_LINES} lines / {MAX_ENTRY_BYTES} bytes)")
    print(f"References: {len(refs)} files, all indexed")
    print("OK: skill structure, version and changelog are valid")
    return 0


if __name__ == "__main__":
    sys.exit(main())
