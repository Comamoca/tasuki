# manifest.toml から Gleam の依存を組み立てる。
#
# gleam2nix の CLI が生成する gleam.nix と同じ形の scope を返すが、評価時に
# manifest.toml を読むので、依存を更新しても生成し直す必要がない。
# buildGleamApplication の gleamNix に `args: import ./gleam-deps.nix (args // { manifest = ...; })`
# の形で渡す。
#
# JavaScript ターゲットでは Erlang と Elixir のパッケージが出力に使われないので、
# `buildErlangPackages = false` にしてビルドせず空のディレクトリで置き換える。
# gleam2nix は JavaScript ターゲットでこれらを 2 つ以上リンクすると、出力の
# ファイル名が衝突して失敗する。Erlang ターゲットでは実際にビルドする。
{
  lib,
  newScope,
  beamPackages,
  buildGleam,
  runCommand,
  buildErlangPackages ? false,
  manifest,
  ...
}:

let
  inherit (beamPackages) buildRebar3 fetchHex;

  emptyPackage = pkg: _: runCommand pkg.name { } "mkdir -p $out/${pkg.name}";

  packages = (builtins.fromTOML (builtins.readFile manifest)).packages;

  hexSource =
    pkg:
    fetchHex {
      pkg = pkg.name;
      inherit (pkg) version;
      sha256 = builtins.convertHash {
        hash = pkg.outer_checksum;
        hashAlgo = "sha256";
        toHashFormat = "sri";
      };
    };

  gitSource =
    pkg:
    let
      repo = builtins.fetchGit {
        url = pkg.repo;
        rev = pkg.commit;
        allRefs = true;
      };
    in
    if pkg ? path then "${repo}/${pkg.path}" else repo;

  source =
    pkg:
    if pkg.source == "hex" then
      hexSource pkg
    else if pkg.source == "git" then
      gitSource pkg
    else if pkg.source == "local" then
      lib.path.append (dirOf manifest) pkg.path
    else
      throw "gleam-deps.nix: unsupported source \"${pkg.source}\" for ${pkg.name}";

  builder =
    pkg:
    let
      tool = builtins.head pkg.build_tools;
    in
    if tool == "gleam" then
      buildGleam
    else if (tool == "rebar3" || tool == "rebar") && buildErlangPackages then
      buildRebar3
    else if tool == "rebar3" || tool == "rebar" || tool == "mix" then
      emptyPackage pkg
    else
      throw "gleam-deps.nix: unsupported build tool \"${tool}\" for ${pkg.name}";
in

lib.makeScope newScope (
  self:
  builtins.listToAttrs (
    map (pkg: {
      inherit (pkg) name;
      value = (builder pkg) (
        {
          inherit (pkg) name version;
          otpApplication = pkg.otp_app or pkg.name;
          src = source pkg;
          beamDeps = map (dep: self.${dep}) (pkg.requirements or [ ]);
        }
        // lib.optionalAttrs (buildErlangPackages && pkg.name == "esqlite") {
          # 同梱の C のコードをコンパイルする rebar3 のプラグイン。
          buildPlugins = [ beamPackages.pc ];
        }
        // lib.optionalAttrs (pkg.source != "hex") {
          # compile-package は test/ もコンパイルするが、テストが使う dev 依存は
          # beamDeps に含まれない。Hex のパッケージはテストを同梱しないので、
          # git と local の依存でだけ取り除く。
          postPatch = ''
            rm -rf test
          '';
        }
      );
    }) packages
  )
)
