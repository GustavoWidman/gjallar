{
  lib,
  craneLib,
  craneLibMsrv,
}:
let
  root = ../.;

  sources = craneLib.fileset.commonCargoSources root;

  args = {
    src = lib.fileset.toSource {
      inherit root;
      fileset = sources;
    };
    strictDeps = true;
  };

  cargoVendorDir = craneLib.vendorCargoDeps args;

  # the dependency build sees gjallar at version 0.0.0, so a release that only
  # bumps the version reuses the cached dependency build
  locked = builtins.readFile ../Cargo.lock;
  workspace = builtins.filter (package: !(package ? source)) (builtins.fromTOML locked).package;
  entry = name: version: ''
    name = "${name}"
    version = "${version}"
  '';
  unversionedLock =
    let
      versioned = map (package: entry package.name package.version) workspace;
      unversioned = map (package: entry package.name "0.0.0") workspace;
    in
    assert lib.assertMsg (lib.all (
      text: builtins.replaceStrings [ text ] [ "" ] locked != locked
    ) versioned) "Cargo.lock lays out gjallar's own entry differently than expected";
    builtins.toFile "Cargo.lock" (builtins.replaceStrings versioned unversioned locked);

  # its name, version and vendored sources are given, so crane never reads
  # this generated source while evaluating. every feature is built, so the
  # checks with and without the client share it
  depsArgs = removeAttrs args [ "src" ] // {
    inherit cargoVendorDir;
    pname = "gjallar";
    version = "0.0.0";
    cargoExtraArgs = "--locked --all-features";
    dummySrc = craneLib.mkDummySrc (
      args
      // {
        src = lib.fileset.toSource {
          inherit root;
          fileset = lib.fileset.difference sources ../Cargo.lock;
        };
        cargoLock = unversionedLock;
        cleanCargoTomlFilter =
          path:
          craneLib.filters.cargoTomlDefault path
          &&
            path != [
              "package"
              "version"
            ];
      }
    );
  };

  checkArgs = args // {
    cargoArtifacts = craneLib.buildDepsOnly depsArgs;
  };

  # the client's tests talk to a fake push service on loopback
  testClientArgs = checkArgs // {
    cargoTestExtraArgs = "--all-features";
    __darwinAllowLocalNetworking = true;
  };

  # the files `cargo package` may put in the crate. anything else, such as the
  # readme's pictures, fails the check
  packaged = ''^(\.cargo_vcs_info\.json|Cargo\.(toml|toml\.orig|lock)|LICENSE|readme\.md|(src|examples|tests)/.*\.rs)$'';
in
craneLib.buildPackage (
  checkArgs
  // {
    cargoExtraArgs = "--locked --all-features";

    # the tests run once per feature set, in `passthru.checks`
    doCheck = false;

    passthru.checks = {
      test = craneLib.cargoTest checkArgs;
      test-client = craneLib.cargoTest testClientArgs;
      # the oldest compiler Cargo.toml's rust-version names
      test-msrv = craneLibMsrv.cargoTest (
        testClientArgs
        // {
          pname = "gjallar-msrv";
          cargoArtifacts = craneLibMsrv.buildDepsOnly (depsArgs // { pname = "gjallar-msrv"; });
        }
      );
      clippy = craneLib.cargoClippy (
        checkArgs
        // {
          cargoClippyExtraArgs = "--all-targets --all-features -- --deny warnings";
        }
      );
      doc = craneLib.cargoDoc (
        checkArgs
        // {
          cargoDocExtraArgs = "--no-deps --all-features";
          RUSTDOCFLAGS = "--deny warnings";
        }
      );
      fmt = craneLib.cargoFmt { inherit (args) src; };
      package = craneLib.mkCargoDerivation (
        checkArgs
        // {
          pname = "gjallar-package";
          src = lib.fileset.toSource {
            inherit root;
            fileset = lib.fileset.unions [
              sources
              ../LICENSE
              ../readme.md
            ];
          };
          buildPhaseCargoCommand = ''
            cargo package --locked --offline --list > files
            if grep -Ev '${packaged}' files; then
              echo "cargo package includes files outside the crate" >&2
              exit 1
            fi
            cargo package --locked --offline
          '';
          doInstallCargoArtifacts = false;
          installPhaseCommand = "install -D files $out/files";
        }
      );
    };

    meta = {
      description = "Web Push for Rust servers: RFC 8291 encryption, VAPID and Declarative Web Push";
      homepage = "https://github.com/GustavoWidman/gjallar";
      license = lib.licenses.mit;
    };
  }
)
