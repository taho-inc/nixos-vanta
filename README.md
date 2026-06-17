# nixos-vanta

A NixOS package + module for the [Vanta](https://vanta.com) security monitoring
agent, which ships only as a Debian `.deb`. Under the hood the agent is Kolide
Launcher + osquery; see [`docs/agent-anatomy.md`](docs/agent-anatomy.md).

The agent is unfree and `x86_64-linux` only. Consumers must set
`nixpkgs.config.allowUnfree = true` (or an `allowUnfreePredicate` for
`vanta-agent`).

## Usage

Add the flake as an input and import the module:

```nix
{
  inputs.nixos-vanta.url = "github:taho-inc/nixos-vanta";

  # in your nixosSystem modules:
  imports = [ inputs.nixos-vanta.nixosModules.default ];

  services.vanta = {
    enable = true;
    ownerEmail = "you@example.com";
    keyFile = "/etc/vanta-key"; # the per-domain secret
    region = "us"; # or "eu" / "aus"
  };
}
```

## Supplying the key

The per-domain secret is per-customer, so you always provide your own. Pick by
how the secret should live, from quickest to most secure:

- `key = "…"` — inline. One line, but lands plaintext in the world-readable Nix
  store. Fine only if you accept that.
- `keyFile = "/etc/vanta-key"` — a path read at service start; the key never
  enters the store. Place the file yourself at mode 600.
- `keyFile = config.sops.secrets.vanta.path;` — same seam, but the secret lives
  **encrypted** in your repo and is decrypted at activation. Use
  [sops-nix](https://github.com/Mic92/sops-nix) or
  [agenix](https://github.com/ryantm/agenix) when the secret must travel with a
  shared or multi-machine config. Neither is a dependency of this flake.

`keyFile` wins if both are set. The option set in
[`modules/vanta.nix`](modules/vanta.nix) is the full API reference.

## License

This packaging is [MIT licensed](LICENSE). The Vanta agent it downloads is
proprietary and unfree, as marked in the package `meta`.
