{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.vanta;

  # metalauncher/launcher hardcode the absolute path /var/vanta, so the binaries
  # must live there. metalauncher rejects group/world-writable binaries ("file is
  # writable by non-root"), which rules out symlinks into the group-writable Nix
  # store: we copy real root:root files instead. Re-copy only on package change,
  # tracked by a stamp. See docs/agent-anatomy.md.
  syncBinaries = pkgs.writeShellApplication {
    name = "vanta-sync-binaries";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      src=${cfg.package}/libexec/vanta
      stamp=/var/vanta/.package

      if [ "$(cat "$stamp" 2>/dev/null)" = "${cfg.package}" ]; then
        exit 0
      fi

      install -m0755 -o root -g root -t /var/vanta \
        "$src/metalauncher" "$src/launcher" "$src/osqueryd" \
        "$src/osquery-vanta.ext" "$src/vanta-cli"
      install -m0644 -o root -g root "$src/cert.pem" /var/vanta/cert.pem
      echo ${cfg.package} > "$stamp"
    '';
  };

  # keyFile wins over the inline key; the inline key necessarily lands in the store.
  readKey =
    if cfg.keyFile != null then
      "key=$(cat ${lib.escapeShellArg (toString cfg.keyFile)})"
    else
      "key=${lib.escapeShellArg cfg.key}";

  # Mirrors the .deb postinst: write /etc/vanta.conf (mode 600) from the secret
  # key and config, but only when the agent key isn't already present — the
  # activation nonce must be set once, not re-requested on every service start.
  writeConf = pkgs.writeShellApplication {
    name = "vanta-write-conf";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = ''
      conf=/etc/vanta.conf
      ${readKey}

      if [ -f "$conf" ] && grep -qF "$key" "$conf"; then
        exit 0
      fi

      nonce=$(date +%s%3N)
      umask 077
      printf '{"ACTIVATION_REQUESTED_NONCE":%s,"AGENT_KEY":"%s","OWNER_EMAIL":"%s","REGION":"%s","NEEDS_OWNER":true}\n' \
        "$nonce" "$key" ${lib.escapeShellArg cfg.ownerEmail} ${lib.escapeShellArg cfg.region} > "$conf"
      chmod 600 "$conf"
      chown root:root "$conf"
    '';
  };
in
{
  options.services.vanta = {
    enable = lib.mkEnableOption "the Vanta security monitoring agent";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../pkgs/vanta { };
      defaultText = lib.literalExpression "pkgs.callPackage ../pkgs/vanta { }";
      description = "The Vanta agent package providing the binaries under libexec/vanta.";
    };

    ownerEmail = lib.mkOption {
      type = lib.types.str;
      example = "you@example.com";
      description = "Email of the device owner, recorded in /etc/vanta.conf.";
    };

    key = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        The Vanta per-domain secret key, inline. Convenient but lands in the
        world-readable Nix store — prefer keyFile. Ignored when keyFile is set.
      '';
    };

    keyFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = ''
        Path to a file containing the Vanta per-domain secret key, read at
        service start so the key never enters the store. Takes precedence over
        key. Populate it by hand (mode 600) or via sops-nix / agenix.
      '';
    };

    region = lib.mkOption {
      type = lib.types.enum [
        "us"
        "eu"
        "aus"
      ];
      default = "us";
      description = "Vanta data region.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = pkgs.stdenv.hostPlatform.system == "x86_64-linux";
        message = "services.vanta only supports x86_64-linux; Vanta publishes no other agent build.";
      }
      {
        assertion = (cfg.key != null) || (cfg.keyFile != null);
        message = "services.vanta requires either services.vanta.key or services.vanta.keyFile.";
      }
    ];

    systemd.tmpfiles.rules = [
      "d /var/vanta 0755 root root -"
    ];

    systemd.services.vanta = {
      description = "Vanta monitoring software";
      after = [
        "network.target"
        "syslog.target"
      ];
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        ExecStartPre = [
          (lib.getExe syncBinaries)
          (lib.getExe writeConf)
        ];
        ExecStart = "/var/vanta/metalauncher";
        Restart = "on-failure";
        KillMode = "control-group";
        KillSignal = "SIGTERM";
        TimeoutStartSec = 0;
      };
    };
  };
}
