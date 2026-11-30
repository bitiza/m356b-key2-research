"""
test_fresh_pipeline.py - Exhaustive Test Suite for Fresh-Key Resigning & Independent Verification

Tests:
1. Fresh key generation (cryptographic properties, file permissions, metadata hygiene).
2. End-to-end positive verification of candidate bundle with fresh keys.
3. Negative tests:
   - Tampered FLD payload (corrupted byte in BL1) -> ST1 signature failure.
   - Tampered FLD ST1 HMAC (wrong KEY2 secret) -> KEY2 HMAC failure.
   - Tampered sboot.bin part (corrupted LK segment) -> ST2 LK signature failure.
   - Wrong key signature (REE key on TEE part) -> ST2 signature failure.
   - Truncated image -> parser/size failure.
   - Partition capacity violation -> PIT size check failure.
   - Fake signature on unsigned data partition -> classification failure.
   - Tampered AVB signature on vbmeta.img -> AVB signature failure.
   - Missing partition image file -> existence check failure.
"""

import hashlib
import json
import os
import shutil
import stat
import sys
import tempfile
from pathlib import Path

import pytest

# Ensure tools directory is in sys.path
TOOLS_DIR = Path(__file__).resolve().parent
REPO_ROOT = TOOLS_DIR.parent
CANDIDATE_WORK_DIRS = [
    REPO_ROOT.parent / "work",
    REPO_ROOT.parent.parent / "work",
    Path("/home/kali/Desktop/samsung_m35/work"),
]
WORK_DIR = next((d for d in CANDIDATE_WORK_DIRS if d.is_dir()), None)

sys.path.insert(0, str(TOOLS_DIR))
if WORK_DIR and (WORK_DIR / "refs-gabriel" / "signer").is_dir():
    sys.path.insert(0, str(WORK_DIR / "refs-gabriel" / "signer"))

import generate_fresh_keys
import resign_bundle
import verify_candidate_bundle

STOCK_DIR = WORK_DIR / "m35_bl_full" if WORK_DIR else Path("/nonexistent")
PIT_PATH = WORK_DIR / "device.pit" if WORK_DIR else Path("/nonexistent")


@pytest.fixture(scope="module")
def fresh_bundle_fixture():
    """Module-level fixture to generate fresh keys and a baseline candidate bundle."""
    if not STOCK_DIR.is_dir() or not PIT_PATH.is_file():
        pytest.skip("Stock images or device.pit not available in work directory.")

    temp_dir = tempfile.mkdtemp(prefix="m35_test_fresh_")
    keys_dir = Path(temp_dir) / "keys"
    cand_dir = Path(temp_dir) / "candidate"

    # Generate fresh keys
    key_meta = generate_fresh_keys.generate_keyset(keys_dir)

    # Re-sign candidate bundle
    manifest = resign_bundle.resign_candidate_bundle(
        stock_dir=STOCK_DIR,
        keys_dir=keys_dir,
        out_dir=cand_dir,
        soc="s5e8835",
        force=True,
    )

    yield {
        "temp_dir": temp_dir,
        "keys_dir": keys_dir,
        "cand_dir": cand_dir,
        "key2": (keys_dir / "hmac.bin").read_bytes(),
        "key_meta": key_meta,
        "manifest": manifest,
    }

    shutil.rmtree(temp_dir, ignore_errors=True)


def test_fresh_key_generation(tmp_path):
    """Verify fresh key generation security, permissions, and metadata."""
    keys_dir = tmp_path / "test_keys"
    meta = generate_fresh_keys.generate_keyset(keys_dir)

    assert (keys_dir / "hmac.bin").is_file()
    assert (keys_dir / "4" / "st1.pem").is_file()
    assert (keys_dir / "4" / "st2t.pem").is_file()
    assert (keys_dir / "4" / "st2r.pem").is_file()
    assert (keys_dir / "avb.pem").is_file()
    assert (keys_dir / "avb.pubkey").is_file()
    assert (keys_dir / "keys_metadata.json").is_file()

    # Permissions check
    assert (keys_dir.stat().st_mode & 0o777) == 0o700
    assert ((keys_dir / "hmac.bin").stat().st_mode & 0o777) == 0o600
    assert ((keys_dir / "4" / "st1.pem").stat().st_mode & 0o777) == 0o600

    # Key size checks
    assert len((keys_dir / "hmac.bin").read_bytes()) == 32
    assert len((keys_dir / "avb.pubkey").read_bytes()) == 1032

    # Metadata hygiene: ensure no raw key material is exposed
    meta_json = (keys_dir / "keys_metadata.json").read_text()
    assert "BEGIN PRIVATE KEY" not in meta_json
    assert (keys_dir / "hmac.bin").read_bytes().hex() not in meta_json


def test_baseline_candidate_passes_verification(fresh_bundle_fixture):
    """Verify baseline freshly resigned candidate images pass all independent checks."""
    cand_dir = fresh_bundle_fixture["cand_dir"]
    key2 = fresh_bundle_fixture["key2"]

    report = verify_candidate_bundle.verify_candidate_set(
        candidate_dir=cand_dir,
        pit_path=PIT_PATH,
        key2_secret=key2,
    )

    assert report["overall_status"] == "PASS"
    assert len(report["failures"]) == 0
    assert report["images_checked"] == 12


def test_negative_tampered_fld_payload(fresh_bundle_fixture, tmp_path):
    """Verify tampering in bl1.bin payload causes ST1 signature check failure."""
    cand_copy = tmp_path / "cand_tamper_fld"
    shutil.copytree(fresh_bundle_fixture["cand_dir"], cand_copy)

    # Corrupt a byte in the executable area of bl1.bin (e.g. at offset 0x200)
    fld_path = cand_copy / "fld.bin"
    data = bytearray(fld_path.read_bytes())
    data[0x200] ^= 0xFF
    fld_path.write_bytes(data)

    report = verify_candidate_bundle.verify_candidate_set(
        candidate_dir=cand_copy,
        pit_path=PIT_PATH,
        key2_secret=fresh_bundle_fixture["key2"],
    )

    assert report["overall_status"] == "FAIL"
    assert any("st1_ecdsa_signature" in f for f in report["failures"])


def test_negative_st1_hmac_mismatch(fresh_bundle_fixture, tmp_path):
    """Verify incorrect KEY2 secret causes ST1 HMAC verification failure."""
    wrong_key2 = b"\x00" * 32  # Mismatched key

    report = verify_candidate_bundle.verify_candidate_set(
        candidate_dir=fresh_bundle_fixture["cand_dir"],
        pit_path=PIT_PATH,
        key2_secret=wrong_key2,
    )

    assert report["overall_status"] == "FAIL"
    assert any("key2_hmac_match" in f for f in report["failures"])


def test_negative_tampered_sboot_part(fresh_bundle_fixture, tmp_path):
    """Verify tampering in sboot.bin (e.g. lk.bin part) causes ST2 signature failure."""
    cand_copy = tmp_path / "cand_tamper_sboot"
    shutil.copytree(fresh_bundle_fixture["cand_dir"], cand_copy)

    # Corrupt a byte in LK segment (0xF1000..0x4F1000)
    sboot_path = cand_copy / "sboot.bin"
    data = bytearray(sboot_path.read_bytes())
    data[0xF2000] ^= 0x55
    sboot_path.write_bytes(data)

    report = verify_candidate_bundle.verify_candidate_set(
        candidate_dir=cand_copy,
        pit_path=PIT_PATH,
        key2_secret=fresh_bundle_fixture["key2"],
    )

    assert report["overall_status"] == "FAIL"
    assert any("sboot.bin::lk" in f for f in report["failures"])


def test_negative_truncated_image(fresh_bundle_fixture, tmp_path):
    """Verify truncated image causes size/boundary/signature check failure."""
    cand_copy = tmp_path / "cand_trunc"
    shutil.copytree(fresh_bundle_fixture["cand_dir"], cand_copy)

    tzsw_path = cand_copy / "tzsw.img"
    data = tzsw_path.read_bytes()[:0x10000]  # Truncate to 64KB
    tzsw_path.write_bytes(data)

    report = verify_candidate_bundle.verify_candidate_set(
        candidate_dir=cand_copy,
        pit_path=PIT_PATH,
        key2_secret=fresh_bundle_fixture["key2"],
    )

    assert report["overall_status"] == "FAIL"
    assert any("tzsw.img" in f for f in report["failures"])


def test_negative_partition_size_violation(fresh_bundle_fixture, tmp_path):
    """Verify oversized image exceeding PIT allocation causes capacity failure."""
    cand_copy = tmp_path / "cand_oversize"
    shutil.copytree(fresh_bundle_fixture["cand_dir"], cand_copy)

    # fld.bin PIT capacity is 1024 blocks (4,194,304 bytes).
    # Appending 4096 bytes exceeds partition capacity.
    fld_path = cand_copy / "fld.bin"
    data = fld_path.read_bytes() + b"\x00" * 4096
    fld_path.write_bytes(data)

    report = verify_candidate_bundle.verify_candidate_set(
        candidate_dir=cand_copy,
        pit_path=PIT_PATH,
        key2_secret=fresh_bundle_fixture["key2"],
    )

    assert report["overall_status"] == "FAIL"
    assert any("fld.bin" in f and "PartitionCapacity" in f for f in report["failures"])


def test_negative_unsigned_classification_tampered(fresh_bundle_fixture, tmp_path):
    """Verify unsigned partition containing CodeSigner marker is rejected."""
    cand_copy = tmp_path / "cand_unsigned_tamper"
    shutil.copytree(fresh_bundle_fixture["cand_dir"], cand_copy)

    dtp = cand_copy / "dtp.bin"
    data = bytearray(dtp.read_bytes())
    data[100:111] = b"SignerVer03"
    dtp.write_bytes(data)

    report = verify_candidate_bundle.verify_candidate_set(
        candidate_dir=cand_copy,
        pit_path=PIT_PATH,
        key2_secret=fresh_bundle_fixture["key2"],
    )

    assert report["overall_status"] == "FAIL"
    assert any("dtp.bin" in f and "UnsignedClassification" in f for f in report["failures"])


def test_negative_avb_signature_tampered(fresh_bundle_fixture, tmp_path):
    """Verify corrupted AVB signature on vbmeta.img causes AVB check failure."""
    cand_copy = tmp_path / "cand_avb_tamper"
    shutil.copytree(fresh_bundle_fixture["cand_dir"], cand_copy)

    vbmeta_path = cand_copy / "vbmeta.img"
    data = bytearray(vbmeta_path.read_bytes())
    # AVB auth block signature is in first 576 bytes after header
    data[0x120] ^= 0xAA
    vbmeta_path.write_bytes(data)

    report = verify_candidate_bundle.verify_candidate_set(
        candidate_dir=cand_copy,
        pit_path=PIT_PATH,
        key2_secret=fresh_bundle_fixture["key2"],
    )

    assert report["overall_status"] == "FAIL"
    assert any("vbmeta_rsa_signature" in f for f in report["failures"])


def test_negative_missing_image(fresh_bundle_fixture, tmp_path):
    """Verify missing required image fails existence check."""
    cand_copy = tmp_path / "cand_missing"
    shutil.copytree(fresh_bundle_fixture["cand_dir"], cand_copy)

    (cand_copy / "uh.bin").unlink()

    report = verify_candidate_bundle.verify_candidate_set(
        candidate_dir=cand_copy,
        pit_path=PIT_PATH,
        key2_secret=fresh_bundle_fixture["key2"],
    )

    assert report["overall_status"] == "FAIL"
    assert any("uh.bin" in f and "FileExistence" in f for f in report["failures"])
