{ constants, inputs, ... }:
{
  home-manager = {
    extraSpecialArgs = { inherit constants inputs; };
    users.nelhage =
      { ... }:
      {
        imports = [
          ../home-manager/home.nix
          ../home-manager/laptop.nix
          ../home-manager/darwin.nix
        ];
      };
    useGlobalPkgs = true;
    useUserPackages = true;

    backupFileExtension = "hm-backup";
  };
}
