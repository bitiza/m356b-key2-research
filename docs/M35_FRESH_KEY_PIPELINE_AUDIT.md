# Samsung M35 Fresh-Key Pipeline & Independent Verification Audit

**Target Platform**: Samsung Galaxy M35 5G (`SM-M356B`), Exynos 1380 (`s5e8835`), stock firmware `M356BXXU8DZE3`.  
**Pipeline Implementation**: `tools/generate_fresh_keys.py`, `tools/resign_bundle.py`, `tools/verify_candidate_bundle.py`.  
**Test Suite**: `tools/test_fresh_pipeline.py` (10 automated unit tests, including 8 negative failure injections).  
**Operational Status**: **PURE OFFLINE RESEARCH ARTIFACT**. Zero device communication, zero USB interaction, no hardware fuse burning, no hardware staging. Device remains in stock, unfused state in Download Mode.

---

## 1. Executive Summary

This audit establishes the successful implementation and validation of an offline, standalone fresh-key generation, candidate image re-signing, and independent verification pipeline for the SM-M356B platform.

### Headline Results
1. **Fresh Research Keyset Generated**: An independent, non-repo keyset was generated with cryptographically secure random material (`work/fresh_keys/`, outside git). The exposed test key was **not** reused.
2. **Candidate Image Bundle Built**: All 12 bootloader and secure firmware partitions were processed and re-signed into `work/fresh_candidate_images/` (38,740,824 bytes total).
3. **Independent Verification Passed (69/69 Checks)**: A completely decoupled verification engine verified ST1/ST2 signatures, the ST1 HMAC relationship against KEY2, AVB RSA-4096 signatures, PIT capacities, LUN mappings, sector alignments, unsigned partition classifications, and version consistency.
4. **Negative Test Suite Validated (10/10 Tests Passed)**: Automated failure injection verified that the independent verifier reliably catches tampered payloads, incorrect HMACs, corrupted bootloader segments, wrong key modes, truncated files, partition overflows, unsigned tampering, and corrupted AVB headers.
5. **Strict Key Custody**: Private key material and the 32-byte KEY2 secret reside exclusively outside git under restrictive permissions (`0700`/`0600`).

---

## 2. Fresh Keyset Identity & Custody Verification

All private keys were generated via standard CSPRNG routines and stored in `work/fresh_keys/` (outside git). The repository `.gitignore` strictly prohibits staging or committing any key files.

### Public Key Fingerprints & Non-Secret Metadata
| Key Component | Algorithm | Fingerprint / Key Index | Notes |
| :--- | :---: | :---: | :--- |
| **KEY2 Secret (HMAC)** | HMAC-SHA512 (32B) | `SHA256: 08eebe6e030a9478...` | CRC32: `0x56844c8f` (Raw secret NEVER committed) |
| **ST1 Root Key** | ECDSA P-384 | `SHA256: 17efdca4e4f9e710...` | Embedded in `fld.bin` ST1 footer |
| **ST2 TEE Root Key** | ECDSA P-384 | Key Index: `0x9e1b4a06` | CRC32 of public blob; embedded in `fld.bin` |
| **ST2 REE Root Key** | ECDSA P-384 | Key Index: `0x53cdef6f` | CRC32 of public blob; embedded in `fld.bin` |
| **AVB Root Key** | RSA-4096 ($e=65537$) | `SHA256: b56933f07b9032e6...` | Provisioned into `keystorage.bin` |

---

## 3. Candidate Artifact Manifest (12 Images, 38,740,824 Bytes)

Candidate images were output to `work/fresh_candidate_images/` alongside `candidate_manifest.json` and `SHA256SUMS`:

| Image File | LUN | Start Sector | Size (Bytes) | PIT Allocation | SHA-256 Digest | Classification |
| :--- | :---: | :---: | :---: | :---: | :--- | :--- |
| `fld.bin` | 1 | `0x0` | 4,194,304 | 4,194,304 | `c9a37f3015571b133972e4049862f05475c71d99d38e42cc630dc87812cd4a27` | CodeSigner v5 ST1 |
| `sboot.bin` | 0 | `0x14000` | 8,388,608 | 8,388,608 | `7cab4153aaeeb27afb0f88b71ff3bfa9f7dfbc85dc4de8f4e20d48e45d42d01b` | CodeSigner v5 ST2 |
| `up_param.bin` | 0 | `0x1C000` | 3,062,544 | 8,388,608 | `b4fdf755e8752ccfc867a80814a61fd1a4b95278987232c1e0b1a59bc77a4909` | Unsigned / Preserved |
| `keystorage.bin`| 0 | `0x20000` | 524,288 | 524,288 | `cabb345116f588a174353e7e05d8c8100f973f96140068f34e1b688a44ab50b7` | CodeSigner v5 ST2 |
| `harx.bin` | 0 | `0x3C400` | 3,145,728 | 3,145,728 | `4364e69baa870236dbbade5bae0a2f0b6f1afe970537ad3997fb140ddbc4e677` | CodeSigner v5 ST2 |
| `dtp.bin` | 0 | `0x3DC00` | 2,097,152 | 3,145,728 | `4d203c484b2d0a8d9fd28919f7ed874d73c5568281b9b902566ca9c4a97f02b0` | Unsigned Raw Data |
| `uh.bin` | 0 | `0x3F400` | 294,312 | 2,097,152 | `5a99274e27ef59c26a28be64d5df622c03fa8f63208e3858d6ef7c27576a06fa` | CodeSigner v5 ST2 |
| `vbmeta.img` | 0 | `0xFD480` | 10,128 | 65,536 | `f2d72c8f745b4ffb5eed24139ce66a364321e3262ab0036becef1b146bd39211` | ST2 + AVB Top-Level |
| `ldfw.img` | 4 | `0x0` | 8,388,608 | 8,388,608 | `f2bbbb54f24ebc60e1dc4a9e6c978f4d6ca9260433f71a5b02da692c40e9bf96` | CodeSigner v5 ST2 |
| `tzsw.img` | 4 | `0x4000` | 2,097,152 | 2,097,152 | `a12c0022f47da0ed9bba33b06b023e5f08a4f999cde4f7be28cb0f4a1c3f5015` | CodeSigner v5 ST2 |
| `tzar.img` | 4 | `0x5000` | 5,767,952 | 6,291,456 | `97bd1e68f366a9625e846c3d76fea6468de476f37024104861594b799742ba95` | CodeSigner v5 ST2 |
| `ssp.img` | 4 | `0x8000` | 770,048 | 1,048,576 | `0ba2303611a5b1ccd464d8b035f1845437aa593ea5ed2cf1f4fecfdf3dc7f935` | Unsigned Raw Data |

---

## 4. Independent Verification Audit Breakdown (69/69 PASS)

The independent verifier (`tools/verify_candidate_bundle.py`) executed 69 decoupled checks:

```
┌────────────────────────────────────────────────────────────────────────┐
│               INDEPENDENT VERIFICATION AUDIT BREAKDOWN                 │
├────────────────────────────────────────────────────────────────────────┤
│ Check Category             | Checks | Passed | Failed | Status        │
├────────────────────────────┼────────┼────────┼────────┼───────────────┤
│ 1. File Existence          |   12   |   12   |   0    | PASS          │
│ 2. PIT Parsing & Bounds    |    1   |    1   |   0    | PASS          │
│ 3. Partition Capacity      |   12   |   12   |   0    | PASS          │
│ 4. LUN Mapping             |   12   |   12   |   0    | PASS          │
│ 5. Sector Alignment        |   12   |   12   |   0    | PASS          │
│ 6. Crypto ST1 (bl1 / KEY2) |    3   |    3   |   0    | PASS          │
│ 7. Crypto ST2 (Composite)  |    9   |    9   |   0    | PASS          │
│ 8. Crypto ST2 (Monolithic) |    3   |    3   |   0    | PASS          │
│ 9. Crypto AVB (RSA-4096)   |    1   |    1   |   0    | PASS          │
│ 10. Unsigned Classification|    3   |    3   |   0    | PASS          │
│ 11. Version Consistency    |    1   |    1   |   0    | PASS          │
├────────────────────────────┼────────┼────────┼────────┼───────────────┤
│ TOTAL AUDIT CHECKS         |   69   |   69   |   0    | COMPLETE PASS │
└────────────────────────────────────────────────────────────────────────┘
```

### Detailed Cryptographic Validations
- **ST1 HMAC Verification**:
  `HMAC-SHA512(fresh_KEY2, st1_pub[:136])[:32]` exactly equals `fld.bin` footer HMAC: `6b582229c34937e8c078aeef09774640bb8e08d64115d7f1d44c9b83b38c6411`.
- **ST1 ECDSA Signature**:
  Verified `bl1.bin` ECDSA P-384 signature using `st1_pub` extracted from `fld.bin`.
- **ST2 Composite Parts**:
  - `sboot.bin`: `epbl` (TEE), `bl2` (REE), `dpm` (TEE), `lk` (REE), `el3` (TEE) all pass ECDSA P-384 verification.
  - `ldfw.img`: `ldfw` segment (`0x0..0x138000`) passes TEE signature verification.
  - `tzsw.img`: `tzsw` segment (`0x0..0x180000`) passes TEE signature verification.
  - `harx.bin`: `harx` segment (`0x0..0x200000`) passes REE signature verification.
  - `keystorage.bin`: `keystorage` segment (`0x0..0x4000`) passes TEE signature verification.
- **ST2 Monolithic Images**:
  - `tzar.img`, `uh.bin`, `vbmeta.img` pass REE signature verification.
- **AVB Top-Level**:
  - `vbmeta.img` passes RSA-4096 PKCS#1 v1.5 verification against `avb.pubkey`.
- **Unsigned Data Classifications**:
  - `dtp.bin` and `ssp.img` confirmed pure raw data (no `SignerVer03` or `AVB` structures).
  - `up_param.bin` confirmed preserved un-resigned partition data (does not carry custom research key signatures).
- **Partition Geometry**:
  - All 12 images fit within the byte capacities specified by `device.pit`.

---

## 5. Negative Test Suite Results (10/10 PASS)

The test suite in `tools/test_fresh_pipeline.py` verifies both positive baseline health and negative failure handling under simulated fault injection:

| # | Test Case | Simulated Fault Condition | Expected Check Failure | Result |
|:---:|:---|:---|:---|:---:|
| 1 | `test_fresh_key_generation` | Keyset generation security & permissions | None (assert 0600/0700 & no leaks) | **PASS** |
| 2 | `test_baseline_candidate_passes_verification` | Unmodified candidate bundle | None (assert overall PASS) | **PASS** |
| 3 | `test_negative_tampered_fld_payload` | Flipped bit in `bl1.bin` payload | `CryptoST1::st1_ecdsa_signature` | **PASS** |
| 4 | `test_negative_st1_hmac_mismatch` | Wrong KEY2 HMAC secret passed | `CryptoST1::key2_hmac_match` | **PASS** |
| 5 | `test_negative_tampered_sboot_part` | Flipped bit in `sboot.bin` LK segment | `CryptoST2::sboot.bin::lk` | **PASS** |
| 6 | `test_negative_truncated_image` | Truncated `tzsw.img` (64 KB) | `CryptoST2::tzsw.img::tzsw` | **PASS** |
| 7 | `test_negative_partition_size_violation` | `fld.bin` appended with extra 4 KB | `PartitionCapacity::fld.bin` | **PASS** |
| 8 | `test_negative_unsigned_classification_tampered` | Faked `SignerVer03` marker in `dtp.bin` | `UnsignedClassification::dtp.bin` | **PASS** |
| 9 | `test_negative_avb_signature_tampered` | Corrupted RSA signature in `vbmeta.img` | `CryptoAVB::vbmeta_rsa_signature` | **PASS** |
| 10 | `test_negative_missing_image` | Deleted required image (`uh.bin`) | `FileExistence::uh.bin` | **PASS** |

---

## 6. Strict Operational Boundaries & Non-Equivalence Notice

> [!IMPORTANT]
> **RESEARCH ARTIFACT ONLY — HARDWARE PROVISIONING STRICTLY PROHIBITED**
> 
> 1. **Zero Hardware Interaction**: This pipeline operated strictly offline. No USB communication, no Download Mode interaction, no DRAM staging, and no SMC calls were executed.
> 2. **Verification $\neq$ Provisioning Readiness**: Passing 69/69 offline checks verifies cryptographic and structural conformity against Samsung's CodeSigner v5 specification. It does **not** prove that physical silicon will boot this firmware or that eFuse write selectors will succeed.
> 3. **Device Status**: The physical device remains untouched in its unfused, stock DZE3 state in Download Mode. Fusing is strictly prohibited.
