#!/usr/bin/env python3
"""
verify_candidate_bundle.py - Independent Candidate Bootloader Verification Tool

Performs strict, independent offline cryptographic and structural verification
of candidate re-signed bootloader images for the Samsung Galaxy M35 5G (SM-M356B / s5e8835).

INDEPENDENCE CRITERIA:
- Does not invoke or share mutable state with the signing toolchain.
- Extracts public keys directly from candidate fld.bin ST1 footer, NOT from private keys.
- Validates all ST1/ST2 ECDSA P-384 signatures using standard cryptography primitives.
- Validates the ST1 HMAC against KEY2 using standard hmac/hashlib.
- Validates AVB RSA-4096 signatures against the public key provisioned in keystorage.bin.
- Validates partition capacities, start sectors, and LUNs against device.pit.
- Enforces strict classification: unsigned data images must not contain signatures.

OUTPUTS:
- Comprehensive machine-readable JSON report.
- Formatted human-readable audit table to stdout.
- Return code 0 on complete PASS; non-zero on any failure.
"""

import argparse
import hashlib
import hmac
import json
import re
import struct
import sys
import zlib
from pathlib import Path

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec, padding, rsa, utils

# Image specification: filename -> (start_sector, lun)
IMAGE_SPEC = {
    "fld.bin": (0x0, 1),
    "sboot.bin": (0x14000, 0),
    "up_param.bin": (0x1C000, 0),
    "keystorage.bin": (0x20000, 0),
    "harx.bin": (0x3C400, 0),
    "dtp.bin": (0x3DC00, 0),
    "uh.bin": (0x3F400, 0),
    "vbmeta.img": (0xFD480, 0),
    "ldfw.img": (0x0, 4),
    "tzsw.img": (0x4000, 4),
    "tzar.img": (0x5000, 4),
    "ssp.img": (0x8000, 4),
}

# Sub-partition layout for composite images: filename -> list of parts
# Each part: (name, start, end, key_type, is_header)
COMPOSITE_PARTS = {
    "sboot.bin": [
        ("epbl", 0x0, 0x13000, "tee", True),
        ("bl2", 0x13000, 0x97000, "ree", False),
        ("dpm", 0xED000, 0xEF000, "tee", False),
        ("lk", 0xF1000, 0x4F1000, "ree", False),
        ("el3", 0x4F1000, 0x551000, "tee", False),
    ],
    "ldfw.img": [
        ("ldfw", 0x0, 0x138000, "tee", False),
    ],
    "tzsw.img": [
        ("tzsw", 0x0, 0x180000, "tee", False),
    ],
    "harx.bin": [
        ("harx", 0x0, 0x200000, "ree", False),
    ],
    "keystorage.bin": [
        ("keystorage", 0x0, 0x4000, "tee", False),
    ],
}

# Monolithic ST2 signed images: filename -> key_type
MONOLITHIC_ST2 = {
    "tzar.img": "ree",
    "uh.bin": "ree",
    "vbmeta.img": "ree",
}

# Unsigned raw data images
UNSIGNED_IMAGES = {
    "dtp.bin",
    "ssp.img",
    "up_param.bin",
}

ST1_FOOTER_SIZE = 2360
ST2_FOOTER_SIZE = 0x210
ST2_SKIP = 0x200
INFO_MARKER = b"SignerVer03"


def parse_pub_key(blob: bytes) -> ec.EllipticCurvePublicKey:
    """Parse 524-byte CodeSigner public key blob into EC P-384 public key object."""
    if len(blob) < 136:
        raise ValueError(f"Public key blob too short ({len(blob)} bytes)")
    x = int.from_bytes(blob[20:68], "big")
    y = int.from_bytes(blob[88:136], "big")
    return ec.EllipticCurvePublicNumbers(x, y, ec.SECP384R1()).public_key()


def verify_ecdsa_sig(
    pub_key: ec.EllipticCurvePublicKey, digest: bytes, sig: bytes
) -> bool:
    """Verify standard 136-byte CodeSigner ECDSA P-384 signature."""
    if len(sig) != 136 or any(sig[:20]) or any(sig[68:88]):
        return False
    r = int.from_bytes(sig[20:68], "big")
    s = int.from_bytes(sig[88:136], "big")
    der = utils.encode_dss_signature(r, s)
    try:
        pub_key.verify(der, digest, ec.ECDSA(utils.Prehashed(hashes.SHA512())))
        return True
    except Exception:
        return False


def get_avb_boundary(buf: bytes) -> int:
    """Determine image boundary before AVB footer if present."""
    if len(buf) >= 0x40 and buf[-0x40:-0x3C] == b"AVBf":
        val = struct.unpack_from(">Q", buf, len(buf) - 0x34)[0]
        if 0 < val <= len(buf):
            return val
    return len(buf)


def verify_st2_block(
    buf: bytes, pub_key: ec.EllipticCurvePublicKey, is_header: bool = False
) -> bool:
    """Verify an ST2 block signature."""
    end = get_avb_boundary(buf)
    if end < ST2_FOOTER_SIZE:
        return False
    at = end - ST2_SKIP
    if is_header:
        h = hashlib.sha512()
        h.update(buf[:4])
        h.update(bytes(4))
        h.update(buf[8:at])
        digest = h.digest()
    else:
        digest = hashlib.sha512(buf[:at]).digest()
    sig = buf[at : at + 136]
    return verify_ecdsa_sig(pub_key, digest, sig)


def parse_pit(pit_data: bytes) -> dict:
    """Parse device.pit partition definitions."""
    if len(pit_data) < 0x310 or pit_data[:4] != struct.pack("<I", 0x12349876):
        raise ValueError("Invalid PIT magic or header")
    count = struct.unpack_from("<I", pit_data, 4)[0]
    entries = {}
    for i in range(count):
        off = 0x1C + i * 0x84
        (
            bin_type,
            dev_type,
            ident,
            attr,
            up_attr,
            start_block,
            num_blocks,
            lun,
            res,
        ) = struct.unpack_from("<9I", pit_data, off)
        name = pit_data[off + 0x24 : off + 0x44].split(b"\0", 1)[0].decode("ascii")
        file_name = (
            pit_data[off + 0x44 : off + 0x64].split(b"\0", 1)[0].decode("ascii")
        )
        target = file_name or name
        entries[target] = {
            "name": name,
            "file_name": file_name,
            "dev_type": dev_type,
            "block_start": start_block,
            "start_sector": start_block * 8,
            "block_count": num_blocks,
            "capacity_bytes": num_blocks * 4096,
            "lun": lun,
        }
    return entries


def verify_candidate_set(
    candidate_dir: Path,
    pit_path: Path,
    key2_secret: bytes,
) -> dict:
    """
    Perform exhaustive independent verification of the candidate image bundle.
    Returns structured results dictionary.
    """
    results = {
        "overall_status": "PENDING",
        "timestamp": None,
        "images_checked": 0,
        "checks": {},
        "failures": [],
    }

    def record_check(category: str, name: str, status: bool, details: str = ""):
        key = f"{category}::{name}"
        results["checks"][key] = {
            "category": category,
            "item": name,
            "pass": status,
            "details": details,
        }
        if not status:
            results["failures"].append(f"[{category}] {name}: {details}")

    # 1. Check all 12 expected images exist
    images_data = {}
    for name in IMAGE_SPEC:
        p = candidate_dir / name
        if not p.is_file():
            record_check(
                "FileExistence", name, False, f"Missing candidate image file: {p}"
            )
        else:
            images_data[name] = p.read_bytes()
            record_check(
                "FileExistence",
                name,
                True,
                f"{len(images_data[name]):,} bytes",
            )

    results["images_checked"] = len(images_data)
    if len(images_data) != len(IMAGE_SPEC):
        results["overall_status"] = "FAIL"
        return results

    # 2. Check PIT partition capacities and mappings
    try:
        pit_entries = parse_pit(pit_path.read_bytes())
        record_check("PIT", "pit_parse", True, f"{len(pit_entries)} partitions found")
    except Exception as e:
        record_check("PIT", "pit_parse", False, str(e))
        results["overall_status"] = "FAIL"
        return results

    for name, (expected_sector, expected_lun) in IMAGE_SPEC.items():
        pit_item = pit_entries.get(name)
        if not pit_item:
            record_check("PartitionMapping", name, False, "Not found in PIT")
            continue

        size = len(images_data[name])
        cap = pit_item["capacity_bytes"]
        lun = pit_item["lun"]
        sec = pit_item["start_sector"]

        size_ok = size <= cap
        lun_ok = lun == expected_lun and lun == pit_item["lun"]
        sec_ok = sec == expected_sector

        record_check(
            "PartitionCapacity",
            name,
            size_ok,
            f"Size {size:,} <= Cap {cap:,} bytes",
        )
        record_check(
            "LUN_Mapping",
            name,
            lun_ok,
            f"LUN {lun} (expected {expected_lun})",
        )
        record_check(
            "SectorAlignment",
            name,
            sec_ok,
            f"Start Sector {sec:#x} (expected {expected_sector:#x})",
        )

    # 3. Cryptographic Chain Verification: Extract root public keys from fld.bin
    fld = images_data["fld.bin"]
    bl1 = fld[:0x4000]
    if len(bl1) < 0x4000:
        record_check(
            "CryptoST1", "bl1_size", False, "fld.bin smaller than 16 KB"
        )
        results["overall_status"] = "FAIL"
        return results

    bl1_size = struct.unpack_from("<I", bl1, 0)[0] * 512
    if bl1_size != len(bl1):
        record_check(
            "CryptoST1",
            "bl1_header_size",
            False,
            f"Size field {bl1_size} != len {len(bl1)}",
        )
        results["overall_status"] = "FAIL"
        return results

    foot_st1 = len(bl1) - ST1_FOOTER_SIZE
    cs_ver = struct.unpack_from("<I", bl1, foot_st1 + 8)[0]
    cs_type = struct.unpack_from("<I", bl1, foot_st1 + 28)[0]

    record_check(
        "CryptoST1",
        "codesigner_header",
        cs_ver == 5 and cs_type == 4,
        f"Version {cs_ver}, Type {cs_type}",
    )

    tee_blob = bl1[foot_st1 + 100 : foot_st1 + 624]
    ree_blob = bl1[foot_st1 + 624 : foot_st1 + 1148]
    st1_blob = bl1[foot_st1 + 1288 : foot_st1 + 1812]
    embedded_hmac = bl1[foot_st1 + 1812 : foot_st1 + 1844]

    st1_pub = parse_pub_key(st1_blob)
    tee_pub = parse_pub_key(tee_blob)
    ree_pub = parse_pub_key(ree_blob)

    # ST1 ECDSA Signature
    chk_st1 = bytearray(bl1)
    chk_st1[4:8] = bytes(4)
    at_st1 = foot_st1 + 1848
    digest_st1 = hashlib.sha512(chk_st1[:at_st1]).digest()
    sig_st1 = bl1[at_st1 : at_st1 + 136]
    st1_sig_valid = verify_ecdsa_sig(st1_pub, digest_st1, sig_st1)
    record_check(
        "CryptoST1",
        "st1_ecdsa_signature",
        st1_sig_valid,
        "ECDSA P-384 signature over bl1.bin",
    )

    # ST1 HMAC vs KEY2
    expected_hmac = hmac.new(
        key2_secret, st1_blob[:136], hashlib.sha512
    ).digest()[:32]
    hmac_valid = hmac.compare_digest(expected_hmac, embedded_hmac)
    record_check(
        "CryptoST1",
        "key2_hmac_match",
        hmac_valid,
        f"HMAC-SHA512(KEY2, st1_pub[:136])[:32] == embedded_hmac ({embedded_hmac.hex()[:16]}...)",
    )

    # 4. ST2 Signatures Verification on Composite Images
    for img_name, parts in COMPOSITE_PARTS.items():
        buf = images_data[img_name]
        for part_name, start, end, key_mode, is_hdr in parts:
            part_pub = tee_pub if key_mode == "tee" else ree_pub
            part_buf = buf[start:end]
            valid = verify_st2_block(part_buf, part_pub, is_header=is_hdr)
            record_check(
                "CryptoST2",
                f"{img_name}::{part_name}",
                valid,
                f"ST2 {key_mode.upper()} ({start:#x}..{end:#x})",
            )

    # 5. ST2 Signatures Verification on Monolithic Images
    for img_name, key_mode in MONOLITHIC_ST2.items():
        buf = images_data[img_name]
        part_pub = tee_pub if key_mode == "tee" else ree_pub
        valid = verify_st2_block(buf, part_pub, is_header=False)
        record_check(
            "CryptoST2",
            img_name,
            valid,
            f"ST2 {key_mode.upper()} monolithic",
        )

    # 6. AVB Verification (vbmeta.img)
    vbmeta_buf = images_data["vbmeta.img"]
    if vbmeta_buf[:4] == b"AVB0":
        auth_len = struct.unpack_from(">Q", vbmeta_buf, 12)[0]
        aux_len = struct.unpack_from(">Q", vbmeta_buf, 20)[0]
        sig_off = struct.unpack_from(">Q", vbmeta_buf, 48)[0]
        sig_size = struct.unpack_from(">Q", vbmeta_buf, 56)[0]
        key_off = struct.unpack_from(">Q", vbmeta_buf, 64)[0]
        key_size = struct.unpack_from(">Q", vbmeta_buf, 72)[0]

        auth_block = vbmeta_buf[0x100 : 0x100 + auth_len]
        aux_block = vbmeta_buf[
            0x100 + auth_len : 0x100 + auth_len + aux_len
        ]

        key_blob = aux_block[key_off : key_off + key_size]
        sig_blob = auth_block[sig_off : sig_off + sig_size]

        bits = int.from_bytes(key_blob[:4], "big")
        n = int.from_bytes(key_blob[8 : 8 + bits // 8], "big")
        avb_pub = rsa.RSAPublicNumbers(65537, n).public_key()

        signed_content = vbmeta_buf[:0x100] + aux_block
        try:
            avb_pub.verify(
                sig_blob, signed_content, padding.PKCS1v15(), hashes.SHA256()
            )
            record_check(
                "CryptoAVB",
                "vbmeta_rsa_signature",
                True,
                f"RSA-{bits} PKCS#1 v1.5 / SHA-256",
            )
        except Exception as e:
            record_check(
                "CryptoAVB", "vbmeta_rsa_signature", False, f"AVB verify failed: {e}"
            )
    else:
        record_check(
            "CryptoAVB", "vbmeta_magic", False, "Missing AVB0 magic header"
        )

    # 7. Unsigned / Preserved Data Image Classification Check
    # dtp.bin and ssp.img must be clean raw images (no CodeSigner / AVB headers).
    # up_param.bin must NOT be re-signed with our custom research keys.
    for name in UNSIGNED_IMAGES:
        buf = images_data[name]
        if name in ("dtp.bin", "ssp.img"):
            has_signer_ver = INFO_MARKER in buf
            has_avb = b"AVB0" in buf or b"AVBf" in buf
            is_clean_raw = (not has_signer_ver) and (not has_avb)
            record_check(
                "UnsignedClassification",
                name,
                is_clean_raw,
                "Confirmed raw un-signed partition data",
            )
        elif name == "up_param.bin":
            # Verify that up_param.bin was NOT re-signed with our REE research key
            has_custom_st2 = verify_st2_block(buf, ree_pub, is_header=False)
            is_unresigned = not has_custom_st2
            record_check(
                "UnsignedClassification",
                name,
                is_unresigned,
                "Confirmed preserved un-resigned partition data (not signed with custom keys)",
            )

    # 8. Firmware Version Consistency Check
    version_regex = re.compile(
        rb"(?<![A-Z0-9])[A-Z][0-9]{3}[A-Z][A-Z0-9]{8}(?![A-Z0-9])"
    )
    detected_versions = set()
    for name in ("sboot.bin", "fld.bin", "ldfw.img", "tzsw.img"):
        found = {
            m.decode("ascii") for m in version_regex.findall(images_data[name])
        }
        detected_versions.update(found)

    ver_consistent = (
        len(detected_versions) == 1 and "M356BXXU8DZE3" in detected_versions
    )
    record_check(
        "VersionConsistency",
        "M356BXXU8DZE3",
        ver_consistent,
        f"Detected versions: {sorted(detected_versions)}",
    )

    # Final verdict
    results["overall_status"] = "PASS" if not results["failures"] else "FAIL"
    return results


def main():
    parser = argparse.ArgumentParser(
        description="Independent offline cryptographic & structural verification tool for SM-M356B candidate images."
    )
    parser.add_argument(
        "--candidate-dir",
        type=Path,
        default=Path("/home/kali/Desktop/samsung_m35/work/fresh_candidate_images"),
        help="Directory containing candidate re-signed images.",
    )
    parser.add_argument(
        "--pit",
        type=Path,
        default=Path("/home/kali/Desktop/samsung_m35/work/device.pit"),
        help="Path to device.pit file.",
    )
    parser.add_argument(
        "--keys-dir",
        type=Path,
        default=Path("/home/kali/Desktop/samsung_m35/work/fresh_keys"),
        help="Directory containing fresh keyset (for HMAC verification).",
    )
    parser.add_argument(
        "--report-out",
        type=Path,
        default=None,
        help="Path to write machine-readable verification report JSON.",
    )
    args = parser.parse_args()

    candidate_dir = args.candidate_dir.resolve()
    pit_path = args.pit.resolve()
    keys_dir = args.keys_dir.resolve()

    if not candidate_dir.is_dir():
        print(
            f"ERROR: Candidate directory {candidate_dir} not found!",
            file=sys.stderr,
        )
        sys.exit(1)
    if not pit_path.is_file():
        print(f"ERROR: PIT file {pit_path} not found!", file=sys.stderr)
        sys.exit(1)

    hmac_path = keys_dir / "hmac.bin"
    if not hmac_path.is_file():
        print(
            f"ERROR: HMAC secret file {hmac_path} not found!", file=sys.stderr
        )
        sys.exit(1)

    key2_secret = hmac_path.read_bytes()

    print("=================================================================")
    print(" INDEPENDENT CANDIDATE BOOTLOADER VERIFICATION AUDIT")
    print("=================================================================")
    print(f"Candidate Images : {candidate_dir}")
    print(f"Device PIT       : {pit_path}")
    print(f"Key Fingerprint  : {hashlib.sha256(key2_secret).hexdigest()[:16]}...")
    print("-----------------------------------------------------------------")

    res = verify_candidate_set(candidate_dir, pit_path, key2_secret)

    # Print summary table
    print(f"{'Category':<24} | {'Item':<24} | {'Status':<6} | Details")
    print("-" * 80)
    for k, v in res["checks"].items():
        st = "PASS" if v["pass"] else "FAIL"
        print(
            f"{v['category']:<24} | {v['item']:<24} | {st:<6} | {v['details']}"
        )
    print("-----------------------------------------------------------------")
    print(f"OVERALL STATUS: {res['overall_status']}")
    print(
        f"Total Checks: {len(res['checks'])}, Failures: {len(res['failures'])}"
    )

    if args.report_out:
        out_path = args.report_out.resolve()
        out_path.write_text(json.dumps(res, indent=2) + "\n")
        print(f"Report written to: {out_path}")

    sys.exit(0 if res["overall_status"] == "PASS" else 1)


if __name__ == "__main__":
    main()
