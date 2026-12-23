{
  inputs = {
    # The deployment uses the enclosing Git source so this relative input keeps
    # the shared host configuration while maintaining a separate lock graph.
    base.url = "path:../..";

    # Private input kept out of the shared workstation and server lock graph.
    # Do not follow the base nixpkgs pin. Poseidon's pin selects the CUDA
    # llama-cpp build served by cache.nixos-cuda.org.
    poseidon.url = "github:landaire/poseidon";

    # Private, like Poseidon. lume-relay builds with the host's nixpkgs.
    lume.url = "github:landaire/lume";
    lume.inputs.nixpkgs.follows = "base/nixpkgs";

    # Private, like Poseidon. dzdb builds its packages with its own pins.
    dzdb.url = "github:landaire/dzdb/next";
  };

  outputs =
    {
      base,
      poseidon,
      lume,
      dzdb,
      ...
    }:
    {
      nixosConfigurations.junction = base.nixosConfigurations.junction.extendModules {
        modules = [
          poseidon.nixosModules.default
          ./poseidon.nix
          (import ./lumerelay.nix lume)
          dzdb.nixosModules.history
          ./dzdb.nix
        ];
      };
    };
}
