{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
}:

# The agent ships as an amd64 .deb of static Go binaries plus one dynamic
# glibc binary (osqueryd). We extract the payload into the store and let
# autoPatchelfHook fix osqueryd's interpreter and rpath. See docs/agent-anatomy.md.

stdenv.mkDerivation (finalAttrs: {
  pname = "vanta-agent";
  version = "2.17.2";

  src = fetchurl {
    url = "https://agent-downloads.vanta.com/targets/versions/${finalAttrs.version}/vanta-amd64.deb";
    hash = "sha256-m6MVokFcOm5aTwh7zQ1CaOAWvLmZx8fw5ZQzbLFj9tM=";
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
  ];

  # osqueryd's NEEDED libs (libc/libm/libdl/libresolv/librt/libpthread) all
  # live in the glibc that stdenv already provides; autoPatchelfHook resolves
  # them without extra buildInputs.

  unpackPhase = ''
    runHook preUnpack
    dpkg-deb -x "$src" .
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall
    install -Dm0755 -t "$out/libexec/vanta" \
      var/vanta/metalauncher \
      var/vanta/launcher \
      var/vanta/osqueryd \
      var/vanta/osquery-vanta.ext \
      var/vanta/vanta-cli
    install -Dm0644 var/vanta/cert.pem "$out/libexec/vanta/cert.pem"
    runHook postInstall
  '';

  meta = {
    description = "Vanta security monitoring agent (Kolide Launcher + osquery)";
    homepage = "https://vanta.com";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    license = lib.licenses.unfree;
  };
})
