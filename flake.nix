{
  description = "Lightweight cross-platform CLI for the Pushover API using curl";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      mkPackage =
        pkgs:
        (pkgs.writeShellApplication {
          name = "pushover";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.curl
          ];
          text = nixpkgs.lib.removePrefix "#!/usr/bin/env bash\n" (builtins.readFile ./bin/pushover);
        }).overrideAttrs
          (old: {
            meta = (old.meta or { }) // {
              description = "Lightweight CLI for sending Pushover notifications via curl";
              homepage = "https://github.com/beefsack/pushover-cli";
              license = nixpkgs.lib.licenses.mit;
              mainProgram = "pushover";
            };
          });
    in
    {
      packages = forAllSystems (pkgs: rec {
        pushover-cli = mkPackage pkgs;
        default = pushover-cli;
      });

      overlays.default = final: _prev: {
        pushover-cli = mkPackage final;
      };

      checks = forAllSystems (pkgs: {
        tests =
          pkgs.runCommand "pushover-cli-tests"
            {
              nativeBuildInputs = [ pkgs.python3 ];
            }
            ''
              python3 ${./tests/test_cli.py} ${
                self.packages.${pkgs.stdenv.hostPlatform.system}.default
              }/bin/pushover
              touch "$out"
            '';
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
