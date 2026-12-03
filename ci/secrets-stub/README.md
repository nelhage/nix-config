Empty stand-ins for the files in the private `nelhage/nixos-secrets` repo
(`inputs.secrets`), so CI can evaluate machine configurations without access to
it:

    nix flake check --override-input secrets path:./ci/secrets-stub

agenix only references these files at evaluation time and decrypts them on the
machine, so their contents don't matter, but every name a module references must
exist here. Add an empty file when adding a secret.
