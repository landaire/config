# dzdb's history backfill (github:landaire/dzdb, private; see
# docs/operations.md there), under /var/lib/dzdb-history in a slice capped at
# half the threads.
{
  config,
  ...
}:
let
  binaryNinjaZip = "binaryninja_linux_6.0.10905_commercial.zip";
in
{
  services.dzdb-history = {
    enable = true;

    steam.tokensFile = config.age.secrets.dzdb-steam-tokens.path;

    # Uploads snapshots and blobs to the bucket prod imports from.
    s3.credentialsFile = config.age.secrets.dzdb-history-s3.path;
    upload = true;

    # The Commercial zip, added to junction's store by hand (README, "dzdb on
    # junction"); Nix never downloads it.
    binaryNinja = {
      enable = true;
      zip = {
        name = binaryNinjaZip;
        hash = "sha256-MgNtcI8h4dIAMM9B8n6EgiqIuYKksjcFkbpqMzi05ZE=";
      };
      licenseFile = config.age.secrets.dzdb-binaryninja-license.path;
    };
  };

  # The package and the zip it unpacks (requireFile marks it unfree).
  allowedUnfreePackageNames = [
    "binaryninja-headless"
    binaryNinjaZip
  ];

  age.secrets.dzdb-history-s3.file = ../../secrets/dzdb-history-s3.age;
  age.secrets.dzdb-steam-tokens.file = ../../secrets/dzdb-steam-tokens.age;
  age.secrets.dzdb-binaryninja-license.file = ../../secrets/dzdb-binaryninja-license.age;
}
