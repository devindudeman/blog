{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    systems.url = "github:nix-systems/default";
  };

  outputs =
    { nixpkgs, systems, ... }:
    let
      forEachSystem = nixpkgs.lib.genAttrs (import systems);
    in
    {
      devShells = forEachSystem (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            packages = [
              pkgs.ruby_3_4 # ships a matching `bundle` (don't add pkgs.bundler — version clash)
              pkgs.libyaml
              pkgs.gnumake
            ];

            env = {
              BUNDLE_PATH = ".bundle";
              BUNDLE_JOBS = "4";
              BUNDLE_RETRY = "3";
            };

            shellHook = ''
              echo "Ruby: $(ruby --version)"
              echo "Bundler: $(bundle --version)"
              echo "Run 'make setup' once, then 'make serve'."
            '';
          };
        }
      );
    };
}
