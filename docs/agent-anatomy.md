# Vanta Linux agent anatomy

As discovered from inspecting the official `vanta-amd64.deb` v2.17.2 package, the agent is **Kolide Launcher + osquery** with a thin supervisor.

## Source

- `.deb` URL: `https://agent-downloads.vanta.com/targets/versions/<version>/vanta-amd64.deb`
- amd64 only; no aarch64 build published.

## Payload (`data.tar.gz` → `/var/vanta/`)

| File | Linkage | Role |
|------|---------|------|
| `metalauncher` | static Go | supervisor; the `ExecStart` target |
| `launcher` | static Go | Kolide launcher |
| `vanta-cli` | static Go | CLI (`check-registration`, etc.) |
| `osquery-vanta.ext` | static Go | osquery extension |
| `osqueryd` | **dynamic** (glibc) | osquery daemon — needs `autoPatchelfHook` |
| `cert.pem` | data | pinned cert |

`osqueryd` NEEDED: libdl, libresolv, librt, libm, libpthread, libc — all glibc. Interpreter `/lib64/ld-linux-x86-64.so.2`. That's the only patch the port requires.

## Hardcoded paths (the binding constraint)

`metalauncher` and `launcher` hardcode the absolute path `/var/vanta/` and read config from `/etc/vanta.conf`. A NixOS port therefore cannot run a bare store binary — it must materialize the binaries under `/var/vanta/` (as real copies, not symlinks; see the permission self-check below) and leave the dir writable for osquery's runtime DB (`osquery.db`).

TLS verification uses `/etc/ssl/certs/ca-certificates.crt` — present by default on NixOS.

## Config (`/etc/vanta.conf`, mode 600, root:root)

Written by the `.deb` postinst from env vars:

```json
{"ACTIVATION_REQUESTED_NONCE":<epoch_ms>,"AGENT_KEY":"<key>","OWNER_EMAIL":"<email>","REGION":"<us|eu|aus>","NEEDS_OWNER":true}
```

The nonce is set once at activation; re-writing it re-requests activation, so generate the conf only when the key isn't already present.

## Launcher permission self-check

Before spawning the inner `launcher`, `metalauncher` rejects the binary with
`error="file is writable by non-root"` if it's group/world-writable. A tmpfiles
symlink (`lrwxrwxrwx`, and resolving into the group-writable `/nix/store`) trips
this. Fix: place real `root:root 0755` copies in `/var/vanta`, not symlinks —
removing both the symlink mode and any `/nix/store` component from the resolved
path. (Related string: `%s needs stronger permissions: unwritable by non-owners`,
the same check applied to `/etc/vanta.conf`.)

## Runtime behavior (verified in the VM)

The full tree boots clean on NixOS — no FHS or missing-library errors:
`metalauncher → launcher → osqueryd → osquery-vanta.ext`. launcher redirects its
own logs to `/var/vanta/log/<date>`; osquery state lives in `/var/vanta`
(`osquery.db`, `osquery.em` socket, `extensions.load`). osquery enrolls over TLS
against `osquery.vanta.com:443` (`host_identifier=uuid`, certs from
`/var/vanta/cert.pem`). Registration therefore needs outbound 443 to
`osquery.vanta.com`; the offline VM gets only DNS/connect timeouts, which is the
sole reason it stays unregistered.

Open: osquery *table* coverage on NixOS (e.g. no `deb_packages`/`rpm_packages`)
— a data-quality question answerable only against Vanta's live compliance checks.

## Service (upstream systemd unit)

```
ExecStart=/var/vanta/metalauncher
Restart=on-failure
KillMode=control-group
KillSignal=SIGTERM
After=network.service syslog.service
```

Runs as root, unsandboxed.
