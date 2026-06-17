{
  description = "NixOS packaging of the Vanta security monitoring agent";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # The agent is unfree; the test framework freezes nixpkgs.config, so the
      # allowance must ride in on the calling pkgs rather than the node.
      pkgsUnfree = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };
    in
    {
      packages.${system} = {
        vanta = pkgs.callPackage ./pkgs/vanta { };
        default = self.packages.${system}.vanta;
      };

      nixosModules.vanta = import ./modules/vanta.nix;
      nixosModules.default = self.nixosModules.vanta;

      # Disposable VM running the module. Launch interactively in text mode:
      #   nix build .#nixosConfigurations.vm.config.system.build.vm
      #   ./result/bin/run-nixos-vm   (login: root, no password)
      nixosConfigurations.vm = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          ./vm.nix
          { nixpkgs.config.allowUnfree = true; }
        ];
      };

      # Headless smoke check: boots the VM and asserts the Nix plumbing.
      #   nix build .#checks.x86_64-linux.vm-smoke -L
      checks.${system}.vm-smoke = pkgsUnfree.testers.runNixOSTest {
        name = "vanta-vm-smoke";
        nodes.machine = ./vm.nix;
        testScript = ''
          machine.start()
          machine.wait_for_unit("multi-user.target")

          # Binaries copied to the hardcoded /var/vanta as real root-owned files
          # (not symlinks) so metalauncher's "writable by non-root" check passes.
          machine.succeed("test -f /var/vanta/metalauncher")
          machine.succeed("test -f /var/vanta/osqueryd")
          machine.succeed("test -f /var/vanta/cert.pem")
          for b in ["metalauncher", "launcher", "osqueryd"]:
              assert machine.succeed(f"stat -c %U /var/vanta/{b}").strip() == "root"
              assert machine.succeed(f"stat -c %a /var/vanta/{b}").strip() == "755"

          # Patched osqueryd executes on the Nix glibc interpreter.
          machine.succeed("/var/vanta/osqueryd --version")

          # Conf-writer rendered /etc/vanta.conf from the keyFile at mode 600.
          machine.wait_until_succeeds("test -f /etc/vanta.conf", timeout=30)
          machine.succeed("grep -qF smoke-test-not-a-real-key /etc/vanta.conf")
          machine.succeed("grep -qF owner@example.com /etc/vanta.conf")
          perm = machine.succeed("stat -c %a /etc/vanta.conf").strip()
          assert perm == "600", f"/etc/vanta.conf perms {perm}, expected 600"

          # The supervisor must bring up the full tree — launcher then osqueryd —
          # proving the permission fix and the patched osqueryd hold at runtime.
          machine.wait_until_succeeds("pgrep -x launcher", timeout=30)
          machine.wait_until_succeeds("pgrep -x osqueryd", timeout=60)
        '';
      };
    };
}
