{
  description = "Discord Phoenix with Sunbird packaged for Nix";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };
      inherit (pkgs) lib;

      discordVersion = "2.0.101652";
      sunbirdVersion = "0.8.7";

      discordDistro = pkgs.fetchurl {
        url = "https://stable.dl2.discordapp.net/distro/phoenix/stable/linux/x64/${discordVersion}/full.distro";
        hash = "sha256-UXd5pUiBUTFOCiiwI3ZQm+iWwF7L/iNf0GJpO/kaZN0=";
      };

      libphoenixSrc = pkgs.fetchurl {
        url = "https://github.com/sunbird-tools/sunbird/releases/download/v${sunbirdVersion}/libphoenix-linux-x86_64.so";
        hash = "sha256-1jDMrnetupFr+vohsyFXzsV6aSYYzQ1JDnBsc3xcq5w=";
      };

      sunbirdIcon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/sunbird-tools/sunbird/v${sunbirdVersion}/.github/assets/sunbird-dark.svg";
        hash = "sha256-MWdp/oEZxeJoPkdcEK3GiDTapRKZDAsPYlH2cei4hVs=";
      };

      commonLibs = with pkgs; [
        alsa-lib
        at-spi2-atk
        at-spi2-core
        atk
        cairo
        cups
        curl
        dbus
        expat
        fontconfig
        freetype
        glib
        gst_all_1.gst-libav
        gst_all_1.gst-plugins-bad
        gst_all_1.gst-plugins-base
        gst_all_1.gst-plugins-good
        gst_all_1.gst-plugins-ugly
        gst_all_1.gstreamer
        libdrm
        libgbm
        libglvnd
        libpulseaudio
        libva
        libxkbcommon
        mesa
        nspr
        nss
        pango
        pipewire
        stdenv.cc.cc.lib
        systemdLibs
        vulkan-loader
        wayland
        libx11
        libxcomposite
        libxdamage
        libxext
        libxfixes
        libxrandr
        libxcb
        xz
      ];

      gstPluginPath = lib.makeSearchPathOutput "lib" "lib/gstreamer-1.0" (
        with pkgs.gst_all_1;
        [
          gstreamer
          gst-plugins-base
          gst-plugins-good
          gst-plugins-bad
          gst-plugins-ugly
          gst-libav
        ]
      );

      libphoenix = pkgs.stdenv.mkDerivation {
        pname = "sunbird-libphoenix";
        version = sunbirdVersion;
        dontUnpack = true;
        dontStrip = true;
        dontPatchELF = true;

        nativeBuildInputs = [
          pkgs.patchelf
        ];

        installPhase = ''
          runHook preInstall
          install -Dm755 ${libphoenixSrc} $out/lib/libphoenix.so
          patchelf --set-rpath "${lib.makeLibraryPath (
            map lib.getLib (
              with pkgs;
              [
                curl
                fontconfig
                glib
                gst_all_1.gstreamer
                wayland
                libxcb
                xz
              ]
            )
          )}" $out/lib/libphoenix.so
          runHook postInstall
        '';

        meta = {
          description = "Sunbird loader for Discord Phoenix";
          homepage = "https://github.com/sunbird-tools/sunbird";
          license = lib.licenses.eupl12;
          platforms = [ system ];
        };
      };

      sunbirdDesktopItem = pkgs.makeDesktopItem {
        name = "com.discord.libdiscord";
        desktopName = "Sunbird";
        comment = "Discord Phoenix with Sunbird";
        exec = "sunbird %U";
        icon = "sunbird";
        startupWMClass = "com.discord.libdiscord";
        categories = [
          "Network"
          "InstantMessaging"
        ];
        mimeTypes = [ "x-scheme-handler/discord" ];
      };

      mkDiscordPhoenix =
        { withSunbird }:
        pkgs.stdenv.mkDerivation {
          pname = if withSunbird then "sunbird" else "discord-phoenix";
          version = if withSunbird then "${sunbirdVersion}-discord-${discordVersion}" else discordVersion;
          dontUnpack = true;
          dontStrip = true;

          nativeBuildInputs = [
            pkgs.autoPatchelfHook
            pkgs.brotli
            pkgs.makeWrapper
            pkgs.patchelf
          ] ++ lib.optionals withSunbird [ pkgs.copyDesktopItems ];

          buildInputs = commonLibs ++ lib.optionals withSunbird [ libphoenix ];

          runtimeDependencies = map lib.getLib commonLibs;

          appendRunpaths =
            map (p: "${lib.getLib p}/lib") commonLibs
            ++ lib.optionals withSunbird [ "${libphoenix}/lib" ]
            ++ [
              "${pkgs.addDriverRunpath.driverLink}/lib"
            ];

          desktopItems = lib.optionals withSunbird [ sunbirdDesktopItem ];

          installPhase = ''
            runHook preInstall

            mkdir -p $out/opt/discord-phoenix $out/bin
            brotli -dc ${discordDistro} | tar -x -C $out/opt/discord-phoenix --strip-components=1 files

            rm -f $out/opt/discord-phoenix/lib/discord-phoenix/modules/discord_cef-0/discord_cef/libvulkan.so.1

            ${lib.optionalString withSunbird ''
              patchelf --add-needed libphoenix.so $out/opt/discord-phoenix/bin/discord-phoenix
              install -Dm644 ${sunbirdIcon} $out/share/icons/hicolor/scalable/apps/sunbird.svg

              cat > $out/bin/sunbird <<EOF
              #!${pkgs.runtimeShell}
              set -eu
              while [ "\''${1:-}" = "--no-runtime" ] || [ "\''${1:-}" = "--gate-only" ]; do
                export SUNBIRD_GATE_ONLY=1
                shift
              done
              killed=""
              for p in /proc/[0-9]*; do
                pid=\''${p#/proc/}
                [ "\$pid" = "\$$" ] && continue
                case "\$(readlink "\$p/exe" 2>/dev/null || true)" in
                  */discord-phoenix)
                    if ! grep -q libphoenix "\$p/maps" 2>/dev/null; then
                      kill "\$pid" 2>/dev/null || true
                      killed="\$killed \$pid"
                    fi
                    ;;
                esac
              done
              if [ -n "\$killed" ]; then
                for _ in 1 2 3 4 5 6 7 8 9 10; do
                  alive=""
                  for pid in \$killed; do
                    kill -0 "\$pid" 2>/dev/null && alive=1
                  done
                  [ -z "\$alive" ] && break
                  sleep 0.2
                done
              fi
              export GST_PLUGIN_SYSTEM_PATH_1_0="${gstPluginPath}\''${GST_PLUGIN_SYSTEM_PATH_1_0:+:\''${GST_PLUGIN_SYSTEM_PATH_1_0}}"
              export PATH="\''${PATH}:${lib.makeBinPath [ pkgs.libnotify pkgs.xdg-utils ]}"
              exec "$out/opt/discord-phoenix/bin/discord-phoenix" "\$@"
              EOF
              chmod +x $out/bin/sunbird
            ''}

            ${lib.optionalString (!withSunbird) ''
              makeWrapper $out/opt/discord-phoenix/bin/discord-phoenix $out/bin/discord-phoenix \
                --prefix GST_PLUGIN_SYSTEM_PATH_1_0 : "${gstPluginPath}" \
                --suffix PATH : "${lib.makeBinPath [ pkgs.libnotify pkgs.xdg-utils ]}"
            ''}

            runHook postInstall
          '';

          meta = {
            description =
              if withSunbird then
                "Discord Phoenix with Sunbird loader and plugin platform"
              else
                "Discord native Rust client (Phoenix)";
            homepage = if withSunbird then "https://sunbird.tools" else "https://discord.com";
            license = if withSunbird then lib.licenses.eupl12 else lib.licenses.unfree;
            mainProgram = if withSunbird then "sunbird" else "discord-phoenix";
            platforms = [ system ];
          };
        };

      sunbird = mkDiscordPhoenix { withSunbird = true; };
      discord-phoenix = mkDiscordPhoenix { withSunbird = false; };
    in
    {
      packages.${system} = {
        default = sunbird;
        inherit sunbird discord-phoenix libphoenix;
      };

      apps.${system} = {
        default = {
          type = "app";
          program = "${sunbird}/bin/sunbird";
        };
        sunbird = {
          type = "app";
          program = "${sunbird}/bin/sunbird";
        };
        discord-phoenix = {
          type = "app";
          program = "${discord-phoenix}/bin/discord-phoenix";
        };
      };
    };
}
