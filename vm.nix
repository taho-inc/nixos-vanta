# Test machine: the vanta module under a disposable VM. Shared by the
# interactive runner (nixosConfigurations.vm) and the automated smoke check.
{ ... }:

{
  imports = [ ./modules/vanta.nix ];

  services.vanta = {
    enable = true;
    ownerEmail = "owner@example.com";
    keyFile = "/etc/vanta-test-key";
  };

  # A throwaway key: it exercises the conf-writer without registering a real
  # device. Registration will fail; the Nix plumbing won't.
  environment.etc."vanta-test-key".text = "smoke-test-not-a-real-key";

  # Text mode: serial console, no graphics, autologin for interactive poking.
  virtualisation.graphics = false;
  virtualisation.memorySize = 2048;
  services.getty.autologinUser = "root";

  system.stateVersion = "24.05";
}
