# Repository Security & Hygiene Review

**Repository:** `m356b-key2-research`  
**Audited commit:** `d905076` (`Initial import: M356B/s5e8835 Secure Boot KEY2 research`)  
**Scope:** Git history audit, secret/firmware exposure check, `tools/make_fuse_payload.py` hardening, `docs/KEY2_FUSE_ANALYSIS.md` contradiction resolution, and repository hygiene review. No USB sessions, hardware access, flashing, OTP calls, or fuse operations were performed.

---

## 1. Git History & Tracked-File Audit

### History & Object Inspection
* `git rev-list --all --count`: **1** commit (`d905076` on `master` / `origin/master`).
* `git count-objects -vH`: **61** objects (`300.00 KiB`), **0** packs, **0** garbage/unreachable objects (`git fsck --no-progress` clean).
* `git status --ignored -s`: only `tools/__pycache__/` ignored; working tree clean prior to remediation.

### Sensitive Material Check
All 55 tracked files and all Git history objects were inspected for:

| category | tracked files | git history (`d905076`) | status |
|---|---|---|---|
| `hmac.bin` | none | none | clean |
| Private PEM keys (`*.pem`, `BEGIN .* PRIVATE KEY`) | none | none | clean |
| Private signing material (`keys/`, `port/keys/`) | none | none | clean |
| `payload_fuse.S` | none | none | clean |
| Generated fuse binaries (`payload_fuse.bin`, `payload_*.bin`) | none | none | clean |
| Firmware packages & signed images (`*.tar.md5`, `*.pit`, `*.img`, `*.lz4`, `sboot.bin`, `up_param.bin`) | none | none | clean |

* One 64-hex-character string in `docs/M356B_probe.md` (`5e55e524...`) is the public SHA-256 digest of stock `sboot.bin`, not key material.
* `docs/KEY2_FUSE_ANALYSIS.md` (§19.3) already redacts key/CRC values (`<KEY2_BYTES_REDACTED>`, `<CRC32_REDACTED>`).
* **Incident determination:** No production or operator key material was committed to the repository. No history rewrite or key-rotation incident response is required for this repository.

> **Important:** A private repository does **not** eliminate secret-exposure risks. Collaborator access, local clones, forks, backups, CI logs, or a future visibility change can expose anything ever committed. Secrets and generated `payload_fuse.*` artifacts must remain untracked.

---

## 2. Tooling & Secret-Handling Remediation (`tools/make_fuse_payload.py`)

### Issues Identified
1. **Plaintext secret output:** `make_fuse_payload.py` previously printed `key   {key.hex()}` to stdout, risking exposure in terminal logs or CI output.
2. **Permissive output permissions:** `payload_fuse.S` was written with default umask (`0644`/`0664`), leaving embedded key bytes world-readable on multi-user systems.
3. **Hardcoded relative path & import-time execution:** `open("port/keys/hmac.bin", "rb")` ran at module import time with `assert len(key) == 32` (strippable with `python -O`).

### Fixes Applied
* Refactored `tools/make_fuse_payload.py` into `load_key()`, `render_fuse_assembly()`, `write_secure_file()`, and CLI `main()` (`--key` / `$KEY2_HMAC_PATH`, `--out`).
* Removed plaintext key printing; only `crc32` and output path are printed.
* Enforced `0o600` permissions on `payload_fuse.S` via `os.open(..., 0o600)` and `os.chmod(..., 0o600)`.
* Replaced `assert` with explicit `ValueError` validation for the 32-byte key length.
* Added 5 synthetic regression tests in `tools/test_make_fuse_payload.py` (using a synthetic 32-byte test vector; verifies length checks, CRC/SMC assembly rendering, `0600` permissions, and zero key-hex leakage to stdout/stderr).

---

## 3. Documentation Contradictions Resolved (`docs/KEY2_FUSE_ANALYSIS.md`)

Historical research notes were preserved and annotated rather than deleted:

1. **Fuse-vs-flash ordering (§1 & §2 vs §16 & §19.4):**
   * **Earlier note (§1, §2 step 4):** stated `"flash first, then fuse, then reset"`.
   * **Superseding conclusion (§19.4, supported by §16):** within a single session, **validate bundle → fuse KEY2 (`0x16`/`0x17`) → flash re-signed BL (only on fuse success) → reset**.
   * **Supporting evidence:**
     * Reference loader `refs-gabriel/loader/payload.c` (`flash_all`) validates the entire bundle first, invokes `fuse_key2()` before `FLASH BEGIN`, aborts immediately if `fuse_key2()` returns non-zero (leaving stock BL intact), and only writes the re-signed BL and PIT via `blk_bwrite` on fuse success.
     * Failure-mode asymmetry: flashing before fusing bricks the device on any OTP failure or early reset (stock KEY2 rejects the new ST1 key, removing Download Mode); fusing first after bundle validation preserves bootability on OTP failure while requiring the same-session flash to complete before reset.
2. **MMU-on PTE patching (§17 vs §18):**
   * **Earlier hypothesis (§17):** proposed patching `TTBR0_EL1` page tables to run an MMU-on loader.
   * **Superseding conclusion (§18):** EL1's L1 table is effectively empty when `dlexec` drops from EL2/EL3 to EL1, making PTE patching a dead end and establishing MMU-off EL1 execution (`0xe0001000`) as the final path.

---

## 4. Repository Hygiene Review

| area | finding & status |
|---|---|
| `.gitignore` coverage | Added `port/keys/`, `*.key`, `*.p12`, `*.pfx`, `.env`, and `*.log` alongside existing `keys/`, `*.pem`, `hmac.bin`, `pins.env`, `payload_fuse.S`, `payload_fuse.bin`, firmware images, and `payload_*.bin`. |
| Generated-file handling | `tools/build_payloads.sh` outputs `tools/payloads/*.bin` (ignored by `payload_*.bin`); `make_fuse_payload.py` writes `payload_fuse.S` (ignored, mode `0600`). |
| Secret permissions | `make_fuse_payload.py` now enforces `0600` on `payload_fuse.S`. |
| GitHub Actions logs & artifacts | No `.github/workflows/` directory exists in the repository. Any future CI workflow must never run `make_fuse_payload.py` with real keys or upload fuse artifacts/logs. |
| Hardcoded local paths | `tools/watch_and_run.py` contains `HERE = "/home/kali/Desktop/samsung_m35/work"` (operator convenience script; noted as non-portable, contains no secrets). |
| `README.md` accuracy | Updated to document `make_fuse_payload.py` flags/`0600`/no-key-print behavior, both test suites (29 transport + 5 synthetic fuse-generator tests), and the §19.4 fuse-order summary. |
| Evidence separation | `README.md` table and `docs/` (`M356B_probe.md`, `M35_DECOMPRESSOR_IDENTIFICATION.md`, `M35_V3_FINAL_SEMANTICS.md`, `TEST_RECORD_DLEXEC.md`, `KEY2_FUSE_ANALYSIS.md`) separate hardware-verified primitives from static disassembly, emulated `model_odin_state.py` behavior, and unexecuted fuse steps. |
