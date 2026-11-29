# Pin omp ahead of nixpkgs. The nixpkgs recipe is reused unchanged; only the
# source and fixed-output hashes move. Remove once nixpkgs-unstable reaches
# this version.
final: prev:
let
  version = "19.4.0";
in
{
  omp =
    prev.lib.warnIfNot (prev.lib.versionOlder prev.omp.version version)
      "overlays/omp.nix: nixpkgs omp ${prev.omp.version} is not older than ${version}; remove the overlay"
      (
        prev.omp.overrideAttrs (
          finalAttrs: old: {
            inherit version;

            src = final.fetchFromGitHub {
              owner = "can1357";
              repo = "oh-my-pi";
              tag = "v${finalAttrs.version}";
              hash = "sha256-vzQog5Z5s9HjeGSumhxQkq363bowagyXDq7ztUB8eR0=";
            };

            cargoDeps = final.rustPlatform.fetchCargoVendor {
              inherit (finalAttrs) src;
              hash = "sha256-NtIxxnixHUzuFbym3QcNgLkUxXbh38umuWSiKDrSVRY=";
            };

            node_modules = old.node_modules.overrideAttrs {
              outputHash = "sha256-y2ttsxXoukuOLVgwbepFPIsq4Y1HoRGi6M5Ha9nxUtU=";
            };

            # .cargo/config.toml sets profile trim-paths, which the stable
            # cargo in nixpkgs gates behind -Ztrim-paths.
            env = old.env // {
              CARGO_UNSTABLE_TRIM_PATHS = "true";
            };
          }
        )
      );
}
