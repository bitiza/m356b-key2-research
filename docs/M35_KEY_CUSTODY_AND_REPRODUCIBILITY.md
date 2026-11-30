# M35 Key Custody, Reproducibility & Artifact Handling Protocol

**Platform**: Samsung Galaxy M35 5G (`SM-M356B`), Exynos 1380 (`s5e8835`)  
**Scope**: Cryptographic key management, build determinism, artifact lifecycle, and operational boundaries.

---

## 1. Key Custody & Security Policy

### 1.1 Key Generation and Location
1. **Isolated Storage**: All private key material (`st1.pem`, `st2t.pem`, `st2r.pem`, `avb.pem`) and the secret HMAC key (`hmac.bin`) reside strictly **outside the repository directory tree**.
   - Active research keys directory: `work/fresh_keys/`
   - Git repository: `repo/m356b-key2-research/`
2. **Filesystem Permissions**: Key files must have strict POSIX access controls:
   - Key directories: `0700` (`drwx------`, owner read/write/execute only).
   - Key files (`.pem`, `.bin`): `0600` (`-rw-------`, owner read/write only).
3. **Repository Exclusion Enforcement**:
   - The repository `.gitignore` explicitly blocks all private key files and secrets (`*.pem`, `*.key`, `hmac.bin`, `keys/`, `port/keys/`, `fresh_keys/`).
   - Automated git pre-commit/status audits reject any tracked key file.
4. **Redaction & Telemetry Hygiene**:
   - Private key bytes and HMAC secrets must **never** be logged to stdout, included in commit messages, or recorded in markdown reports.
   - External audit documents reference only cryptographic fingerprints (truncated SHA-256 digests of public keys and CRC32 key indices).

### 1.2 Air-Gap & Production Custody Recommendations
For any real hardware provisioning operation (if authorized):
- The keyset must be generated on a physically air-gapped host.
- The HMAC key (`hmac.bin`) represents the hardware root-of-trust anchor once KEY2 is fused. If lost, no future bootloader can ever be signed for that silicon. If leaked, any party can sign code that Boot ROM executes.
- Physical backup of the 32-byte KEY2 secret on encrypted, redundant offline storage is mandatory prior to any physical deployment.

---

## 2. Reproducibility & Build Determinism

### 2.1 ECDSA Non-Determinism (RFC 6979 vs Randomized Nonce)
1. **The Random Nonce Factor**:
   Standard ECDSA signing requires a per-message secret scalar $k$. The Python `cryptography` library utilizes a cryptographically secure random number generator to sample $k \in [1, n-1]$ for each signature operation.
2. **Implication for Image Hashes**:
   - Re-running the signing tool (`resign_bundle.py`) with the **exact same private keys** and the **exact same stock binaries** produces byte-different signatures $(r, s)$ for every signed partition (`bl1`, `epbl`, `bl2`, `dpm`, `lk`, `el3`, `ldfw`, `tzsw`, `tzar`, `harx`, `keystorage`, `uh`, `vbmeta`).
   - Consequently, output binary SHA-256 hashes will differ across repeated runs.
   - However, **all generated signatures remain 100% mathematically valid** against the same public key.
3. **Deterministic ECDSA (RFC 6979)**:
   Deterministic signatures derive $k = \text{HMAC}(d, H(m))$. While CodeSigner v5 accepts RFC 6979 signatures, standard OpenSSL/cryptography Python bindings use randomized nonces by default for side-channel defense.

### 2.2 Manifest Binding
Each signing execution generates a unique `candidate_manifest.json` and `SHA256SUMS` binding the exact binary outputs of that specific run to their public key fingerprints and build timestamp.

---

## 3. Artifact Handling & Non-Equivalence Notice

### 3.1 Candidate Image Set Handling
- Candidate signed images are stored in `work/fresh_candidate_images/` outside git.
- Binary blobs must never be committed to git to prevent repository bloat and potential leakage of proprietary firmware blobs.
- Verification reports (`candidate_verification_report.json`) capture the full audit state and can be archived alongside build manifests.

### 3.2 Formal Non-Equivalence Notice
> [!IMPORTANT]
> **OFFLINE VERIFICATION DOES NOT CONSTITUTE HARDWARE BOOT ACCEPTANCE**
> 
> Successful offline verification by `verify_candidate_bundle.py` mathematically proves that:
> 1. Signature footers conform to the Samsung CodeSigner v5 structural specification.
> 2. The ST1 HMAC matches the provided 32-byte KEY2 secret.
> 3. All ST2 signatures verify against the public keys embedded in `fld.bin`.
> 4. Binary boundaries fit within the partition geometry defined by `device.pit`.
> 
> **It does NOT prove that:**
> 1. Exynos 1380 silicon will boot the resulting image set without encountering undisclosed hardware checks or anti-rollback enforcement.
> 2. Physical eFuse controller write operations (`0x16`/`0x17`) will succeed cleanly without faulting.
> 3. EL3 write-buffer dereferencing is safe.
> 4. The device is authorized or ready for hardware flashing.
