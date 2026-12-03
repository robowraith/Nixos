# Design

## Context

See proposal.md for the motivation. Facts that shape the design:

- The zone is hosted in the Hetzner Console. Its API is the Hetzner Cloud API (`https://api.hetzner.cloud/v1`); the
  old DNS API was shut down in 2026-05. Checked against Hetzner's published OpenAPI spec on 2026-12-02:
  - `GET /zones/{zone}/rrsets/{name}/A` reads an RRSet. The answer for a missing RRSet is expected to be 404
    `not_found`; that is confirmed with the real token in task 1.1 before the script relies on it.
  - `POST /zones/{zone}/rrsets` creates one from `name`, `type`, `ttl` (minimum 60) and `records: [{value}]`.
  - `POST /zones/{zone}/rrsets/{name}/A/actions/set_records` overwrites the records and leaves the TTL alone.
  - Authentication is a bearer token. Tokens belong to one project and are read or read+write for all of it.
- The zone sits in a project that holds only DNS zones; the VPS lives in a different project.
- dumont is always on, wired to the router, already holds a per-host sops identity and can reach the internet. Its
  resolver is its own Pi-hole with a public fallback.
- The repo is public. The internal domain is already in it; the public zone and the DynDNS name are not.
- Nothing in the repo sends notifications yet.

## Goals / Non-Goals

**Goals:**
- A wrong or stale address is corrected within about 6 minutes (5 minute interval + 60 second TTL).
- A broken echo service, name server or API can never make the updater publish something implausible.
- The token is readable only by the updater's own service.

**Non-Goals:**
- IPv6. dumont does not know the router's WAN IPv6 address, and a wrong AAAA would break clients that prefer IPv6.
- Managing any other record, or the TTL of a record that already exists with a different TTL.
- Alerting. A failed run is visible in the journal and `systemctl --failed` only.

## Decisions

### D1: The updater runs on dumont
The Speedport's DynDNS menu speaks only the classic DynDNS protocol and cannot call a bearer-token JSON API. The
desktops are not always on, and the laptop is often in foreign networks where it would publish the wrong address.
wintermute would work but is due for its own migration.

### D2: A project-wide read+write token on dumont (accepted risk)
A compromised dumont could rewrite every record of every zone in the DNS project, which is enough to redirect mail
or obtain certificates for the domain. It cannot touch servers, because the zones were moved into a project of their
own. Alternatives examined:

| Alternative | Outcome |
|---|---|
| Own zone for the subdomain in its own project, delegated by NS | The Hetzner Console rejects a subdomain as zone name |
| CNAME to a deSEC name with a per-record token | deSEC is not accepting registrations |
| Token on the VPS, dumont triggers it through a forced-command SSH key | Declined: the VPS's mail role is moving away, and it is not managed from this repo |
| CNAME to another free DynDNS provider | Declined: VPN access would depend on a free third-party service |

### D3: Public address from HTTPS echo services hosted in Germany
Primary `https://ipv4.nsupdate.info/myip`, fallback `https://ip.anysrc.net/plain`; both returned the bare address
when tested. The fallback is used only when the primary gives no plausible answer; the two are not compared.
Requests force IPv4 and HTTPS and have a short timeout. Reading the address from the Speedport was rejected: its web
interface needs a login and is not a stable API.

An echo service is trusted for the value it returns. The plausibility filter (spec: "Only a plausible public
address is published") stops garbage, not a deliberately wrong public address. The damage of that is limited to
the VPN being unreachable: the WireGuard handshake fails against any host without the server's key.

### D4: "Did it change?" is answered by DNS, "create or overwrite?" by the API
Each run asks the zone's authoritative name servers directly (no recursion, not dumont's own resolver) for the A
record and compares it with the echoed address. That needs no token, so the API is contacted only when something
has to change.

- The name server list comes from an NS lookup of the zone, so no provider host name is hard-coded. The servers are
  tried in turn until one gives a definite answer.
- Only NOERROR and NXDOMAIN count as definite. A timeout, SERVFAIL or REFUSED fails the run without a write;
  otherwise an unreachable name server would look like a missing record.
- When DNS says "different or missing", the API decides the write: RRSet exists → `set_records`; the exact
  "missing" answer confirmed in task 1.1 → create with TTL 60. This keeps a just-written record that has not
  reached the name servers yet from causing a failed create.
- Every other non-2xx API status fails the run without a write.

Asking the API on every run instead was rejected: it would use the token 288 times a day for a value that changes
perhaps once a month.

### D5: A shell script packaged with `writeShellApplication`
About 60 lines of bash with `curl`, `jq` and `dig` as declared runtime inputs; the build runs shellcheck over it.
ddclient was rejected: support for the new Hetzner API is not documented, and its address sources and checks are
harder to constrain.

### D6: Secrets as systemd credentials, service with a dynamic user
Three sops secrets (token, zone name, record name) stay root-owned and are passed with `LoadCredential`; the
service runs with `DynamicUser` and the usual sandboxing (no new privileges, read-only system, private tmp, address
families limited to IP). This is the only delivery mechanism; no environment file and no `sops.templates` entry.
The token reaches curl through a config read from standard input, so it never appears in a command line. The script
logs the action and the HTTP status, never request headers.

### D7: Timer, not a long-running service
`OnBootSec` of a few minutes plus `OnUnitActiveSec=5min`, service ordered after `network-online.target`. A failed
run does not stop the timer. The unit is not added to the deploy app's health checks, so a provider outage cannot
make a Pi-hole deploy roll back.

## Risks / Trade-offs

- [Token reach, see D2] → Zones isolated in a server-free project; token readable only through the unit's
  credentials; rotation steps in the runbook.
- [A permanent failure goes unnoticed until the VPN is needed after an address change] → Accepted for now; the
  runbook says how to check, and fleet-wide alerting is a planned follow-up.
- [Hetzner changes the API] → Calls are confined to one script; a failing run is loud in the journal.
- [Both echo services are hosted at Hetzner] → If Hetzner is down the DNS API is down as well, so this adds no
  failure mode of its own.
- [Pi-hole blocks its own updater: dumont resolves through its own blocklists, and address-echo hosts are the kind
  of name such lists pick up] → The two echo hosts and the API host go on the declarative allowlist.
- [Negative caching] → Resolvers that asked for the name while it did not exist may cache that for up to an hour
  (the zone's SOA minimum). Only affects the first hour after the record is created.
- [The previous address is reassigned to another customer before the update] → At most about 6 minutes; VPN clients
  cannot complete a handshake with a foreign host.

## Migration Plan

1. Operator creates the token and adds the three keys to `secrets/dumont.yaml`.
2. Module and runbook land on `main`; `nix flake check` and a build of dumont's toplevel pass.
3. Operator pushes and deploys dumont, then starts the service once by hand; the record appears.
4. Operator changes the endpoint host in each VPN client to the DynDNS name (port unchanged).

Rollback: remove the module and deploy, revoke the token in the Hetzner Console, delete the three sops keys. The
record keeps its last value until deleted by hand.
