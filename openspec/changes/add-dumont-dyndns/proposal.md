# Proposal

## Why

The home connection has no static IPv4 address, and the Speedport's WireGuard server hands out client configs with
the WAN address of the moment as endpoint. After the next address change every VPN client points nowhere, and that
cannot be repaired from outside. The router's own DynDNS client cannot talk to the DNS provider that already hosts
the family domain, so a host on the LAN has to keep one public name pointed at the current address.

## What Changes

- **DynDNS updater on dumont:** a small script, run by a systemd timer every 5 minutes, that learns the public IPv4
  address from an HTTPS echo service and keeps one A record in a Hetzner Console DNS zone equal to it (Hetzner Cloud
  API, `zones/…/rrsets`). It writes only when the published address differs, creates the record if it is missing, and
  writes nothing when in doubt.
- **Three new entries in `secrets/dumont.yaml`:** the API token, the zone name and the record name. The real public
  name, the WAN address and the VPN port never appear in this public repo; docs and commits say "the DynDNS name".
- **Accepted risk, recorded in design.md:** Hetzner API tokens are scoped to a whole project, so the token on dumont
  can change every zone in the DNS-only project, mail records included. The tighter alternatives were examined and
  are not available or were declined.
- **Runbook** `docs/runbooks/dumont-dyndns.md`: checking status, running by hand, rotating the token, what each
  failure means.
- **Out of scope:** AAAA records, failure notifications (planned later for the whole fleet), cleaning up stale
  records in the zone, mail DNS (DKIM/DMARC), the VPN server and client configuration themselves.

## Capabilities

### New Capabilities
- `dynamic-dns`: keeping a public DNS name pointed at the home connection's current public address, including when
  it updates, what it refuses to publish and how it behaves on failure.

### Modified Capabilities

None.

## Impact

- **Code:** new `system/hosts/dumont/modules/dyndns.nix` (auto-discovered); no change to shared modules, other hosts
  or the deploy app.
- **Secrets:** `secrets/dumont.yaml` gains three keys. They must exist before dumont's system builds, because
  sops-nix validates declared keys at build time.
- **External systems:** Hetzner Cloud API (`api.hetzner.cloud`), the zone's authoritative name servers, and two
  German-hosted echo services (`ipv4.nsupdate.info`, `ip.anysrc.net`). dumont makes one outbound HTTPS request and
  one DNS query every 5 minutes; no inbound port is opened.
- **Docs:** new runbook, one line for dumont's role in `docs/hosts.md`.
- **Operator steps:** create the token, edit the secrets file, deploy dumont, switch the VPN clients' endpoint to
  the name.
