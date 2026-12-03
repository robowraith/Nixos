{
  config,
  lib,
  pkgs,
  ...
}: let
  # shellcheck runs over the script as part of the build
  dyndns = pkgs.writeShellApplication {
    name = "dumont-dyndns";
    runtimeInputs = with pkgs; [coreutils curl dig gawk gnugrep gnused jq];
    text = builtins.readFile ./dyndns.sh;
  };
in {
  # ============================================================================
  # DynDNS updater
  # ============================================================================
  # Keeps one public A record equal to the home connection's public IPv4
  # address. Which name that is, and the API token, are only in sops: this
  # repo is public. See openspec/changes/add-dumont-dyndns/design.md and
  # docs/runbooks/dumont-dyndns.md.

  # Root-owned; the service gets copies through LoadCredential. No
  # restartUnits: a changed secret is picked up by the next timer run.
  sops.secrets = lib.genAttrs ["dyndns_token" "dyndns_zone" "dyndns_record"] (_: {});

  systemd.services.dyndns = {
    description = "Point the DynDNS name at the current public IPv4 address";
    # Started by the timer only (no wantedBy), so neither an activation nor
    # the deploy app's health checks depend on the provider being reachable.
    wants = ["network-online.target"];
    after = ["network-online.target"];

    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe dyndns;
      TimeoutStartSec = "2min";

      DynamicUser = true;
      LoadCredential = [
        "token:${config.sops.secrets.dyndns_token.path}"
        "zone:${config.sops.secrets.dyndns_zone.path}"
        "record:${config.sops.secrets.dyndns_record.path}"
      ];

      # Needs outbound HTTPS and DNS, nothing else
      CapabilityBoundingSet = "";
      LockPersonality = true;
      MemoryDenyWriteExecute = true;
      NoNewPrivileges = true;
      PrivateDevices = true;
      PrivateTmp = true;
      PrivateUsers = true;
      ProcSubset = "pid";
      ProtectClock = true;
      ProtectControlGroups = true;
      ProtectHome = true;
      ProtectHostname = true;
      ProtectKernelLogs = true;
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      ProtectProc = "invisible";
      ProtectSystem = "strict";
      RemoveIPC = true;
      RestrictAddressFamilies = ["AF_INET" "AF_INET6"];
      RestrictNamespaces = true;
      RestrictRealtime = true;
      RestrictSUIDSGID = true;
      SystemCallArchitectures = "native";
      SystemCallFilter = ["@system-service" "~@privileged" "~@resources"];
      UMask = "0077";
    };
  };

  systemd.timers.dyndns = {
    wantedBy = ["timers.target"];
    timerConfig = {
      # First check soon after boot, then every 5 minutes whether or not the
      # last run succeeded
      OnBootSec = "2min";
      OnUnitActiveSec = "5min";
      AccuracySec = "30s";
    };
  };
}
