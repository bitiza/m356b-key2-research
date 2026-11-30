#!/usr/bin/env python3
"""
generate_fresh_keys.py - Standalone Fresh Keyset Generator

Generates a fresh, independent research keyset for the SM-M356B (s5e8835) platform:
- KEY2 HMAC secret (32 bytes cryptographically secure random)
- CodeSigner ST1 private key (ECDSA P-384)
- CodeSigner ST2 TEE private key (ECDSA P-384)
- CodeSigner ST2 REE private key (ECDSA P-384)
- Android Verified Boot private key (RSA-4096)
- AVB public key structure (AvbRSAPublicKeyHeader, 1032 bytes)

SAFETY & SECURITY:
- Private key material MUST be kept OUTSIDE the git repository.
- File permissions are set to 0600 (read/write for owner only).
- Metadata summary logs ONLY public key fingerprints / SHA-256 hashes (never private keys).
- Offline use only. Never transmits keys over any network or hardware channel.
"""

import argparse
import datetime
import hashlib
import json
import os
import secrets
import stat
import sys
import zlib
from pathlib import Path

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec, rsa


def pub_blob(key: ec.EllipticCurvePrivateKey) -> bytes:
    """Format EC P-384 public key into standard 524-byte CodeSigner public blob."""
    pub = key.public_key().public_numbers()
    out = bytearray(524)
    out[20:68] = pub.x.to_bytes(48, "big")
    out[88:136] = pub.y.to_bytes(48, "big")
    return bytes(out)


def encode_avb_pubkey(rsa_key: rsa.RSAPrivateKey) -> bytes:
    """Encode RSA-4096 public key into 1032-byte AVB binary structure."""
    pub = rsa_key.public_key().public_numbers()
    bits = 4096
    width = bits // 8  # 512 bytes
    n = pub.n
    n0_inv = (-pow(n & 0xFFFFFFFF, -1, 1 << 32)) & 0xFFFFFFFF
    rr = pow(2, bits * 2, n).to_bytes(width, "big")
    return (
        bits.to_bytes(4, "big")
        + n0_inv.to_bytes(4, "big")
        + n.to_bytes(width, "big")
        + rr
    )


def generate_keyset(out_dir: Path, force: bool = False) -> dict:
    """Generate the complete fresh research keyset."""
    if out_dir.exists() and any(out_dir.iterdir()) and not force:
        raise FileExistsError(
            f"Keys directory {out_dir} is not empty. Use --force to overwrite."
        )

    out_dir.mkdir(parents=True, exist_ok=True)
    os.chmod(out_dir, stat.S_IRWXU)  # 0700

    dir_st = out_dir / "4"
    dir_st.mkdir(parents=True, exist_ok=True)
    os.chmod(dir_st, stat.S_IRWXU)  # 0700

    # 1. KEY2 HMAC secret (32 bytes)
    hmac_key = secrets.token_bytes(32)
    hmac_file = out_dir / "hmac.bin"
    hmac_file.write_bytes(hmac_key)
    os.chmod(hmac_file, stat.S_IRUSR | stat.S_IWUSR)  # 0600

    # 2. EC P-384 private keys (ST1, ST2 TEE, ST2 REE)
    ec_keys = {}
    for name in ("st1", "st2t", "st2r"):
        key = ec.generate_private_key(ec.SECP384R1())
        pem = key.private_bytes(
            encoding=serialization.Encoding.PEM,
            format=serialization.PrivateFormat.PKCS8,
            encryption_algorithm=serialization.NoEncryption(),
        )
        fpath = dir_st / f"{name}.pem"
        fpath.write_bytes(pem)
        os.chmod(fpath, stat.S_IRUSR | stat.S_IWUSR)
        ec_keys[name] = key

    # 3. RSA-4096 private key (AVB)
    rsa_key = rsa.generate_private_key(public_exponent=65537, key_size=4096)
    rsa_pem = rsa_key.private_bytes(
        encoding=serialization.Encoding.PEM,
        format=serialization.PrivateFormat.PKCS8,
        encryption_algorithm=serialization.NoEncryption(),
    )
    avb_pem_file = out_dir / "avb.pem"
    avb_pem_file.write_bytes(rsa_pem)
    os.chmod(avb_pem_file, stat.S_IRUSR | stat.S_IWUSR)

    # 4. Derived AVB public key structure
    avb_pub = encode_avb_pubkey(rsa_key)
    avb_pub_file = out_dir / "avb.pubkey"
    avb_pub_file.write_bytes(avb_pub)
    os.chmod(avb_pub_file, stat.S_IRUSR | stat.S_IWUSR)

    # Public-only metadata summary (NO private keys or HMAC bytes!)
    st1_pub = pub_blob(ec_keys["st1"])
    st2t_pub = pub_blob(ec_keys["st2t"])
    st2r_pub = pub_blob(ec_keys["st2r"])

    meta = {
        "generated_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "key_derivation": "CSPRNG (secrets.token_bytes / OpenSSL)",
        "intended_platform": "Samsung Galaxy M35 5G (SM-M356B / s5e8835)",
        "hmac_key_sha256": hashlib.sha256(hmac_key).hexdigest(),
        "hmac_key_crc32": f"{zlib.crc32(hmac_key):08x}",
        "st1_pub_sha256": hashlib.sha256(st1_pub).hexdigest(),
        "st2t_pub_sha256": hashlib.sha256(st2t_pub).hexdigest(),
        "st2t_key_index": f"{zlib.crc32(st2t_pub):08x}",
        "st2r_pub_sha256": hashlib.sha256(st2r_pub).hexdigest(),
        "st2r_key_index": f"{zlib.crc32(st2r_pub):08x}",
        "avb_pub_sha256": hashlib.sha256(avb_pub).hexdigest(),
        "keys_dir": str(out_dir.resolve()),
    }

    meta_file = out_dir / "keys_metadata.json"
    meta_file.write_text(json.dumps(meta, indent=2) + "\n")
    os.chmod(meta_file, stat.S_IRUSR | stat.S_IWUSR)

    return meta


def main():
    parser = argparse.ArgumentParser(
        description="Generate fresh independent keyset for SM-M356B research."
    )
    parser.add_argument(
        "--keys-dir",
        type=Path,
        default=Path("/home/kali/Desktop/samsung_m35/work/fresh_keys"),
        help="Target directory for fresh keys (must be OUTSIDE repository).",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="Overwrite existing keys in the target directory.",
    )
    args = parser.parse_args()

    # Safety check: ensure target directory is NOT inside git repository
    target = args.keys_dir.resolve()
    repo_root = Path(__file__).resolve().parent.parent
    try:
        target.relative_to(repo_root)
        print(
            f"ERROR: Target keys directory {target} is inside the repository {repo_root}!",
            file=sys.stderr,
        )
        print(
            "Private keys must NEVER be stored inside the git repository.",
            file=sys.stderr,
        )
        sys.exit(1)
    except ValueError:
        pass  # Good: outside repo

    print(f"Generating fresh independent research keyset in: {target}")
    meta = generate_keyset(target, force=args.force)
    print("Keyset successfully generated!")
    print(f"  HMAC SHA-256 ID:   {meta['hmac_key_sha256'][:16]}...")
    print(f"  HMAC CRC32:        0x{meta['hmac_key_crc32']}")
    print(f"  ST2 TEE Key Index: 0x{meta['st2t_key_index']}")
    print(f"  ST2 REE Key Index: 0x{meta['st2r_key_index']}")
    print(f"  AVB Pub SHA-256:   {meta['avb_pub_sha256'][:16]}...")


if __name__ == "__main__":
    main()
