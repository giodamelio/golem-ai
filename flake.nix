{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    rust-toolchains = {
      url = "github:giodamelio/rust-toolchains";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs @ {
    flake-parts,
    rust-toolchains,
    ...
  }:
    flake-parts.lib.mkFlake {inherit inputs;} {
      imports = [rust-toolchains.flakeModules.devshell];

      systems = ["x86_64-linux" "aarch64-linux" "aarch64-darwin"];

      perSystem = {
        system,
        pkgs,
        lib,
        ...
      }: let
        fenix = rust-toolchains.inputs.fenix.packages.${system};
        hostTarget = lib.replaceStrings ["-"] ["_"] pkgs.stdenv.hostPlatform.rust.rustcTarget;
        # rquickjs-sys downloads a prebuilt wasi-sdk unless WASI_SDK points at one, and the
        # download cannot run on NixOS. It only uses bin/clang, bin/ar and share/wasi-sysroot.
        # nixpkgs builds wasi-libc for wasip1 only; its headers serve wasip2 C code too.
        wasiSdk = pkgs.runCommand "wasi-sdk-for-rquickjs" {} ''
          mkdir -p $out/bin $out/share/wasi-sysroot/include
          ln -s ${pkgs.llvmPackages.clang-unwrapped}/bin/clang $out/bin/clang
          ln -s ${pkgs.llvmPackages.bintools-unwrapped}/bin/llvm-ar $out/bin/ar
          ln -s ${pkgs.pkgsCross.wasi32.wasilibc.dev}/include/wasm32-wasip1 $out/share/wasi-sysroot/include/wasm32-wasip2
        '';
      in {
        rust-toolchains.channel = "stable";
        # Uses the fenix revision rust-toolchains pins, so the wasm std matches its stable rustc.
        rust-toolchains.toolchain = fenix.combine [
          rust-toolchains.packages.${system}.stable
          fenix.targets.wasm32-wasip2.stable.rust-std
        ];
        rust-toolchains.devShell.packages = [pkgs.clang pkgs.rustPlatform.bindgenHook];
        # bindgenHook's flags carry glibc headers, which must not reach bindgen runs for wasm.
        rust-toolchains.devShell.shellHook = ''
          export BINDGEN_EXTRA_CLANG_ARGS_${hostTarget}="$BINDGEN_EXTRA_CLANG_ARGS"
          unset BINDGEN_EXTRA_CLANG_ARGS
          export WASI_SDK=${wasiSdk}
        '';
      };
    };
}
