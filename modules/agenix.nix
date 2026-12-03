{ inputs, config, ... }:
{
  imports = [ inputs.agenix.nixosModules.default ];

  # Secrets are encrypted to post-quantum age identities (`age-keygen -pq`), not
  # to SSH keys: age can't encrypt to post-quantum SSH keys. The secrets and the
  # matching public keys (keys.nix) live in the private `inputs.secrets` repo.
  # Nothing creates these identity files; they must be restored from backup
  # when (re)installing a machine.
  age.identityPaths = [ "/var/lib/agenix/identity.key" ];

  home-manager = {
    sharedModules = [
      inputs.agenix.homeManagerModules.default
      (
        let
          users = config.users.users;
        in
        { config, pkgs, ... }:
        let
          uid = users.${config.home.username}.uid;
          # /run/user/$uid is the Linux XDG_RUNTIME_DIR tmpfs; it doesn't exist
          # on macOS (and can't be created by an unprivileged user), so fall back
          # to a stable, user-writable path there.
          runDir =
            if pkgs.stdenv.hostPlatform.isDarwin then
              "${config.home.homeDirectory}/Library/Caches/agenix"
            else
              "/run/user/${builtins.toString uid}";
        in
        {
          age.identityPaths = [ "${config.home.homeDirectory}/.config/age/identity.key" ];
          age.secretsDir = "${runDir}/agenix";
          age.secretsMountPoint = "${runDir}/agenix.d";
        }
      )
    ];
  };
}
