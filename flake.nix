{
  description = "first-ci-kit e2e fixture";

  # Overridden with the checkout under test: --override-input first-ci-kit path:<repo>
  inputs.first-ci-kit.url = "github:terlar/first-ci-kit";
  inputs.flake-parts.follows = "first-ci-kit/flake-parts";
  inputs.nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";

  outputs =
    inputs:
    inputs.flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [ "x86_64-linux" ];

      imports = [
        inputs.first-ci-kit.flakeModules.default
        ./ci
      ];

      perSystem =
        { system, ... }:
        {
          _module.args.pkgs = import inputs.nixpkgs { inherit system; };
        };
    };
}
