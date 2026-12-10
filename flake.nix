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

      discordVersion = "2.0.100825";
      sunbirdVersion = "0.8.1";

      discordDistro = pkgs.fetchurl {
        url = "https://development.dl2.discordapp.net/distro/phoenix/development/linux/x64/${discordVersion}/full.distro";
        hash = "sha256-DXwvix5nLvluDtKT46Urf/IEvJfuE2pXh/3+V73aVAI=";
      };

      libphoenixSrc = pkgs.fetchurl {
        url = "https://github.com/sunbird-tools/sunbird/releases/download/v${sunbirdVersion}/libphoenix-linux-x86_64.so";
        hash = "sha256-vwpo/y7fbVGxsEVItaSmar1DZQ8n5QAqVdc65SY+OmU=";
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

        nativeBuildInputs = [
          pkgs.autoPatchelfHook
          pkgs.patchelf
        ];

        buildInputs = [
          pkgs.stdenv.cc.cc.lib
        ];

        installPhase = ''
          runHook preInstall
          install -Dm755 ${libphoenixSrc} $out/lib/libphoenix.so
          runHook postInstall
        '';

        postFixup = ''
          patchelf --add-rpath ${lib.makeLibraryPath [
            pkgs.curl
            pkgs.fontconfig
            pkgs.gst_all_1.gstreamer
            pkgs.wayland
            pkgs.libxcb
            pkgs.xz
          ]} $out/lib/libphoenix.so
        '';

        meta = {
          description = "Sunbird preload loader for Discord Phoenix";
          homepage = "https://github.com/sunbird-tools/sunbird";
          license = lib.licenses.eupl12;
          platforms = [ system ];
        };
      };

      discord-phoenix = pkgs.stdenv.mkDerivation {
        pname = "discord-phoenix";
        version = discordVersion;
        dontUnpack = true;
        dontStrip = true;

        nativeBuildInputs = [
          pkgs.addDriverRunpath
          pkgs.autoPatchelfHook
          pkgs.brotli
          pkgs.makeWrapper
          pkgs.patchelf
        ];

        buildInputs = commonLibs;

        installPhase = ''
          runHook preInstall

          mkdir -p $out/opt/discord-phoenix $out/bin
          brotli -dc ${discordDistro} | tar -x -C $out/opt/discord-phoenix --strip-components=1 files

          rm -f $out/opt/discord-phoenix/lib/discord-phoenix/modules/discord_cef-0/discord_cef/libvulkan.so.1

          makeWrapper $out/opt/discord-phoenix/bin/discord-phoenix $out/bin/discord-phoenix \
            --prefix GST_PLUGIN_SYSTEM_PATH_1_0 : "${gstPluginPath}" \
            --suffix PATH : "${lib.makeBinPath [ pkgs.libnotify pkgs.xdg-utils ]}"

          runHook postInstall
        '';

        postFixup = ''
          rpath="${lib.makeLibraryPath commonLibs}"
          for bin in \
            $out/opt/discord-phoenix/bin/discord-phoenix \
            $out/opt/discord-phoenix/lib/discord-phoenix/discord_media \
            $out/opt/discord-phoenix/lib/discord-phoenix/libdiscord_media_core.so \
            $out/opt/discord-phoenix/lib/discord-phoenix/video-codec-probe \
            $out/opt/discord-phoenix/lib/discord-phoenix/modules/discord_cef-0/discord_cef/libcef.so
          do
            patchelf --add-rpath "$rpath" "$bin"
            addDriverRunpath "$bin"
          done
        '';

        meta = {
          description = "Discord native Rust client (Phoenix)";
          homepage = "https://discord.com";
          license = lib.licenses.unfree;
          mainProgram = "discord-phoenix";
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

      sunbird = pkgs.stdenv.mkDerivation {
        pname = "sunbird";
        version = "${sunbirdVersion}-discord-${discordVersion}";
        dontUnpack = true;

        nativeBuildInputs = [
          pkgs.copyDesktopItems
        ];

        desktopItems = [ sunbirdDesktopItem ];

        installPhase = ''
          runHook preInstall

          mkdir -p $out/bin
          cat > $out/bin/sunbird <<'EOF'
          #!${pkgs.runtimeShell}
          set -eu
          while [ "''${1:-}" = "--no-runtime" ] || [ "''${1:-}" = "--gate-only" ]; do
            export SUNBIRD_GATE_ONLY=1
            shift
          done
          export LD_PRELOAD="${libphoenix}/lib/libphoenix.so''${LD_PRELOAD:+:''${LD_PRELOAD}}"
          exec "${discord-phoenix}/bin/discord-phoenix" "$@"
          EOF
          chmod +x $out/bin/sunbird

          install -Dm644 ${sunbirdIcon} $out/share/icons/hicolor/scalable/apps/sunbird.svg

          runHook postInstall
        '';

        meta = {
          description = "Discord Phoenix with Sunbird loader and plugin platform";
          homepage = "https://sunbird.tools";
          license = lib.licenses.eupl12;
          mainProgram = "sunbird";
          platforms = [ system ];
        };
      };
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
