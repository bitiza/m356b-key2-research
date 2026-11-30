#!/usr/bin/env python3
"""
resign_bundle.py - Standalone Candidate Bootloader Re-signing Tool

Re-signs Samsung Galaxy M35 5G (SM-M356B / s5e8835) stock firmware binaries
using a fresh, independent research keyset.

OPERATIONAL SAFETY:
- Purely offline. Zero network calls, no hardware communication.
- Output directory MUST be outside the git repository.
- Does not expose private key material or HMAC secrets in output manifests.
"""

import argparse
import datetime
import hashlib
import json
import os
import stat
import sys
import zlib
from pathlib import Path

# Add external reference signer to module search path if present
REPO_ROOT = Path(__file__).resolve().parent.parent
# Look for work directory in parent or parent.parent
CANDIDATE_WORK_DIRS = [
    REPO_ROOT.parent / "work",
    REPO_ROOT.parent.parent / "work",
    Path("/home/kali/Desktop/samsung_m35/work"),
]
WORK_DIR = next((d for d in CANDIDATE_WORK_DIRS if d.is_dir()), None)
if WORK_DIR:
    REFS_GABRIEL_SIGNER = WORK_DIR / "refs-gabriel" / "signer"
    if REFS_GABRIEL_SIGNER.is_dir():
        sys.path.insert(0, str(REFS_GABRIEL_SIGNER))

try:
    import cs
    import layout
    import signer
except ImportError as err:
    print(
        f"ERROR: Failed to import signing modules from {REFS_GABRIEL_SIGNER}: {err}",
        file=sys.stderr,
    )
    sys.exit(1)


def sha256_file(path: Path) -> str:
    """Compute hex SHA-256 digest of a file."""
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()


def resign_candidate_bundle(
    stock_dir: Path,
    keys_dir: Path,
    out_dir: Path,
    soc: str = "s5e8835",
    rollback: int | None = None,
    force: bool = False,
) -> dict:
    """Execute complete re-signing of candidate images using fresh keys."""
    if out_dir.exists() and any(out_dir.iterdir()) and not force:
        raise FileExistsError(
            f"Output directory {out_dir} is not empty. Use --force to overwrite."
        )

    out_dir.mkdir(parents=True, exist_ok=True)

    # 1. Load SoC Layout
    soc_layout = layout.get(soc)

    # 2. Load stock images directly from stock_dir
    print(f"Loading stock images from {stock_dir}...")
    stock = {}
    for name in soc_layout.names:
        p = stock_dir / name
        if not p.is_file():
            raise FileNotFoundError(f"Missing required stock image: {p}")
        stock[name] = p.read_bytes()

    signer._check(stock, soc_layout)
    signer.check(stock, soc_layout)
    fw_ver = signer.fw_version(stock, soc_layout)
    print(f"Stock images verified. Detected firmware version: {fw_ver}")

    # 3. Load fresh keys
    print(f"Loading fresh keys from {keys_dir}...")
    keys = cs.Keys.load(keys_dir)

    # Load key metadata if available (for manifest attribution)
    key_meta_file = keys_dir / "keys_metadata.json"
    key_meta = (
        json.loads(key_meta_file.read_text())
        if key_meta_file.is_file()
        else {}
    )

    # 4. Perform re-signing
    print("Re-signing candidate images...")
    resigned_images, check_results = signer.sign_images(
        stock, soc_layout, keys, rb=rollback
    )

    # 5. Write candidate images to out_dir
    manifest_entries = {}
    sha256_lines = []
    total_bytes = 0

    print(f"Writing candidate images to {out_dir}...")
    for name, data in resigned_images.items():
        dst = out_dir / name
        dst.write_bytes(data)
        os.chmod(dst, stat.S_IRUSR | stat.S_IWUSR | stat.S_IRGRP | stat.S_IROTH)

        digest = hashlib.sha256(data).hexdigest()
        size = len(data)
        total_bytes += size

        manifest_entries[name] = {
            "size": size,
            "sha256": digest,
            "classification": check_results.get(name, "candidate_signed"),
        }
        sha256_lines.append(f"{digest}  {name}\n")

    # 6. Generate SHA256SUMS file in candidate directory
    (out_dir / "SHA256SUMS").write_text("".join(sorted(sha256_lines)))

    # 7. Generate comprehensive machine-readable manifest
    manifest = {
        "manifest_version": "1.0.0",
        "generated_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "soc": soc,
        "firmware_version": fw_ver,
        "total_images": len(resigned_images),
        "total_bytes": total_bytes,
        "key_fingerprints": {
            "hmac_key_sha256": key_meta.get(
                "hmac_key_sha256", hashlib.sha256(keys.hmac_key).hexdigest()
            ),
            "st1_pub_sha256": key_meta.get(
                "st1_pub_sha256", hashlib.sha256(cs.pub_blob(keys.st1)).hexdigest()
            ),
            "st2t_key_index": key_meta.get(
                "st2t_key_index", f"{zlib.crc32(cs.pub_blob(keys.tee)):08x}"
            ),
            "st2r_key_index": key_meta.get(
                "st2r_key_index", f"{zlib.crc32(cs.pub_blob(keys.ree)):08x}"
            ),
            "avb_pub_sha256": key_meta.get(
                "avb_pub_sha256", hashlib.sha256(keys.avb_pub).hexdigest()
            ),
        },
        "images": manifest_entries,
    }

    manifest_file = out_dir / "candidate_manifest.json"
    manifest_file.write_text(json.dumps(manifest, indent=2) + "\n")

    print(
        f"Re-signing complete! {len(resigned_images)} images written ({total_bytes:,} bytes total)."
    )
    print(f"Manifest written to: {manifest_file}")
    return manifest


def main():
    parser = argparse.ArgumentParser(
        description="Offline candidate bootloader re-signing tool for SM-M356B."
    )
    parser.add_argument(
        "--stock-dir",
        type=Path,
        default=Path("/home/kali/Desktop/samsung_m35/work/m35_bl_full"),
        help="Directory containing stock binary images.",
    )
    parser.add_argument(
        "--keys-dir",
        type=Path,
        default=Path("/home/kali/Desktop/samsung_m35/work/fresh_keys"),
        help="Directory containing fresh research keys.",
    )
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=Path("/home/kali/Desktop/samsung_m35/work/fresh_candidate_images"),
        help="Target directory for candidate re-signed images (must be outside git).",
    )
    parser.add_argument(
        "--soc",
        type=str,
        default="s5e8835",
        help="Target SoC identifier (default: s5e8835).",
    )
    parser.add_argument(
        "--rollback",
        type=int,
        default=None,
        help="Optional rollback counter override.",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="Overwrite output directory if not empty.",
    )
    args = parser.parse_args()

    # Safety check: ensure out_dir is NOT inside git repo
    target = args.out_dir.resolve()
    try:
        target.relative_to(REPO_ROOT)
        print(
            f"ERROR: Target directory {target} is inside repository {REPO_ROOT}!",
            file=sys.stderr,
        )
        print(
            "Candidate image sets must be stored outside git to prevent repository bloat and leakage.",
            file=sys.stderr,
        )
        sys.exit(1)
    except ValueError:
        pass

    resign_candidate_bundle(
        stock_dir=args.stock_dir.resolve(),
        keys_dir=args.keys_dir.resolve(),
        out_dir=target,
        soc=args.soc,
        rollback=args.rollback,
        force=args.force,
    )


if __name__ == "__main__":
    main()
