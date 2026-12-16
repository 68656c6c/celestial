# Anthropic's Linux beta, from the official apt repository. The .deb carries
# its own Electron; it is patched to find its libraries in the store.
# Version and .deb come from diy-packages/nvfetcher.toml.
{
  lib,
  stdenv,
  sources,
  dpkg,
  asar,
  autoPatchelfHook,
  makeWrapper,
  wrapGAppsHook3,
  perl,
  alsa-lib,
  at-spi2-core,
  cairo,
  cups,
  dbus,
  expat,
  fontconfig,
  freetype,
  gdk-pixbuf,
  glib,
  gtk3,
  libayatana-appindicator,
  libcap_ng,
  libdrm,
  libgbm,
  libGL,
  libnotify,
  libpulseaudio,
  libsecret,
  libseccomp,
  libuuid,
  libva,
  libxkbcommon,
  libx11,
  libxscrnsaver,
  libxcomposite,
  libxcursor,
  libxdamage,
  libxext,
  libxfixes,
  libxi,
  libxrandr,
  libxrender,
  libxtst,
  libxcb,
  mesa,
  nspr,
  nss,
  OVMF,
  pango,
  pipewire,
  qemu_kvm,
  systemd,
  trash-cli,
  vulkan-loader,
  wayland,
  xdg-utils,
}:

let
  runtimeLibs = [
    alsa-lib
    at-spi2-core
    cairo
    cups
    dbus
    expat
    fontconfig
    freetype
    gdk-pixbuf
    glib
    gtk3
    libayatana-appindicator
    libcap_ng
    libdrm
    libgbm
    libGL
    libnotify
    libpulseaudio
    libsecret
    libseccomp
    libuuid
    libva
    libxkbcommon
    mesa
    nspr
    nss
    pango
    pipewire
    stdenv.cc.cc.lib
    systemd
    vulkan-loader
    wayland
    libx11
    libxscrnsaver
    libxcomposite
    libxcursor
    libxdamage
    libxext
    libxfixes
    libxi
    libxrandr
    libxrender
    libxtst
    libxcb
  ];

  # qemu and the firmware run the Cowork VM, an x86_64 guest: qemu_kvm, not
  # every emulated architecture (1 GB against 0.4)
  runtimeBins = [
    glib
    qemu_kvm
    trash-cli
    xdg-utils
  ];
in
stdenv.mkDerivation {
  pname = "claude-desktop";
  inherit (sources.claude-desktop) version src;

  nativeBuildInputs = [
    dpkg
    asar
    autoPatchelfHook
    makeWrapper
    perl
    wrapGAppsHook3
  ];

  buildInputs = runtimeLibs;

  dontConfigure = true;
  dontBuild = true;
  # the Electron binary carries the app's resources, stripping breaks it
  dontStrip = true;
  dontWrapGApps = true;

  unpackPhase = ''
    runHook preUnpack
    dpkg-deb --fsys-tarfile "$src" | tar --extract --file - --no-same-permissions
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/lib" "$out/share"
    cp -a usr/lib/claude-desktop "$out/lib/"
    cp -a usr/share/applications usr/share/icons "$out/share/"

    for desktopFile in "$out/share/applications/"*.desktop; do
      substituteInPlace "$desktopFile" \
        --replace-fail "Exec=claude-desktop" "Exec=$out/bin/claude-desktop"
    done

    # The Cowork VM looks for its firmware and virtiofsd under /usr. Not
    # fatal when a release moves the code: only Cowork's VM is lost, the
    # rest of the app works, and the build log says so.
    asarRoot="$(mktemp -d)"
    asar extract "$out/lib/claude-desktop/resources/app.asar" "$asarRoot"
    vmChunk="$(grep -l -F '/usr/share/OVMF/OVMF_CODE_4M.fd' "$asarRoot"/.vite/build/*.js || true)"
    if [ -f "$vmChunk" ]; then
      FIRMWARE_CODE_PATH="${OVMF.fd}/FV/OVMF_CODE.fd" \
      VIRTIOFSD_PATH="$out/lib/claude-desktop/resources/virtiofsd" \
      perl -0pi -e '
        s{([A-Za-z0-9_\$]+)=process\.arch==="arm64"\?\["/usr/share/AAVMF/AAVMF_CODE\.fd"\]:\["/usr/share/OVMF/OVMF_CODE_4M\.fd","/usr/share/OVMF/OVMF_CODE\.fd"\]}{$1=["$ENV{FIRMWARE_CODE_PATH}"]} or warn "claude-desktop: firmware path not patched, Cowork VM will not start\n";
        s{([A-Za-z0-9_\$]+)=\["/usr/libexec/virtiofsd","/usr/bin/virtiofsd"\]}{$1=["$ENV{VIRTIOFSD_PATH}"]} or warn "claude-desktop: virtiofsd path not patched, Cowork VM will not start\n";
      ' "$vmChunk"
      rm "$out/lib/claude-desktop/resources/app.asar"
      asar pack --unpack "*.node" "$asarRoot" "$out/lib/claude-desktop/resources/app.asar"
    else
      echo "claude-desktop: no VM code found in app.asar, Cowork VM will not start" >&2
    fi

    runHook postInstall
  '';

  preFixup = ''
    gappsWrapperArgs+=(
      --prefix PATH : ${lib.makeBinPath runtimeBins}
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath runtimeLibs}
      --set-default ELECTRON_OZONE_PLATFORM_HINT auto
      # Chromium picks libsecret only for desktops it knows (GNOME, KDE...);
      # under niri or Umbriel it falls back to basic_text and safeStorage is off
      --add-flags --password-store=gnome-libsecret
    )
  '';

  postFixup = ''
    makeWrapper "$out/lib/claude-desktop/claude-desktop" "$out/bin/claude-desktop" \
      "''${gappsWrapperArgs[@]}"
  '';

  meta = {
    description = "Claude Desktop, Anthropic's official Linux beta";
    homepage = "https://claude.ai";
    license = lib.licenses.unfree;
    mainProgram = "claude-desktop";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
