let
  constants = import ../constants.nix;
  # Post-quantum age recipients. age refuses to mix these with classical
  # (ssh-ed25519, X25519) recipients in one file.
  keys = constants.ageKeys;
  me = [
    keys."nelhage@quintique"
    keys."nelhage@hw4"
  ];
  nelhage_com = [ keys.hw4 ];
in
{
  "hw4-gcloud.json.age".publicKeys = nelhage_com ++ me;
  "hw4-aws-credentials.age".publicKeys = nelhage_com ++ me;
  "nelhage-services.age".publicKeys = nelhage_com ++ me;
  "gcp-service.json.age".publicKeys = nelhage_com ++ me;
  "garmin.password.age".publicKeys = nelhage_com ++ me;
  "oauth2-proxy.env.age".publicKeys = nelhage_com ++ me;
  "workflowy.env.age".publicKeys = nelhage_com ++ me;
}
