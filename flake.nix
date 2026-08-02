{
  description = "Ultima VII: Revisited — replacement engine for Ultima VII: The Black Gate";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";

    # raylib 5.0 source, pre-fetched so the meson build doesn't need network.
    # Pinned to the same revision the meson wrap uses (subprojects/raylib.wrap).
    raylib-src = {
      url = "github:raysan5/raylib/5.0";
      flake = false;
    };
  };

  outputs = inputs@{ self, nixpkgs, flake-utils, raylib-src }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs { inherit system; };

        # Project targets raylib 5.0 specifically (API changed in 5.5).
        # Override nixpkgs.raylib's source to the pinned 5.0 release.
        # Raylib 5.0's CMakeLists predates CMake 3.5 policy removal, so we
        # also need to bump CMAKE_POLICY_VERSION_MINIMUM.
        raylib_5_0 = pkgs.raylib.overrideAttrs (old: {
          version = "5.0";
          src = raylib-src;
          cmakeFlags = (old.cmakeFlags or [ ]) ++ [
            "-DCMAKE_POLICY_VERSION_MINIMUM=3.5"
          ];
        });

        runtimeLibs = with pkgs; [
          raylib_5_0
          libGL
          libx11
          libxcursor
          libxrandr
          libxinerama
          libxi
          libxext
          alsa-lib
        ];

        nativeDeps = with pkgs; [
          meson
          ninja
          cmake
          pkg-config
        ];
      in {
        devShells.default = pkgs.mkShell {
          FLAKE_INPUTS = builtins.concatStringsSep ":" (
            map (input: input.outPath) (
              builtins.attrValues (builtins.removeAttrs inputs [ "self" ])
            )
          );

          nativeBuildInputs = nativeDeps ++ (with pkgs; [ gcc git just ]);
          buildInputs = runtimeLibs;
        };

        packages.default = pkgs.stdenv.mkDerivation {
          pname = "u7revisited";
          version = "0.2.0";

          src = ./.;

          nativeBuildInputs = nativeDeps ++ [ pkgs.makeWrapper ];
          buildInputs = runtimeLibs;

          # Populate the meson subproject dir from the pinned raylib source so
          # configure doesn't try to clone it.
          postPatch = ''
            mkdir -p subprojects/raylib
            cp -r --no-preserve=mode,ownership ${raylib-src}/. subprojects/raylib/
          '';

          # LTO + the bundled Lua static archive doesn't link cleanly under
          # gcc's LTO plugin in this configuration; turn it off.
          mesonFlags = [ "-Db_lto=false" ];

          # meson.build doesn't mark the executables as install targets,
          # so copy them out manually.
          installPhase = ''
            runHook preInstall
            mkdir -p $out/bin $out/share/u7revisited
            cp U7Revisited $out/share/u7revisited/U7Revisited
            cp Ghost      $out/share/u7revisited/Ghost
            makeWrapper $out/share/u7revisited/U7Revisited $out/bin/u7revisited \
              --prefix LD_LIBRARY_PATH : ${pkgs.lib.makeLibraryPath runtimeLibs}
            makeWrapper $out/share/u7revisited/Ghost $out/bin/u7revisited-ghost \
              --prefix LD_LIBRARY_PATH : ${pkgs.lib.makeLibraryPath runtimeLibs}
            runHook postInstall
          '';

          meta = with pkgs.lib; {
            description = "Replacement engine for Ultima VII: The Black Gate";
            homepage = "https://github.com/viridiangames/U7Revisited";
            license = licenses.bsd2;
            platforms = platforms.linux;
            mainProgram = "u7revisited";
          };
        };

        apps.default = {
          type = "app";
          program = "${self.packages.${system}.default}/bin/u7revisited";
        };
      });
}
