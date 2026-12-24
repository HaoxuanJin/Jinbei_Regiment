#!/usr/bin/env python3
"""
晋北铁流（Jinbei Independent Regiment）3D 重型资产版本管理与 Google Drive 同步工具。

设计原理（类 Git LFS 指针模式，零 GitHub LFS 费用）：
  1. Git 仓库只跟踪一个极小的文本锁文件 `assets_lock.json`（记录每个资产路径对应的 SHA256 与大小）。
  2. Google Drive 共享目录作为「不可变内容寻址对象库（objects/<sha256[:2]>/<sha256><ext>）」：
     - 每次修改资产并 push，都会以新 SHA256 存入对象库，**绝不覆盖旧版本**；
     - 多人同时修改同一资产时，合并 `assets_lock.json` 会像代码一样触发明确的 Git 冲突提示，杜绝静默覆盖；
     - 执行 `git checkout <旧分支/旧commit>` 后跑 `pull`，即可精确还原该历史 commit 对应的旧版模型！

常用命令：
  python tools/sync_assets.py status                 # 对比本地文件 vs assets_lock.json vs 云盘对象库
  python tools/sync_assets.py push                   # 将本地新增/修改的资产写入云盘对象库，并更新 assets_lock.json
  python tools/sync_assets.py pull                   # 严格按当前 Git 的 assets_lock.json 精准拉取对应版本到本地
  python tools/sync_assets.py set-dir "G:\\..."      # 保存本机 Google Drive 共享目录路径
"""

from __future__ import annotations

import argparse
import getpass
import hashlib
import json
import os
import shutil
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Dict, List, Optional, Tuple

PROJECT_ROOT = Path(__file__).resolve().parent.parent
LOCK_FILE = PROJECT_ROOT / "assets_lock.json"
LOCAL_CONFIG_FILE = PROJECT_ROOT / ".assets_drive_path"
DEFAULT_FOLDER_NAME = "Jinbei_Regiment_Assets"
OBJECTS_SUBDIR = "objects"

# 纳入版本化云盘同步的目录与允许的扩展名（排除 Godot .import 缓存和散装中间贴图）
SYNC_RULES: List[Tuple[str, Tuple[str, ...]]] = [
    ("assets/models/tripo", (".glb", ".webp", ".json")),
    ("assets/textures/pbr", (".jpg", ".jpeg", ".png", ".webp")),
]

# 明确留在 GitHub 中直接管理的轻量文件
GIT_MANAGED_FILES = {
    "assets/models/tripo/manifest.json",
}


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def detect_drive_dir(explicit: Optional[str] = None) -> Optional[Path]:
    if explicit:
        return Path(explicit).expanduser().resolve()

    env_val = os.environ.get("JINBEI_ASSETS_DRIVE", "").strip()
    if env_val:
        return Path(env_val).expanduser().resolve()

    if LOCAL_CONFIG_FILE.exists():
        saved = LOCAL_CONFIG_FILE.read_text(encoding="utf-8").strip()
        if saved:
            return Path(saved).expanduser().resolve()

    candidates: List[Path] = []
    for letter in ("G", "H", "F", "E", "D"):
        for sub in ("我的云端硬盘", "My Drive", "共享云端硬盘", "Shared drives"):
            base = Path(f"{letter}:/{sub}")
            if base.exists():
                candidates.append(base / DEFAULT_FOLDER_NAME)
                for shared_sub in ("与我共享", "Shared with me"):
                    if (base / shared_sub).exists():
                        candidates.append(base / shared_sub / DEFAULT_FOLDER_NAME)

    home = Path.home()
    cloud_storage = home / "Library" / "CloudStorage"
    if cloud_storage.exists():
        for mac_root in cloud_storage.glob("GoogleDrive-*"):
            for sub in ("My Drive", "我的云端硬盘", "Shared drives", "共享云端硬盘"):
                if (mac_root / sub).exists():
                    candidates.append(mac_root / sub / DEFAULT_FOLDER_NAME)

    for c in candidates:
        if c.exists():
            return c
    return candidates[0] if candidates else None


def collect_local_files() -> Dict[str, Path]:
    found: Dict[str, Path] = {}
    for rel_root, exts in SYNC_RULES:
        root = PROJECT_ROOT / rel_root
        if not root.exists():
            continue
        for p in sorted(root.rglob("*")):
            if not p.is_file():
                continue
            rel = p.relative_to(PROJECT_ROOT).as_posix()
            if rel in GIT_MANAGED_FILES:
                continue
            if p.suffix.lower() in exts:
                found[rel] = p
    return found


def object_path(drive_dir: Path, sha256: str, rel_path: str) -> Path:
    ext = Path(rel_path).suffix.lower()
    return drive_dir / OBJECTS_SUBDIR / sha256[:2] / f"{sha256}{ext}"


def load_lock() -> dict:
    if not LOCK_FILE.exists():
        return {"schema_version": 2, "files": {}}
    return json.loads(LOCK_FILE.read_text(encoding="utf-8"))


def save_lock(lock_data: dict) -> None:
    lock_data["schema_version"] = 2
    lock_data["updated_at"] = datetime.now(timezone.utc).isoformat()
    files = lock_data.get("files", {})
    lock_data["file_count"] = len(files)
    lock_data["total_bytes"] = sum(int(v.get("size", 0)) for v in files.values())
    # 按路径排序输出，保证 Git diff 最小、合并冲突定位最清晰
    ordered = {
        "schema_version": lock_data["schema_version"],
        "updated_at": lock_data["updated_at"],
        "file_count": lock_data["file_count"],
        "total_bytes": lock_data["total_bytes"],
        "files": {k: files[k] for k in sorted(files.keys())},
    }
    LOCK_FILE.write_text(
        json.dumps(ordered, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


def fmt_mb(n_bytes: int) -> str:
    return f"{n_bytes / (1024 * 1024):.2f} MB"


def cmd_set_dir(drive_dir: str) -> int:
    p = Path(drive_dir).expanduser().resolve()
    LOCAL_CONFIG_FILE.write_text(str(p) + "\n", encoding="utf-8")
    print(f"[OK] 已保存本机云盘资产目录：{p}")
    return 0


def cmd_status(drive_dir: Path) -> int:
    lock = load_lock()
    locked_files: Dict[str, dict] = lock.get("files", {})
    local_files = collect_local_files()

    print(f"项目目录：{PROJECT_ROOT}")
    print(f"云盘对象库：{drive_dir / OBJECTS_SUBDIR}")
    print(f"Git 锁文件：{LOCK_FILE.name}（记录 {len(locked_files)} 个资产）")

    synced = 0
    missing_local = []
    modified_local = []
    untracked_local = sorted(set(local_files) - set(locked_files))
    missing_remote_obj = []

    for rel, meta in sorted(locked_files.items()):
        want_sha = meta["sha256"]
        obj = object_path(drive_dir, want_sha, rel)
        if not obj.exists():
            missing_remote_obj.append(rel)
        lp = local_files.get(rel)
        if lp is None:
            missing_local.append(rel)
        elif lp.stat().st_size != int(meta["size"]) or sha256_file(lp) != want_sha:
            modified_local.append(rel)
        else:
            synced += 1

    print(f"与 assets_lock.json 一致：{synced} 个")
    if missing_local:
        print(f"本地缺失（可 pull）：{len(missing_local)} 个")
        for r in missing_local[:15]:
            print(f"  - [缺失] {r}")
    if modified_local:
        print(f"本地已修改（可 push 更新锁文件，或 pull 还原）：{len(modified_local)} 个")
        for r in modified_local[:15]:
            print(f"  ~ [修改] {r}")
    if untracked_local:
        print(f"本地新增（未入锁，可 push）：{len(untracked_local)} 个")
        for r in untracked_local[:15]:
            print(f"  + [新增] {r}")
    if missing_remote_obj:
        print(f"[警告] 云盘对象库缺少以下锁文件引用的历史对象：{len(missing_remote_obj)} 个")
        for r in missing_remote_obj[:15]:
            print(f"  ! [缺对象] {r}")
    return 0


def cmd_push(drive_dir: Path, prune: bool = False) -> int:
    (drive_dir / OBJECTS_SUBDIR).mkdir(parents=True, exist_ok=True)
    local_files = collect_local_files()
    if not local_files:
        print("[警告] 本地未找到任何符合同步规则的资产。")
        return 1

    lock = load_lock()
    old_files: Dict[str, dict] = lock.get("files", {})
    new_files: Dict[str, dict] = {} if prune else dict(old_files)

    uploaded = 0
    reused = 0
    uploaded_bytes = 0
    lock_changed = 0
    now_iso = datetime.now(timezone.utc).isoformat()
    user_name = getpass.getuser()

    for rel, src in sorted(local_files.items()):
        size = src.stat().st_size
        digest = sha256_file(src)
        obj = object_path(drive_dir, digest, rel)

        if not obj.exists():
            obj.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, obj)
            uploaded += 1
            uploaded_bytes += size
            print(f"  [UPLOAD] {rel} -> objects/{digest[:2]}/{digest[:12]}... ({fmt_mb(size)})")
        else:
            reused += 1

        prev = old_files.get(rel)
        if prev is None or prev.get("sha256") != digest or int(prev.get("size", -1)) != size:
            new_files[rel] = {
                "sha256": digest,
                "size": size,
                "updated_at": now_iso,
                "updated_by": user_name,
            }
            lock_changed += 1
        else:
            new_files[rel] = prev

    lock["files"] = new_files
    save_lock(lock)

    print(
        f"[完成] 新上传对象 {uploaded} 个（{fmt_mb(uploaded_bytes)}），复用已有对象 {reused} 个；"
        f"assets_lock.json 更新 {lock_changed} 项（共 {len(new_files)} 项）。"
    )
    if lock_changed > 0:
        print("[下一步] 请执行 `git add assets_lock.json && git commit` 将资产版本指针提交到 GitHub。")
    return 0


def cmd_pull(drive_dir: Path, prune: bool = False) -> int:
    if not LOCK_FILE.exists():
        print(f"[错误] 未找到 {LOCK_FILE}，请先确认已 git pull 最新代码。")
        return 1

    lock = load_lock()
    locked_files: Dict[str, dict] = lock.get("files", {})
    if not locked_files:
        print("[警告] assets_lock.json 中没有资产记录。")
        return 0

    copied = 0
    skipped = 0
    missing = 0
    copied_bytes = 0

    for rel, meta in sorted(locked_files.items()):
        want_sha = meta["sha256"]
        want_size = int(meta["size"])
        dst = PROJECT_ROOT / rel

        if dst.exists() and dst.stat().st_size == want_size and sha256_file(dst) == want_sha:
            skipped += 1
            continue

        obj = object_path(drive_dir, want_sha, rel)
        if not obj.exists():
            print(f"  [缺失] 云盘对象库找不到 {rel} (sha256={want_sha[:12]}...)，请等待云盘同步完成或联系提交者。")
            missing += 1
            continue

        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(obj, dst)
        copied += 1
        copied_bytes += want_size
        print(f"  [PULL] {rel} ({fmt_mb(want_size)})")

    pruned = 0
    if prune:
        local_files = collect_local_files()
        for rel in sorted(set(local_files) - set(locked_files)):
            local_files[rel].unlink()
            pruned += 1
            print(f"  [PRUNE] {rel}")

    print(
        f"[完成] 精准拉取 {copied} 个（{fmt_mb(copied_bytes)}），已匹配跳过 {skipped} 个"
        + (f"，清理未入锁 {pruned} 个" if prune else "")
        + (f"，缺失 {missing} 个" if missing else "")
        + "。"
    )
    return 1 if missing else 0


def main() -> int:
    parser = argparse.ArgumentParser(description="晋北铁流 3D 资产版本化同步工具（Git 锁文件 + Google Drive 对象库）")
    parser.add_argument(
        "action",
        choices=["status", "pull", "push", "set-dir"],
        help="status=查看差异 | pull=按当前Git锁文件精准拉取 | push=上传新对象并更新锁文件 | set-dir=保存本机云盘路径",
    )
    parser.add_argument("path_arg", nargs="?", help="仅 set-dir 使用：本地 Google Drive 共享目录路径")
    parser.add_argument("--drive-dir", dest="drive_dir", default=None, help="临时指定云盘共享目录路径")
    parser.add_argument("--prune", action="store_true", help="push 时移除已删资产的锁记录；pull 时清理未入锁的本地多余资产")
    args = parser.parse_args()

    if args.action == "set-dir":
        if not args.path_arg:
            print("[错误] set-dir 需要传入目录路径，例如：python tools/sync_assets.py set-dir \"G:\\我的云端硬盘\\Jinbei_Regiment_Assets\"")
            return 2
        return cmd_set_dir(args.path_arg)

    drive_dir = detect_drive_dir(args.drive_dir)
    if drive_dir is None:
        print("[错误] 未自动检测到 Google Drive 挂载盘符。请先用 set-dir 指定路径：")
        print("  python tools/sync_assets.py set-dir \"G:\\我的云端硬盘\\Jinbei_Regiment_Assets\"")
        return 2

    if args.action == "status":
        return cmd_status(drive_dir)
    if args.action == "pull":
        return cmd_pull(drive_dir, prune=args.prune)
    if args.action == "push":
        return cmd_push(drive_dir, prune=args.prune)
    return 0


if __name__ == "__main__":
    sys.exit(main())
