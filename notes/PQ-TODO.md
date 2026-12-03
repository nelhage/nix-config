# Post-quantum migration TODO

Audit date: 2026-12-03. Pinned versions at audit time: nixpkgs OpenSSH 10.6p1,
OpenSSL 3.5.9, age 1.3.2, sops 3.13.3, Syncthing 2.1.7, Tailscale 1.104.6.

Priorities follow the threat model:

- **P0, harvest-now-decrypt-later (HNDL).** Anything encrypted with classical
  key agreement that an attacker can record today. This repo is **public**, so
  every `secrets/*.age` file (X25519, via SSH ed25519 recipients) was already
  harvestable, including every old version in git history.
- **P1, key exchange on the wire.** Recorded traffic is HNDL-exposed. Mostly
  done already; what remains is removing classical fallbacks.
- **P2, signatures/authentication.** These only matter once a quantum computer
  exists, and they can't be attacked retroactively. Migrate in an orderly way.

## P0: Secrets (agenix)

### Background

age can't encrypt to post-quantum SSH keys, and nothing else can either:
`ssh-mldsa44-ed25519` is a *signature* key, and there's no ML-DSA analogue of
the ed25519→X25519 conversion that age's `ssh-ed25519` recipients rely on. So
whichever tool we pick, each machine needs a separate **KEM identity** for
secrets, no longer derived from its SSH key.

age itself does support PQ: `age-keygen -pq` produces hybrid ML-KEM-768 +
X25519 identities (`AGE-SECRET-KEY-PQ-1…` / `age1pq1…`, ~2000-char
recipients). Verified in this repo: the pinned age 1.3.2 round-trips a PQ
recipient, and the pinned agenix passes `publicKeys` straight through to
`age --recipient` and accepts arbitrary `age.identityPaths`.

**Constraint:** age refuses to mix PQ and classical recipients in one file
("can't mix post-quantum and classic recipients"). So each file flips all at
once, and **every** recipient needs a PQ identity before any file is re-keyed.

### Options

1. **Recommended: stay on agenix, switch to native age PQ identities.**
   Smallest change. We already have agenix wiring for NixOS, nix-darwin and
   home-manager (`modules/agenix.nix`). The work is: generate a PQ identity per
   machine, point `age.identityPaths` at it (NixOS and home-manager), replace
   the `ssh-ed25519` entries in `secrets/secrets.nix` with `age1pq1…`
   recipients, and `agenix -r`. Cost: one more private key per machine to
   provision and back up. hw4's identity is no longer created for free when the
   SSH host key is generated, so a reinstall (disko) needs a step to restore it.
2. **sops-nix with age PQ recipients.** Verified that the pinned sops 3.13.3
   encrypts and decrypts to an `age1pq1…` recipient. Advantages: a GCP KMS key
   group as a second, symmetric (AES-256, so quantum-safe) unlock path, which is
   handy for disaster recovery; templating; many secrets per file. Cost: a full
   migration of modules and the home-manager/darwin wiring, for no PQ benefit
   over option 1.
3. **Move ciphertexts out of the public repo** (a private `secrets` flake
   input, or fetching from GCP Secret Manager at activation). This combines with
   1 or 2. It removes the "anyone can harvest our ciphertexts" exposure that
   makes this P0. Cost: bootstrap complexity, and Secret Manager needs a GCP
   credential to fetch the GCP credentials.
4. **systemd-creds (TPM2 / host key, AES-256-GCM).** PQ-safe because it's
   symmetric, but NixOS-only and must be encrypted on the target. Doesn't cover
   the darwin/home-manager uses. Not a full replacement.

### Migration steps (assuming option 1)

- [x] Generate PQ identities with `age-keygen -pq` (done 2026-12-03, age 1.3.2):
  - [x] hw4 system: `/var/lib/agenix/identity.key` (root 0400, dir 0700).
  - [x] nelhage@hw4: `~/.config/age/identity.key` (0600).
  - [x] nelhage@quintique: `~/.config/age/identity.key`.
- [x] Back up every identity offline (done 2026-12-03).
- [ ] Document the restore step for disko reinstalls of hw4: nothing
      regenerates `/var/lib/agenix/identity.key`, and the system's secrets
      won't decrypt until it's restored.
- [x] Add an `ageKeys` attrset to `constants.nix` with the `age1pq1…`
      recipients, and update the `constants.nix` header comment.
- [x] Flag-day cutover (2026-12-03), with no SSH-key fallback:
  - [x] Set `age.identityPaths` in `modules/agenix.nix` to only the PQ
        identities: `/var/lib/agenix/identity.key` (NixOS) and
        `~/.config/age/identity.key` (home-manager).
  - [x] Point `secrets/secrets.nix` at `ageKeys`.
  - [x] `agenix -r`. All 7 files now have exactly 3 `mlkem768x25519` stanzas.
        Plaintext hashes are unchanged, both hw4 PQ identities decrypt
        everything, and the old ssh-ed25519 key is rejected.
- [x] Deploy hw4 (2026-12-03). All 4 system secrets (`/run/agenix`) and all
      4 user secrets (`/run/user/1000/agenix`) decrypted with the PQ
      identities. Their contents hash identically to before the switch, and
      no units failed.
- [x] Deploy quintique and confirm `~/Library/Caches/agenix/agenix/gcp-service.json`
      decrypts and local Caddy still gets certificates.

### Private secrets repo (option 3)

- [x] Export the history of `secrets/` (21 commits) to the private
      `nelhage/nixos-secrets` repo (checkout: `~/code/nixos-secrets` on hw4).
      Move the recipients from `constants.nix` `ageKeys` to `keys.nix` there.
- [x] Consume it as a non-flake input (`inputs.secrets`, `git+ssh`). Modules
      reference `"${inputs.secrets}/<name>.age"`. home-manager now gets `inputs`
      via `extraSpecialArgs`.
- [x] CI evaluates against empty stand-ins:
      `--override-input secrets path:./ci/secrets-stub`. Add an empty file there
      when adding a secret.
- [x] Deploy hw4 and quintique from the new layout (2026-12-03). On hw4, all
      8 secrets decrypted from the private repo's files with contents unchanged,
      and no units failed.
- Note: `sudo nixos-rebuild` / `sudo darwin-rebuild` evaluate as root, and root
  has no GitHub key. That works as long as the locked secrets source is already
  in the Nix store, e.g. after `nix flake update secrets` or any `nix eval` /
  `nix build` of a machine config as nelhage. On a fresh checkout, run one of
  those as nelhage before the sudo rebuild.

### Secret inventory: rotate each

Re-encrypting isn't enough. The old X25519 ciphertexts are permanently public
in git history, so the **plaintext credential must be changed at its source**.
Rotate after the PQ re-key, so the new value never exists under a classical
recipient. After that, revoke the old value.

- [ ] **`hw4-gcloud.json.age`** (first added 2025-01-22): GCP credential for
      project `livegrep`.
  - Used by: `host/hw4/home-nelhage.nix` (`gcloud.json`, user gcloud on hw4);
    `modules/nelhage-services/default.nix` (`crossme-backup-gcloud.json`,
    root, the crossme-backup timer).
  - Rotate: create a new key/credential, re-encrypt, deploy, **delete the old
    key** in IAM.
  - Consider splitting the backup's GCS-write credential into its own narrowly
    scoped service account.
- [ ] **`gcp-service.json.age`** (2024-11-03): GCP service-account JSON (Cloud
      DNS).
  - Used by: `modules/nelhage-services/default.nix` (ACME DNS-01 via lego,
    owner `acme`; also referenced by literal path
    `/run/agenix/gcp-service.json` in `acmeEnvironment`);
    `home-manager/local-caddy.nix` (Caddy DNS-01 on laptops).
  - Rotate: create a new SA key, re-encrypt, deploy hw4 and laptops, run an
    ACME renewal and a Caddy cert issuance to verify, **delete the old SA
    key**.
- [ ] **`hw4-aws-credentials.age`** (2025-05-31): AWS access key.
  - Used by: `host/hw4/home-nelhage.nix` → `home-manager/aws.nix`.
  - Rotate: create a new access key, re-encrypt, deploy, deactivate and then
    delete the old key.
- [ ] **`nelhage-services.age`** (2024-11-03): YAML with credentials for the
      compose services (livegrep / taktician / crossme).
  - Used by: `modules/nelhage-services/default.nix` → `config-package.nix`
    (`docker-compose.credentials.yaml` for the docker-compose stack).
  - Rotate: decrypt and list every credential inside, rotate each at its
    provider, re-encrypt, `docker compose up -d`.
- [ ] **`garmin.password.age`** (2025-01-27): Garmin Connect password.
  - Used by: `home-manager/garmindb.nix` (via `home-manager/nelhage.com.nix`,
    so hw4).
  - Rotate: change the password at Garmin, re-encrypt, verify that garmindb
    sync works.
- [ ] **`oauth2-proxy.env.age`** (2026-06-04): Google OAuth client secret +
      cookie secret.
  - Used by: `modules/oauth2-proxy.nix` (`keyFile`).
  - Rotate:
    - [ ] Add a new client secret in the Google Cloud console and disable the
          old one.
    - [ ] Generate a new `OAUTH2_PROXY_COOKIE_SECRET` (this logs everyone out,
          which is fine).
    - [ ] Re-encrypt, deploy, test lab.nelhage.com login.
- [ ] **`workflowy.env.age`** (2026-11-06): Workflowy API token.
  - Used by: `home-manager/syncflowy.nix` (hw4).
  - Rotate: revoke and re-issue the token, re-encrypt, check the syncflowy
    unit.

- [ ] After all rotations: consider whether to scrub history. It won't help
      against anyone who has already cloned the repo; rotation is the real fix.

## P1: Key exchange (HNDL on the wire)

- [x] **hw4 sshd KEX:** OpenSSH 10.6 already prefers `mlkem768x25519-sha256`,
      then `sntrup761x25519-sha512`.
- [ ] **hw4 sshd: drop classical KEX fallbacks.** Once all clients are
      confirmed PQ-capable, set
      `services.openssh.settings.KexAlgorithms = [ "mlkem768x25519-sha256" "sntrup761x25519-sha512" ];`
      in `modules/nelhage.com.nix`. Today `curve25519-sha256` and
      `diffie-hellman-group-exchange-sha256` are still accepted.
  - [ ] Check each client: quintique (which `ssh` is on PATH,
        Apple's or nix's?), the pixel-ten SSH client, and anything
        else that SSHes in (gitolite users, `ssh-ng://nelhage.com` in
        `bin/update-uv-hashes`, `bin/rsync-config`).
  - [ ] Also check mosh: its session key is bootstrapped over SSH, so it
        inherits SSH's KEX.
- [ ] **Client side: refuse classical KEX.** Add `KexAlgorithms` to
      `home-manager/dotfiles/ssh/config`, starting with `Host hw4 …` and
      `github.com` (GitHub supports `mlkem768x25519-sha256`). OpenSSH ≥10.1
      warns on non-PQ KEX; look for those warnings first.
- [x] **nginx on hw4:** `recommendedTlsSettings` already sends
      `ssl_conf_command Groups "X25519MLKEM768:X25519:P-256:P-384"` (OpenSSL
      3.5). Keep the classical groups for old browsers.
  - [ ] Add a check to `pkgs/healthcheck` that a TLS handshake to
        nelhage.com / livegrep.com / crossme.app negotiates `X25519MLKEM768`,
        so a future nginx/OpenSSL regression is caught.
- [ ] **Caddy on laptops** (`home-manager/local-caddy.nix`): Go ≥1.24 enables
      `X25519MLKEM768` by default. Verify with
      `openssl s_client -groups X25519MLKEM768` against one site.
- [ ] **Syncthing** (hw4 ↔ quintique). Syncthing traffic runs over
      its own TLS (over Tailscale for quintique→hw4). Verify which group it
      negotiates. Syncthing may pin `CurvePreferences`, which would disable
      Go's ML-KEM default; if so, track upstream.
- [ ] **Tailscale** (WireGuard/Noise, Curve25519) isn't PQ. Upstream-only:
      track Tailscale's plans. Until then, don't rely on Tailscale alone for
      confidentiality of HNDL-sensitive traffic. The Syncthing GUI on
      `hw4Tailscale:8384` is plain HTTP over Tailscale.

## P2: Signatures / authentication

- [x] **hw4 SSH host key:** the NixOS default `hostKeys` already includes
      `mldsa44-ed25519` (`/etc/ssh/ssh_host_mldsa44_ed25519_key`).
  - [ ] Record its public key in `constants.nix` and pin it in clients'
        known_hosts (e.g. `programs.ssh.knownHosts` / a managed
        `known_hosts`), so clients actually use the PQ host key, not ed25519.
  - [ ] Later, remove the `rsa` and `ed25519` host keys from `hostKeys` once
        all clients accept `ssh-mldsa44-ed25519`.
- [ ] **User SSH keys:** generate `ssh-keygen -t mldsa44-ed25519` keys for
      quintique, hw4 and pixel-ten. Add them to
      `constants.nix` `sshKeys` alongside the ed25519 keys. Then remove the
      ed25519 ones from:
  - `modules/nelhage.com.nix` (root + nelhage `authorizedKeys`)
  - **gitolite** `adminPubkey` in `modules/nelhage.com.nix`, which is
    `elemAt … 0` (now nelhage@pixel-ten; only read on first gitolite setup). Also any per-user keys in the
    gitolite-admin repo on hw4 (`/data/git`).
  - GitHub account SSH keys (check whether GitHub accepts the type yet).
  - Note: OpenSSH 10.4's experimental `…@openssh.com` keys are incompatible
    with 10.6. Don't generate keys with an older ssh.
  - Note: Apple's ssh/ssh-agent may not support the new type. You may need nix's
    `openssh` as the client and agent on darwin.
- [ ] **TLS certificates** (`security.acme`, default `keyType = "ec256"`;
      Caddy laptop certs): public CAs don't issue ML-DSA certs yet. Track
      Let's Encrypt; no action now.
- [ ] **Syncthing device IDs** in `constants.nix` are hashes of the devices'
      (classical) TLS certs. PQ certs would mean new device IDs everywhere.
      Upstream-only; track.
- [ ] **Third-party auth** (only things we configure, all upstream):
      Google OAuth/OIDC tokens (oauth2-proxy), Fly OIDC
      (`CROSSME_PREVIEW_LOGIN_ISSUER` in the docker-compose file), GCP
      service-account JWTs (RSA). Nothing to do but track.
- [ ] **Nix store signatures:** cache.nixos.org and any substituters use
      ed25519. Upstream; track.
- [ ] **Git commit signing:** `git sign` alias in
      `home-manager/dotfiles/gitconfig` uses `-S` with no signing format
      configured. If used, move to SSH signing with the PQ key (`gpg.format = ssh`)
      once GitHub verifies that key type.

## Not affected (symmetric or no crypto)

- AWS SigV4 (HMAC-SHA256), the oauth2-proxy cookie encryption (AES), and
  Obsidian/Atuin client-side encryption (symmetric; Atuin sync is disabled in
  config anyway). Grover's algorithm only halves the effective strength.
- livegrep's internal gRPC and nginx container: plaintext inside the docker
  network, behind hw4's nginx TLS.
