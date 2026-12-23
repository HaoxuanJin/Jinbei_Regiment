#!/usr/bin/env python3
"""
Tripo v3 3D Miniature Archiving Pipeline for 《晋北铁流》 (M2).

- Reads `TRIPO_API_KEY` from CLI, env, `./.env`, or `../.env` (never hardcodes or prints secrets).
- Auto-detects Windows Registry SOCKS/HTTP proxy (`socks=host:port` -> `socks5h://host:port`).
- Batch-generates catalog assets concurrently (`--parallel N`, default 4) with rate-limit retry/backoff.
- Validates binary glTF 2.0 (`.glb`) header & JSON chunk integrity, computes SHA-256, and atomically writes:
    assets/models/tripo/<slug>/<slug>.glb
    assets/models/tripo/<slug>/preview.<ext>
    assets/models/tripo/<slug>/metadata.json
    assets/models/tripo/manifest.json
"""

from __future__ import annotations

import argparse
import concurrent.futures
import datetime as dt
import hashlib
import json
import os
import re
import struct
import sys
import threading
import time
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple
from urllib.parse import urlparse

import requests

try:
    from dotenv import dotenv_values
except ImportError:
    dotenv_values = None  # type: ignore

GLOBAL_BASE_URL = "https://openapi.tripo3d.ai/v3"
CN_BASE_URL = "https://openapi.tripo3d.com/v3"
DEFAULT_MODEL_VERSION = "v3.0-20250812"
DEFAULT_FACE_LIMIT = 12000
MAX_PROMPT_LENGTH = 1024
SLUG_PATTERN = re.compile(r"^[a-z0-9][a-z0-9_-]{0,63}$")

GLB_MAGIC = b"glTF"
GLB_JSON_CHUNK_TYPE = 0x4E4F534A  # "JSON"
GLB_BIN_CHUNK_TYPE = 0x004E4942   # "BIN\0"

_COMP_INFO = {
    5120: ("b", 1, 127.0, True),     # BYTE
    5121: ("B", 1, 255.0, False),    # UNSIGNED_BYTE
    5122: ("h", 2, 32767.0, True),   # SHORT
    5123: ("H", 2, 65535.0, False),  # UNSIGNED_SHORT
}
_TYPE_NUM_COMPS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT2": 4, "MAT3": 9, "MAT4": 16}

_manifest_lock = threading.Lock()


class TripoPipelineError(Exception):
    pass


class TripoConfigError(TripoPipelineError):
    pass


class TripoAPIError(TripoPipelineError):
    def __init__(self, message: str, status_code: int = 0, api_code: Optional[int] = None):
        super().__init__(message)
        self.status_code = status_code
        self.api_code = api_code


class TripoValidationError(TripoPipelineError):
    pass


def project_root() -> Path:
    return Path(__file__).resolve().parent.parent


def default_catalog_path() -> Path:
    return project_root() / "tools" / "jinbei_asset_catalog.json"


def default_archive_root() -> Path:
    return project_root() / "assets" / "models" / "tripo"


def parse_env_file(env_path: Path) -> Dict[str, str]:
    if not env_path.is_file():
        return {}
    if dotenv_values is not None:
        raw = dotenv_values(env_path)
        return {k: str(v).strip() for k, v in raw.items() if k and v is not None}
    result: Dict[str, str] = {}
    for line in env_path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#") or "=" not in stripped:
            continue
        key, val = stripped.split("=", 1)
        result[key.strip()] = val.strip().strip("'").strip('"')
    return result


def resolve_api_key(explicit_key: Optional[str] = None, env_path: Optional[Path] = None) -> str:
    if explicit_key and explicit_key.strip():
        return explicit_key.strip()
    env_var = os.environ.get("TRIPO_API_KEY", "").strip()
    if env_var:
        return env_var
    candidates: List[Path] = []
    if env_path is not None:
        candidates.append(env_path)
    else:
        root = project_root()
        candidates.append(root / ".env")
        candidates.append(root.parent / ".env")
    for cand in candidates:
        parsed = parse_env_file(cand)
        key = parsed.get("TRIPO_API_KEY", "").strip()
        if key:
            return key
    raise TripoConfigError(
        "TRIPO_API_KEY not found in environment, ./.env, or ../.env."
    )


def parse_windows_proxy_string(proxy_server: str) -> Optional[Dict[str, str]]:
    cleaned = (proxy_server or "").strip()
    if not cleaned:
        return None
    if "=" not in cleaned and ";" not in cleaned:
        url = cleaned if "://" in cleaned else f"http://{cleaned}"
        return {"http": url, "https": url}
    parts: Dict[str, str] = {}
    for token in cleaned.split(";"):
        token = token.strip()
        if not token:
            continue
        if "=" in token:
            scheme, addr = token.split("=", 1)
            parts[scheme.strip().lower()] = addr.strip()
        else:
            parts["default"] = token
    http_proxy: Optional[str] = None
    https_proxy: Optional[str] = None
    if "http" in parts:
        val = parts["http"]
        http_proxy = val if "://" in val else f"http://{val}"
    if "https" in parts:
        val = parts["https"]
        https_proxy = val if "://" in val else f"http://{val}"
    if "socks" in parts or "socks5" in parts:
        val = parts.get("socks5") or parts["socks"]
        socks_url = val if "://" in val else f"socks5h://{val}"
        http_proxy = http_proxy or socks_url
        https_proxy = https_proxy or socks_url
    if "default" in parts:
        val = parts["default"]
        def_url = val if "://" in val else f"http://{val}"
        http_proxy = http_proxy or def_url
        https_proxy = https_proxy or def_url
    if not http_proxy and not https_proxy:
        return None
    return {"http": http_proxy or https_proxy or "", "https": https_proxy or http_proxy or ""}


def detect_proxies(explicit_proxy: Optional[str] = None, disable_proxy: bool = False) -> Optional[Dict[str, str]]:
    if disable_proxy:
        return {"http": "", "https": ""}
    if explicit_proxy and explicit_proxy.strip():
        p = explicit_proxy.strip()
        return {"http": p, "https": p}
    env_https = os.environ.get("HTTPS_PROXY") or os.environ.get("https_proxy")
    env_http = os.environ.get("HTTP_PROXY") or os.environ.get("http_proxy")
    env_all = os.environ.get("ALL_PROXY") or os.environ.get("all_proxy")
    if env_https or env_http or env_all:
        return {
            "http": (env_http or env_https or env_all or "").strip(),
            "https": (env_https or env_http or env_all or "").strip(),
        }
    if sys.platform == "win32":
        try:
            import winreg

            reg_path = r"Software\Microsoft\Windows\CurrentVersion\Internet Settings"
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, reg_path) as key:
                proxy_enable, _ = winreg.QueryValueEx(key, "ProxyEnable")
                if int(proxy_enable) == 1:
                    proxy_server, _ = winreg.QueryValueEx(key, "ProxyServer")
                    return parse_windows_proxy_string(str(proxy_server))
        except OSError:
            return None
    return None


def validate_slug(slug: str) -> str:
    candidate = (slug or "").strip()
    if not SLUG_PATTERN.match(candidate):
        raise TripoConfigError(f"Invalid asset slug '{slug}'.")
    return candidate


def validate_prompt(prompt: str) -> str:
    cleaned = (prompt or "").strip()
    if not cleaned:
        raise TripoConfigError("Prompt must not be empty.")
    if len(cleaned) > MAX_PROMPT_LENGTH:
        raise TripoConfigError(f"Prompt length ({len(cleaned)}) exceeds {MAX_PROMPT_LENGTH} chars.")
    return cleaned


def validate_glb_bytes(data: bytes) -> Dict[str, Any]:
    if len(data) < 20:
        raise TripoValidationError(f"Invalid GLB: length {len(data)} < 20 bytes.")
    if data[0:4] != GLB_MAGIC:
        raise TripoValidationError(f"Invalid GLB magic header: {data[0:4]!r}.")
    version, declared_length, chunk0_length, chunk0_type = struct.unpack("<IIII", data[4:20])
    if version != 2:
        raise TripoValidationError(f"Unsupported GLB version: {version}.")
    if declared_length != len(data):
        raise TripoValidationError(f"Truncated GLB: header {declared_length} vs actual {len(data)}.")
    if chunk0_type != GLB_JSON_CHUNK_TYPE:
        raise TripoValidationError(f"Invalid GLB chunk0 type: 0x{chunk0_type:08X}.")
    if 20 + chunk0_length > len(data):
        raise TripoValidationError(f"GLB JSON chunk ({chunk0_length}) exceeds file bounds ({len(data)}).")
    json_bytes = data[20 : 20 + chunk0_length]
    try:
        gltf_json = json.loads(json_bytes.decode("utf-8").rstrip(" \t\r\n\x00"))
    except Exception as exc:
        raise TripoValidationError(f"Invalid GLB JSON chunk: {exc}") from exc
    if not isinstance(gltf_json, dict) or "asset" not in gltf_json:
        raise TripoValidationError("GLB JSON chunk missing 'asset' object.")
    return {
        "gltf_version": gltf_json.get("asset", {}).get("version", "2.0"),
        "generator": gltf_json.get("asset", {}).get("generator", "unknown"),
        "meshes_count": len(gltf_json.get("meshes", [])),
        "materials_count": len(gltf_json.get("materials", [])),
        "nodes_count": len(gltf_json.get("nodes", [])),
        "extensions_required": list(gltf_json.get("extensionsRequired", [])),
    }


def dequantize_glb_bytes(data: bytes) -> bytes:
    """
    Remove `KHR_mesh_quantization` (unsupported by Godot 4.7 built-in glTF importer) by
    converting quantized vertex attribute accessors (BYTE/UBYTE/SHORT/USHORT) to FLOAT32.
    Leaves non-quantized GLBs untouched.
    """
    validate_glb_bytes(data)
    _, _, chunk0_len, _ = struct.unpack("<IIII", data[4:20])
    gltf = json.loads(data[20 : 20 + chunk0_len].decode("utf-8").rstrip(" \t\r\n\x00"))
    ext_used = list(gltf.get("extensionsUsed", []))
    ext_req = list(gltf.get("extensionsRequired", []))
    if "KHR_mesh_quantization" not in ext_used and "KHR_mesh_quantization" not in ext_req:
        return data

    bin_offset = 20 + chunk0_len
    bin_data = bytearray()
    if bin_offset + 8 <= len(data):
        bin_len, bin_type = struct.unpack("<II", data[bin_offset : bin_offset + 8])
        if bin_type == GLB_BIN_CHUNK_TYPE:
            bin_data = bytearray(data[bin_offset + 8 : bin_offset + 8 + bin_len])

    # Collect accessor indices used as vertex attributes (not indices)
    attr_accessors: set[int] = set()
    for mesh in gltf.get("meshes", []):
        for prim in mesh.get("primitives", []):
            attrs = prim.get("attributes", {})
            for acc_idx in attrs.values():
                if isinstance(acc_idx, int):
                    attr_accessors.add(acc_idx)

    buffer_views = gltf.get("bufferViews", [])
    accessors = gltf.get("accessors", [])

    for acc_idx in sorted(attr_accessors):
        if acc_idx < 0 or acc_idx >= len(accessors):
            continue
        acc = accessors[acc_idx]
        comp_type = acc.get("componentType")
        if comp_type not in _COMP_INFO:
            continue
        bv_idx = acc.get("bufferView")
        if bv_idx is None or bv_idx < 0 or bv_idx >= len(buffer_views):
            continue
        bv = buffer_views[bv_idx]
        fmt_char, comp_bytes, norm_div, is_signed = _COMP_INFO[comp_type]
        num_comps = _TYPE_NUM_COMPS.get(acc.get("type", "SCALAR"), 1)
        count = int(acc.get("count", 0))
        normalized = bool(acc.get("normalized", False))

        src_offset = int(bv.get("byteOffset", 0)) + int(acc.get("byteOffset", 0))
        elem_size = comp_bytes * num_comps
        stride = int(bv.get("byteStride") or elem_size)

        # Pad BIN buffer to 4-byte alignment
        while len(bin_data) % 4 != 0:
            bin_data.append(0)
        new_bv_offset = len(bin_data)

        out_floats = bytearray(count * num_comps * 4)
        mins = [float("inf")] * num_comps
        maxs = [float("-inf")] * num_comps
        unpack_fmt = f"<{num_comps}{fmt_char}"
        pack_fmt = f"<{num_comps}f"

        for i in range(count):
            pos = src_offset + i * stride
            vals = struct.unpack_from(unpack_fmt, bin_data, pos)
            fvals: List[float] = []
            for c_i, v in enumerate(vals):
                if normalized:
                    fv = max(-1.0, float(v) / norm_div) if is_signed else (float(v) / norm_div)
                else:
                    fv = float(v)
                fvals.append(fv)
                if fv < mins[c_i]:
                    mins[c_i] = fv
                if fv > maxs[c_i]:
                    maxs[c_i] = fv
            struct.pack_into(pack_fmt, out_floats, i * num_comps * 4, *fvals)

        bin_data.extend(out_floats)
        new_bv = {
            "buffer": int(bv.get("buffer", 0)),
            "byteOffset": new_bv_offset,
            "byteLength": len(out_floats),
        }
        if "target" in bv:
            new_bv["target"] = bv["target"]
        new_bv_idx = len(buffer_views)
        buffer_views.append(new_bv)

        acc["bufferView"] = new_bv_idx
        acc["byteOffset"] = 0
        acc["componentType"] = 5126  # FLOAT
        acc.pop("normalized", None)
        if count > 0:
            acc["min"] = mins
            acc["max"] = maxs

    if "extensionsUsed" in gltf:
        gltf["extensionsUsed"] = [e for e in ext_used if e != "KHR_mesh_quantization"]
        if not gltf["extensionsUsed"]:
            gltf.pop("extensionsUsed", None)
    if "extensionsRequired" in gltf:
        gltf["extensionsRequired"] = [e for e in ext_req if e != "KHR_mesh_quantization"]
        if not gltf["extensionsRequired"]:
            gltf.pop("extensionsRequired", None)

    while len(bin_data) % 4 != 0:
        bin_data.append(0)
    if gltf.get("buffers"):
        gltf["buffers"][0]["byteLength"] = len(bin_data)

    json_bytes = json.dumps(gltf, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    while len(json_bytes) % 4 != 0:
        json_bytes += b" "

    total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_data)
    out = bytearray()
    out.extend(struct.pack("<4sII", GLB_MAGIC, 2, total_len))
    out.extend(struct.pack("<II", len(json_bytes), GLB_JSON_CHUNK_TYPE))
    out.extend(json_bytes)
    out.extend(struct.pack("<II", len(bin_data), GLB_BIN_CHUNK_TYPE))
    out.extend(bin_data)
    result = bytes(out)
    validate_glb_bytes(result)
    return result


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def atomic_write_bytes(target_path: Path, data: bytes) -> None:
    target_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = target_path.with_suffix(target_path.suffix + f".{os.getpid()}.{threading.get_ident()}.tmp")
    try:
        tmp_path.write_bytes(data)
        os.replace(tmp_path, target_path)
    finally:
        if tmp_path.exists():
            tmp_path.unlink(missing_ok=True)


def atomic_write_json(target_path: Path, payload: Dict[str, Any]) -> None:
    encoded = (json.dumps(payload, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    atomic_write_bytes(target_path, encoded)


def to_godot_res_path(file_path: Path, root: Optional[Path] = None) -> str:
    base = (root or project_root()).resolve()
    try:
        rel = file_path.resolve().relative_to(base)
        return "res://" + rel.as_posix()
    except ValueError:
        return file_path.resolve().as_posix()


def load_catalog(catalog_path: Optional[Path] = None) -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    path = catalog_path or default_catalog_path()
    if not path.is_file():
        raise TripoConfigError(f"Catalog file not found: {path}")
    raw = json.loads(path.read_text(encoding="utf-8"))
    style_suffix = str(raw.get("style_suffix", "")).strip()
    default_model = str(raw.get("default_model", DEFAULT_MODEL_VERSION)).strip()
    default_face_limit = int(raw.get("default_face_limit", DEFAULT_FACE_LIMIT))
    items = raw.get("assets", [])
    if not isinstance(items, list) or not items:
        raise TripoConfigError(f"Catalog {path} must contain a non-empty 'assets' list.")
    prepared: List[Dict[str, Any]] = []
    seen: set[str] = set()
    for entry in items:
        slug = validate_slug(str(entry.get("slug", "")))
        if slug in seen:
            raise TripoConfigError(f"Duplicate slug in catalog: {slug}")
        seen.add(slug)
        base_prompt = str(entry.get("prompt", "")).strip()
        full_prompt = f"{base_prompt}, {style_suffix}" if style_suffix else base_prompt
        validate_prompt(full_prompt)
        height = float(entry.get("target_height_m", 0.6))
        if height <= 0.01 or height > 20.0:
            raise TripoConfigError(f"[{slug}] invalid target_height_m: {height}")
        prepared.append({
            "slug": slug,
            "display_name": str(entry.get("display_name", slug)),
            "category": str(entry.get("category", "unit")),
            "replaces": list(entry.get("replaces", [])),
            "target_height_m": height,
            "facing_yaw_deg": float(entry.get("facing_yaw_deg", 0.0)),
            "face_limit": int(entry.get("face_limit", default_face_limit)),
            "model": str(entry.get("model", default_model)),
            "prompt": full_prompt,
        })
    return raw, prepared


def load_manifest(archive_root: Path) -> Dict[str, Any]:
    manifest_path = archive_root / "manifest.json"
    if not manifest_path.is_file():
        return {
            "schema_version": "1.0",
            "generator": "Tripo 3D OpenAPI v3 (tools/tripo_pipeline.py)",
            "updated_at": None,
            "assets": {},
        }
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or not isinstance(data.get("assets"), dict):
        raise TripoValidationError(f"Corrupted manifest at {manifest_path}")
    return data


def is_already_archived(archive_root: Path, slug: str) -> bool:
    glb_path = archive_root / slug / f"{slug}.glb"
    if not glb_path.is_file():
        return False
    try:
        manifest = load_manifest(archive_root)
        entry = manifest.get("assets", {}).get(slug)
        if not isinstance(entry, dict):
            return False
        raw = glb_path.read_bytes()
        if entry.get("sha256") and sha256_bytes(raw) != entry.get("sha256"):
            return False
        validate_glb_bytes(raw)
        return True
    except Exception:
        return False


class TripoV3Client:
    def __init__(
        self,
        api_key: str,
        base_url: str = GLOBAL_BASE_URL,
        proxies: Optional[Dict[str, str]] = None,
        timeout: float = 30.0,
    ):
        if not api_key or not api_key.strip():
            raise TripoConfigError("api_key cannot be empty.")
        self.api_key = api_key.strip()
        self.base_url = base_url.rstrip("/")
        self.proxies = proxies
        self.timeout = timeout
        self._local = threading.local()

    def _session(self) -> requests.Session:
        sess = getattr(self._local, "session", None)
        if sess is None:
            sess = requests.Session()
            if self.proxies is not None:
                sess.proxies.update(self.proxies)
                if self.proxies.get("http") == "" and self.proxies.get("https") == "":
                    sess.trust_env = False
            self._local.session = sess
        return sess

    def _headers(self, json_body: bool = False) -> Dict[str, str]:
        h = {"Authorization": f"Bearer {self.api_key}"}
        if json_body:
            h["Content-Type"] = "application/json"
        return h

    def _request_json(
        self,
        method: str,
        route: str,
        payload: Optional[Dict[str, Any]] = None,
        max_retries: int = 4,
    ) -> Dict[str, Any]:
        url = f"{self.base_url}/{route.lstrip('/')}"
        delay = 2.0
        for attempt in range(max_retries + 1):
            try:
                resp = self._session().request(
                    method=method,
                    url=url,
                    headers=self._headers(json_body=payload is not None),
                    json=payload,
                    timeout=self.timeout,
                )
            except requests.RequestException as exc:
                if attempt < max_retries:
                    time.sleep(delay)
                    delay = min(delay * 2.0, 20.0)
                    continue
                raise TripoAPIError(f"Network error contacting {url}: {exc}") from exc

            if resp.status_code in (429, 500, 502, 503, 504) and attempt < max_retries:
                time.sleep(delay)
                delay = min(delay * 2.0, 30.0)
                continue

            try:
                body = resp.json()
            except ValueError as exc:
                raise TripoAPIError(
                    f"Non-JSON response from {route} (HTTP {resp.status_code}): {resp.text[:200]}",
                    status_code=resp.status_code,
                ) from exc

            api_code = body.get("code")
            if resp.status_code >= 400 or (api_code is not None and api_code != 0):
                msg = body.get("message") or resp.text[:200]
                if api_code in (2000, 2002) and attempt < max_retries:
                    time.sleep(delay)
                    delay = min(delay * 2.0, 30.0)
                    continue
                raise TripoAPIError(
                    f"Tripo API error on {route} [HTTP {resp.status_code}, code={api_code}]: {msg}",
                    status_code=resp.status_code,
                    api_code=api_code if isinstance(api_code, int) else None,
                )
            data = body.get("data")
            if not isinstance(data, dict):
                raise TripoAPIError(f"Malformed Tripo response on {route}: missing 'data'.")
            return data
        raise TripoAPIError(f"Exhausted retries on {route}.")

    def get_balance(self) -> Dict[str, Any]:
        return self._request_json("GET", "/account/balance")

    def create_text_to_model_task(
        self,
        prompt: str,
        model: str = DEFAULT_MODEL_VERSION,
        face_limit: Optional[int] = DEFAULT_FACE_LIMIT,
    ) -> str:
        payload: Dict[str, Any] = {
            "prompt": validate_prompt(prompt),
            "model": (model or DEFAULT_MODEL_VERSION).strip(),
            "texture": True,
            "pbr": True,
        }
        if face_limit is not None:
            payload["face_limit"] = int(face_limit)
        data = self._request_json("POST", "/generation/text-to-model", payload=payload)
        task_id = str(data.get("task_id", "")).strip()
        if not task_id:
            raise TripoAPIError("Tripo API did not return task_id.")
        return task_id

    def get_task(self, task_id: str) -> Dict[str, Any]:
        return self._request_json("GET", f"/tasks/{task_id.strip()}")

    def wait_for_task(
        self,
        task_id: str,
        poll_interval: float = 4.0,
        max_wait_seconds: float = 420.0,
    ) -> Dict[str, Any]:
        deadline = time.monotonic() + max_wait_seconds
        terminal_failures = {"failed", "cancelled", "canceled", "banned", "expired", "error"}
        while True:
            task_data = self.get_task(task_id)
            status = str(task_data.get("status", "")).lower().strip()
            if status == "success":
                return task_data
            if status in terminal_failures:
                raise TripoAPIError(f"Task {task_id} failed with status '{status}'.")
            if time.monotonic() >= deadline:
                raise TripoAPIError(f"Timed out waiting for task {task_id} (last status='{status}').")
            time.sleep(poll_interval)

    def download_binary(self, url: str, max_retries: int = 3) -> bytes:
        delay = 2.0
        for attempt in range(max_retries + 1):
            try:
                resp = self._session().get(url, timeout=max(self.timeout, 90.0))
                resp.raise_for_status()
                return resp.content
            except requests.RequestException as exc:
                if attempt < max_retries:
                    time.sleep(delay)
                    delay *= 2.0
                    continue
                raise TripoAPIError(f"Failed downloading {url}: {exc}") from exc
        raise TripoAPIError(f"Failed downloading {url}")


def _coerce_url(val: Any) -> Optional[str]:
    if isinstance(val, str) and val.strip():
        return val.strip()
    if isinstance(val, dict):
        nested = val.get("url") or val.get("download_url")
        if isinstance(nested, str) and nested.strip():
            return nested.strip()
    return None


def extract_output_urls(task_data: Dict[str, Any]) -> Tuple[str, Optional[str]]:
    output = task_data.get("output")
    if not isinstance(output, dict):
        raise TripoAPIError("Task output missing.")
    model_url = (
        _coerce_url(output.get("pbr_model"))
        or _coerce_url(output.get("model_url"))
        or _coerce_url(output.get("model"))
        or _coerce_url(output.get("base_model"))
    )
    if not model_url:
        raise TripoAPIError(f"No downloadable model URL in task output: {list(output.keys())}")
    preview_url = (
        _coerce_url(output.get("rendered_image_url"))
        or _coerce_url(output.get("generated_image_url"))
        or _coerce_url(output.get("rendered_image"))
    )
    return model_url, preview_url


def generate_and_archive_one(
    client: TripoV3Client,
    spec: Dict[str, Any],
    archive_root: Path,
    poll_interval: float = 4.0,
    max_wait: float = 420.0,
) -> Dict[str, Any]:
    slug = spec["slug"]
    print(f"[{slug}] Submitting text-to-model task (face_limit={spec['face_limit']})...", flush=True)
    task_id = client.create_text_to_model_task(
        prompt=spec["prompt"],
        model=spec["model"],
        face_limit=spec["face_limit"],
    )
    print(f"[{slug}] Task {task_id} queued, polling...", flush=True)
    task_data = client.wait_for_task(task_id, poll_interval=poll_interval, max_wait_seconds=max_wait)
    model_url, preview_url = extract_output_urls(task_data)

    glb_bytes = dequantize_glb_bytes(client.download_binary(model_url))
    gltf_summary = validate_glb_bytes(glb_bytes)
    glb_hash = sha256_bytes(glb_bytes)

    asset_dir = archive_root / slug
    glb_path = asset_dir / f"{slug}.glb"
    atomic_write_bytes(glb_path, glb_bytes)

    preview_rel: Optional[str] = None
    if preview_url:
        ext = Path(urlparse(preview_url).path).suffix.lower()
        if ext not in {".png", ".webp", ".jpg", ".jpeg"}:
            ext = ".png"
        preview_path = asset_dir / f"preview{ext}"
        try:
            pbytes = client.download_binary(preview_url)
            if pbytes:
                atomic_write_bytes(preview_path, pbytes)
                preview_rel = f"{slug}/{preview_path.name}"
        except TripoAPIError:
            preview_rel = None

    now_iso = dt.datetime.now(dt.timezone.utc).isoformat()
    record: Dict[str, Any] = {
        "slug": slug,
        "display_name": spec["display_name"],
        "category": spec["category"],
        "replaces": spec["replaces"],
        "target_height_m": spec["target_height_m"],
        "facing_yaw_deg": spec["facing_yaw_deg"],
        "glb_res_path": to_godot_res_path(glb_path),
        "relative_glb_path": f"{slug}/{slug}.glb",
        "preview_file": preview_rel,
        "sha256": glb_hash,
        "byte_size": len(glb_bytes),
        "face_limit": spec["face_limit"],
        "gltf_info": gltf_summary,
        "task_id": task_id,
        "model": spec["model"],
        "prompt": spec["prompt"],
        "archived_at": now_iso,
    }
    atomic_write_json(asset_dir / "metadata.json", record)

    with _manifest_lock:
        manifest = load_manifest(archive_root)
        manifest["updated_at"] = now_iso
        manifest["assets"][slug] = record
        atomic_write_json(archive_root / "manifest.json", manifest)

    mb = len(glb_bytes) / (1024.0 * 1024.0)
    print(f"[{slug}] Archived OK ({mb:.2f} MB, meshes={gltf_summary['meshes_count']}, sha256={glb_hash[:12]})", flush=True)
    return record


def verify_archive(archive_root: Path) -> Tuple[bool, List[str]]:
    manifest_path = archive_root / "manifest.json"
    if not manifest_path.is_file():
        return False, [f"Missing manifest: {manifest_path}"]
    manifest = load_manifest(archive_root)
    assets = manifest.get("assets", {})
    issues: List[str] = []
    for slug, entry in assets.items():
        rel = entry.get("relative_glb_path") or f"{slug}/{slug}.glb"
        glb_path = archive_root / rel
        if not glb_path.is_file():
            issues.append(f"[{slug}] Missing GLB: {glb_path}")
            continue
        raw = glb_path.read_bytes()
        if entry.get("byte_size") is not None and len(raw) != int(entry["byte_size"]):
            issues.append(f"[{slug}] Size mismatch: {len(raw)} vs {entry['byte_size']}")
        if entry.get("sha256") and sha256_bytes(raw) != entry["sha256"]:
            issues.append(f"[{slug}] SHA-256 mismatch")
        try:
            validate_glb_bytes(raw)
        except TripoValidationError as exc:
            issues.append(f"[{slug}] Invalid GLB: {exc}")
    return len(issues) == 0, issues


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description="Tripo v3 3D Miniature Pipeline for 《晋北铁流》")
    p.add_argument("--catalog", type=Path, default=default_catalog_path(), help="Asset catalog JSON path")
    p.add_argument("--archive-root", type=Path, default=default_archive_root(), help="Archive output directory")
    p.add_argument("--parallel", type=int, default=4, help="Concurrent generation workers (default: 4)")
    p.add_argument("--skip-existing", action="store_true", help="Skip slugs already validly archived")
    p.add_argument("--only", type=str, default="", help="Comma-separated subset of slugs to generate")
    p.add_argument("--dry-run", action="store_true", help="Validate catalog and print plan without API calls")
    p.add_argument("--verify", action="store_true", help="Verify archived GLBs against manifest.json")
    p.add_argument("--fix-quantization", action="store_true", help="Dequantize archived GLBs for Godot compatibility")
    p.add_argument("--balance", action="store_true", help="Query Tripo account balance and exit")
    p.add_argument("--cn", action="store_true", help="Use CN endpoint openapi.tripo3d.com/v3")
    p.add_argument("--proxy", type=str, default=None, help="Explicit proxy URL")
    p.add_argument("--no-proxy", action="store_true", help="Disable proxy auto-detection")
    p.add_argument("--api-key", type=str, default=None, help="Explicit TRIPO_API_KEY override")
    p.add_argument("--poll-interval", type=float, default=4.0, help="Polling interval in seconds")
    return p


def main(argv: Optional[List[str]] = None) -> int:
    args = build_parser().parse_args(argv)
    if args.fix_quantization:
        manifest = load_manifest(args.archive_root)
        assets = manifest.get("assets", {})
        fixed = 0
        for slug, entry in assets.items():
            glb_path = args.archive_root / (entry.get("relative_glb_path") or f"{slug}/{slug}.glb")
            if not glb_path.is_file():
                continue
            raw = glb_path.read_bytes()
            deq = dequantize_glb_bytes(raw)
            if deq != raw:
                atomic_write_bytes(glb_path, deq)
                entry["sha256"] = sha256_bytes(deq)
                entry["byte_size"] = len(deq)
                entry["gltf_info"] = validate_glb_bytes(deq)
                atomic_write_json(glb_path.parent / "metadata.json", entry)
                fixed += 1
                print(f"[{slug}] Dequantized OK ({len(deq)/(1024*1024):.2f} MB)", flush=True)
        if fixed > 0:
            manifest["updated_at"] = dt.datetime.now(dt.timezone.utc).isoformat()
            atomic_write_json(args.archive_root / "manifest.json", manifest)
        print(f"FIX QUANTIZATION DONE: {fixed} GLBs updated.")
        return 0

    if args.verify:
        ok, issues = verify_archive(args.archive_root)
        if ok:
            m = load_manifest(args.archive_root)
            print(f"VERIFY OK: {len(m.get('assets', {}))} assets validated in {args.archive_root}")
            return 0
        for issue in issues:
            print(f"VERIFY FAIL: {issue}", file=sys.stderr)
        return 1

    _, specs = load_catalog(args.catalog)
    if args.only.strip():
        wanted = {s.strip() for s in args.only.split(",") if s.strip()}
        specs = [s for s in specs if s["slug"] in wanted]
        if not specs:
            print(f"No catalog entries match --only={args.only}", file=sys.stderr)
            return 2

    if args.dry_run:
        print(f"DRY RUN: catalog={args.catalog}, archive_root={args.archive_root}, parallel={args.parallel}")
        for s in specs:
            exists = is_already_archived(args.archive_root, s["slug"])
            action = "SKIP" if (args.skip_existing and exists) else "GENERATE"
            print(f"  [{action}] {s['slug']} ({s['display_name']}) h={s['target_height_m']}m faces={s['face_limit']} len(prompt)={len(s['prompt'])}")
        print(f"DRY RUN OK: {len(specs)} assets validated.")
        return 0

    api_key = resolve_api_key(explicit_key=args.api_key)
    proxies = detect_proxies(explicit_proxy=args.proxy, disable_proxy=args.no_proxy)
    base_url = CN_BASE_URL if args.cn else GLOBAL_BASE_URL
    client = TripoV3Client(api_key=api_key, base_url=base_url, proxies=proxies)

    if args.balance:
        bal = client.get_balance()
        print(f"Tripo balance: {json.dumps(bal, ensure_ascii=False)}")
        return 0

    to_run: List[Dict[str, Any]] = []
    for s in specs:
        if args.skip_existing and is_already_archived(args.archive_root, s["slug"]):
            print(f"[{s['slug']}] Already archived and valid, skipping.", flush=True)
        else:
            to_run.append(s)

    if not to_run:
        print("All selected assets are already archived.")
        return 0

    workers = max(1, min(args.parallel, len(to_run)))
    print(f"Generating {len(to_run)} assets with parallel={workers} -> {args.archive_root}", flush=True)
    failures: List[Tuple[str, str]] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
        futs = {
            pool.submit(generate_and_archive_one, client, spec, args.archive_root, args.poll_interval): spec["slug"]
            for spec in to_run
        }
        for fut in concurrent.futures.as_completed(futs):
            slug = futs[fut]
            try:
                fut.result()
            except Exception as exc:
                print(f"[{slug}] FAILED: {exc}", file=sys.stderr, flush=True)
                failures.append((slug, str(exc)))

    ok, issues = verify_archive(args.archive_root)
    if failures or not ok:
        for slug, err in failures:
            print(f"SUMMARY FAIL [{slug}]: {err}", file=sys.stderr)
        for issue in issues:
            print(f"VERIFY FAIL: {issue}", file=sys.stderr)
        return 1

    print(f"ALL DONE: {len(to_run)} generated, archive verified OK.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
