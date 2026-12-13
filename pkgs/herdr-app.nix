{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  copyDesktopItems,
  makeDesktopItem,
  vulkan-loader,
  libxkbcommon,
  wayland,
  libGL,
  libxcb,
  herdr-core,
}:
let
  herdrTarget =
    {
      x86_64-linux = "linux-x86_64";
      aarch64-linux = "linux-aarch64";
    }
    .${stdenv.hostPlatform.system}
      or (throw "herdr: no upstream build for ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation (finalAttrs: {
  pname = "herdr-app";
  version = "0.1.12";

  src = fetchurl {
    url = "https://releases.herdr.dev/app/${finalAttrs.version}/herdr-app-${herdrTarget}.tar.gz";
    hash =
      {
        x86_64-linux = "sha256-omXmySXEh0WEBnQf+gnS+g09S9QBo07YwBwzYQjlfB8=";
        aarch64-linux = "sha256-dJ8x0w4/TX4k4nSPdNnLSpvdpMloAnq6/7b7I5/+tpQ=";
      }
      .${stdenv.hostPlatform.system};
  };

  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
    copyDesktopItems
  ];

  # DT_NEEDED only. Verified with `patchelf --print-needed`: libxcb.so.1,
  # libxkbcommon.so.0, libxkbcommon-x11.so.0, libgcc_s.so.1, libm, libc.
  buildInputs = [
    libxcb
    libxkbcommon
    stdenv.cc.cc.lib
  ];

  installPhase = ''
    runHook preInstall
    install -Dm755 herdr-app "$out/bin/herdr-app"
    # share/icons, NOT next to the binary — see the self-update note above.
    install -Dm644 herdr-app.svg \
      "$out/share/icons/hicolor/scalable/apps/herdr-app.svg"
    install -Dm644 LICENSE "$out/share/doc/${finalAttrs.pname}/LICENSE"
    install -Dm644 THIRD-PARTY-NOTICES "$out/share/doc/${finalAttrs.pname}/THIRD-PARTY-NOTICES"
    runHook postInstall
  '';

  # GPUI dlopens its graphics and input stack rather than linking it, so
  # autoPatchelfHook cannot see any of this and the RPATH alone is not
  # enough. The full set, from the .so names in the binary: libEGL,
  # libvulkan, libwayland-client, libwayland-egl, libxcb, libxkbcommon,
  # libxkbcommon-x11. fontconfig/freetype are statically linked, so they
  # are deliberately absent. The Vulkan ICD itself comes from the system
  # driver via vulkan-loader's /run/opengl-driver lookup.
  #
  # PATH carries herdr-core because a desktop-launched app gets a minimal
  # PATH, and without it the app shows "Herdr needs herdr-core".
  postFixup = ''
    wrapProgram "$out/bin/herdr-app" \
      --prefix LD_LIBRARY_PATH : "${
        lib.makeLibraryPath [
          vulkan-loader
          libGL
          wayland
          libxkbcommon
          libxcb
        ]
      }" \
      --suffix PATH : "${lib.makeBinPath [ herdr-core ]}"
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "herdr-app";
      exec = "herdr-app";
      icon = "herdr-app";
      desktopName = "Herdr";
      comment = "Run and watch coding agents";
      categories = [
        "Development"
        "Utility"
      ];
      startupWMClass = "herdr-app";
    })
  ];

  meta = {
    description = "Native desktop app for running coding agents";
    homepage = "https://herdr.dev/";
    license = lib.licenses.asl20;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "herdr-app";
  };
})
