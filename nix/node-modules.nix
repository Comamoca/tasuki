# bun.lock から node_modules を組み立てる。
#
# 各パッケージを bun.lock の integrity で取得するので、fixed-output derivation の
# outputHash を管理する必要がない。npm レジストリのパッケージだけに対応し、
# lifecycle scripts は実行しない。
{
  lib,
  stdenvNoCC,
  fetchurl,
}:

lockfile:

let
  # bun.lock は末尾カンマを含む JSON なので、取り除いてから読む。
  text = builtins.readFile lockfile;
  json = lib.concatMapStrings (part: if builtins.isList part then builtins.head part else part) (
    builtins.split ",([[:space:]]*[]}])" text
  );
  lock = builtins.fromJSON json;

  # "@scope/a/b" -> [ "@scope/a" "b" ]
  splitKey =
    key:
    let
      go =
        parts:
        if parts == [ ] then
          [ ]
        else if lib.hasPrefix "@" (builtins.head parts) then
          [ "${builtins.head parts}/${builtins.elemAt parts 1}" ] ++ go (lib.drop 2 parts)
        else
          [ (builtins.head parts) ] ++ go (builtins.tail parts);
    in
    go (lib.splitString "/" key);

  installPath = key: "node_modules/" + lib.concatStringsSep "/node_modules/" (splitKey key);

  tarball =
    key: entry:
    let
      ident = builtins.elemAt entry 0;
      parsed = builtins.match "(@?[^@]+)@(.+)" ident;
      name = builtins.elemAt parsed 0;
      version = builtins.elemAt parsed 1;
      basename = lib.last (lib.splitString "/" name);
    in
    if builtins.length entry != 4 || builtins.elemAt entry 1 != "" || parsed == null then
      throw "node-modules.nix: unsupported entry \"${key}\" in bun.lock"
    else
      fetchurl {
        url = "https://registry.npmjs.org/${name}/-/${basename}-${version}.tgz";
        hash = builtins.elemAt entry 3;
      };
in

stdenvNoCC.mkDerivation {
  name = "node-modules";
  dontUnpack = true;
  installPhase = ''
    runHook preInstall
    ${lib.concatStrings (
      lib.mapAttrsToList (key: entry: ''
        mkdir -p "$out/${installPath key}"
        tar xzf ${tarball key entry} --strip-components=1 -C "$out/${installPath key}"
      '') lock.packages
    )}
    runHook postInstall
  '';
}
