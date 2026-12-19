{
  description = "A basic flake to with Gleam language";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    treefmt-nix.url = "github:numtide/treefmt-nix";
    flake-parts.url = "github:hercules-ci/flake-parts";
    systems.url = "github:nix-systems/default";
    git-hooks-nix.url = "github:cachix/git-hooks.nix";
    devenv.url = "github:cachix/devenv";
    gleam-overlay.url = "github:Comamoca/gleam-overlay";
    gleam2nix.url = "git+https://git.isincredibly.gay/srxl/gleam2nix";
    gleam2nix.inputs.nixpkgs.follows = "nixpkgs";
    fenix.url = "github:nix-community/fenix";
    fenix.inputs.nixpkgs.follows = "nixpkgs";
    process-compose-flake.url = "github:Platonic-Systems/process-compose-flake";
    services-flake.url = "github:juspay/services-flake";
    nix2container.url = "github:nlewo/nix2container";
    nix2container.inputs.nixpkgs.follows = "nixpkgs";
    mk-shell-bin.url = "github:rrbutani/nix-mk-shell-bin";
  };

  outputs =
    inputs@{
      self,
      systems,
      nixpkgs,
      flake-parts,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        inputs.treefmt-nix.flakeModule
        inputs.git-hooks-nix.flakeModule
        inputs.devenv.flakeModule
        inputs.process-compose-flake.flakeModule
      ];
      systems = import inputs.systems;

      perSystem =
        {
          config,
          pkgs,
          system,
          ...
        }:
        let
          stdenv = pkgs.stdenv;

          version = "0.1.0";

          # Gleam のソースを JavaScript にコンパイルする。
          # gleam.nix は `gleam2nix gleam.nix` で manifest.toml から生成する。
          tasukiGleam = pkgs.buildGleamApplication {
            pname = "tasuki";
            inherit version;
            src = pkgs.lib.cleanSource ./.;
            # hinoto はモノレポで、パッケージは packages/hinoto にある。
            # gleam2nix は git 依存の path を扱わないので、ここで向け直す。
            # gleamNixOverrides はアプリ本体の beamDeps が決まった後に適用されて
            # 効かないため、gleam.nix が返す scope を直接上書きする。
            gleamNix =
              args:
              (import ./gleam.nix args).overrideScope (
                _final: prev: {
                  hinoto = prev.hinoto.overrideAttrs (old: {
                    src = "${old.src}/packages/hinoto";
                    # compile-package は test/ もコンパイルするが、テストが使う
                    # dev 依存 (gleeunit) は beamDeps に含まれないので取り除く。
                    postPatch = (old.postPatch or "") + ''
                      rm -rf test
                    '';
                  });
                }
              );
            gleam = pkgs.gleam.bin.latest;
            target = "javascript";
          };

          # npm の依存 (@noble/curves, @noble/hashes)。
          # bun.lock を更新したら outputHash も更新する。
          tasukiNodeModules = stdenv.mkDerivation {
            pname = "tasuki-node-modules";
            inherit version;
            src = pkgs.lib.fileset.toSource {
              root = ./.;
              fileset = pkgs.lib.fileset.unions [
                ./package.json
                ./bun.lock
              ];
            };
            nativeBuildInputs = [ pkgs.bun ];
            dontConfigure = true;
            buildPhase = ''
              runHook preBuild
              export HOME=$TMPDIR
              bun install --frozen-lockfile --no-progress --ignore-scripts
              runHook postBuild
            '';
            installPhase = ''
              runHook preInstall
              mkdir -p $out
              cp -r node_modules $out/
              runHook postInstall
            '';
            dontFixup = true;
            outputHashMode = "recursive";
            outputHashAlgo = "sha256";
            outputHash = "sha256-vTLKCUNELazPPwrpFBm7Yarql/0wb8NSbTEuQFS8cnU=";
          };

          # bun build --compile で単一の実行ファイルにする。
          tasuki = stdenv.mkDerivation {
            pname = "tasuki";
            inherit version;
            dontUnpack = true;
            nativeBuildInputs = [ pkgs.bun ];
            buildPhase = ''
              runHook preBuild
              export HOME=$TMPDIR
              cp -rL ${tasukiGleam}/lib app
              chmod -R u+w app
              # hinoto の FFI は gleam build の出力構成を前提に `../../../prelude.mjs` を
              # import する。gleam2nix の構成ではそこに置かれないので、各パッケージの
              # gleam.mjs (プレリュードを re-export している) を同じ場所に置く。
              cp app/tasuki/gleam.mjs app/prelude.mjs
              ln -s ${tasukiNodeModules}/node_modules app/node_modules
              bun build --compile --minify app/gleam_entrypoint.mjs --outfile tasuki
              runHook postBuild
            '';
            installPhase = ''
              runHook preInstall
              install -Dm755 tasuki $out/bin/tasuki
              runHook postInstall
            '';
            # bun の実行ファイルは末尾にバンドルを埋め込むので、strip すると壊れる。
            dontStrip = true;
            meta.mainProgram = "tasuki";
          };

          erlangPackages = with pkgs.beamMinimal28Packages; [
            erlang
            rebar3

            # elixir_1_19
          ];

          # javaScriptPackages = with pkgs; [
          #   nodejs_24
          #   bun
          #   deno
          # ];

          gleamPackages = with pkgs; [
            gleam2nix
            gleam.bin.latest
          ];
        in
        {
          _module.args.pkgs = import inputs.nixpkgs {
            inherit system;
            overlays = [
              inputs.gleam-overlay.overlays.default
              inputs.gleam2nix.overlays.default
              inputs.fenix.overlays.default
            ];
            config = { };
          };

          treefmt = {
            projectRootFile = "flake.nix";
            programs = {
              nixfmt.enable = true;
            };

            settings.formatter = { };
          };

          pre-commit = {
            check.enable = true;
            settings = {
              hooks = {
                treefmt.enable = true;
                gitleaks = {
                  enable = true;
                  entry = "${pkgs.gitleaks}/bin/gitleaks protect --staged";
                  language = "system";
                };
                gitlint.enable = true;
              };
            };
          };

          process-compose."default-service" = {
            imports = [
              inputs.services-flake.processComposeModules.default
            ];

            services = {
              # redis."r1" = {
              #   enable = true;
              # };
            };
          };

          devShells.default = pkgs.mkShell {
            # To start the service, please run: nix run .#default-service
            inputsFrom = [
              config.process-compose."default-service".services.outputs.devShell
            ];

            packages =
              with pkgs;
              [
                nixd
                bun
                sqlite
              ]
              ++ erlangPackages
              # ++ javaScriptPackages
              ++ gleamPackages;
          };

          packages = {
            default = tasuki;
            inherit tasuki;
            tasuki-gleam = tasukiGleam;
          };
        };
    };
}
