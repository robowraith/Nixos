# Tasks

Tasks marked **(user)** need the Hetzner Console, sops, sudo or the phone. The assistant prints the exact command or
steps and waits for the result. Everything else is repo work plus read-only checks (`nix build`, `nix flake check`,
`dig`, `ssh … systemctl status`). No file, commit message or log pasted into the repo may contain the real zone
name, the DynDNS host name, the WAN address or the VPN port.

## 1. Token and secrets

- [x] 1.1 **(user)** Create an API token with read+write permission in the Hetzner Console project that holds only
  the DNS zones. Verify with `GET https://api.hetzner.cloud/v1/zones/<zone>` using the token: status 200 and
  `"mode": "primary"` in the answer. Also `GET …/zones/<zone>/rrsets/<record>/A` while the record does not exist
  and report the HTTP status and the error `code` (no body, no token), so D4's "missing" answer is confirmed.
  Result 2026-12-03: zone GET 200 with `"mode": "primary"`; RRSet GET on the missing record 404 with code
  `not_found`.
- [x] 1.2 **(user)** Add `dyndns_token`, `dyndns_zone` (zone name, no trailing dot) and `dyndns_record` (the label
  below the zone, lower case) with `sops secrets/dumont.yaml`. Verify with
  `grep -E '^dyndns_(token|zone|record):' secrets/dumont.yaml` (key names are clear text, values stay encrypted;
  never decrypt the file in a logged session) and that `git diff --stat` shows only that file changed.
  Result 2026-12-03: all three keys present and encrypted, only `secrets/dumont.yaml` changed.

## 2. Updater module

- [x] 2.1 Add `system/hosts/dumont/modules/dyndns.nix` with the script (D3, D4, D5): echo lookup with fallback,
  plausibility filter, authoritative comparison with rcode check, API read then create or `set_records`. `git add`
  the new file first (flakes ignore untracked files). Verify that the package builds, which includes shellcheck.
  Result 2026-12-03: script body lives beside the module as `dyndns.sh` (read with `builtins.readFile`, no Nix
  escaping of `${…}`); package builds, shellcheck clean. Dry run with an invalid token: NXDOMAIN → API read → 401,
  exit 1, no write.
- [x] 2.2 Exercise the script's pure parts before wiring it up: run the plausibility filter against `192.168.1.1`,
  `100.64.0.1`, `127.0.0.1`, `169.254.1.1`, `256.1.1.1`, an HTML snippet and an empty string (all rejected) and
  against a public address (accepted). Verify by the exit status of each case and note the result in this task.
  Result 2026-12-03, via `dumont-dyndns check-ip` of the built package: all seven listed cases exit 1, as do
  `10.0.0.1`, `172.16.5.5`, `224.0.0.1`, `192.0.2.1`, `08.8.8.8`, an address with trailing space and a two-line
  answer; `9.9.9.9` and `1.1.1.1` exit 0.
- [x] 2.3 Add the sops secrets, the service (D6: `DynamicUser`, `LoadCredential`, sandboxing, token via curl config
  on stdin) and the timer (D7). Verify with `nix build .#nixosConfigurations.dumont.config.system.build.toplevel`
  and `nix flake check`, and that `systemd-analyze security` on the built unit file reports no exposure worse than
  "OK".
  Result 2026-12-03: toplevel builds, `nix flake check` passes, `systemd-analyze security --offline` 1.1 OK.
  Script also ran under the seccomp filter and `RestrictAddressFamilies` in a transient user unit. Note: on a
  deploy without reboot `OnBootSec` has already elapsed, so the timer starts the first run right at activation.
- [x] 2.4 Add `ipv4.nsupdate.info`, `ip.anysrc.net` and `api.hetzner.cloud` to
  `system/hosts/dumont/modules/pihole-allowlist.txt`, so a blocklist can never stop dumont's own updater. Verify
  that the entries are in the built Pi-hole configuration and, after task 4.1, that all three resolve at dumont.
  Result 2026-12-03: entries are in the built allowlist store file; all three resolve at dumont (`getent ahostsv4`).

## 3. Documentation

- [x] 3.1 Write `docs/runbooks/dumont-dyndns.md`: check status (`systemctl status`, `journalctl -u`, timer list),
  run by hand, compare published and real address, rotate the token, meaning of each failure message. Verify that
  every command in it runs as written against dumont after task 4.2.
  Drafted 2026-12-03. Run as written against `f79a545` on 2026-12-03: timer list, status, journal, address
  comparison and `check-ip` work. The journal commands lost `sudo` and gained `--no-pager` (yori may read the
  journal; the pager breaks over ssh). The user ran `sudo systemctl start dyndns.service` the same evening:
  off-schedule run in the journal, `unchanged`.
- [x] 3.2 Add the DynDNS role to dumont's entry in `docs/hosts.md`. Verify that
  `git grep` for the DynDNS host name finds nothing in the repo.
  Result 2026-12-03: role added, no match for the host name. The zone name alone was public before this change;
  the user decided on 2026-12-03 that only the label is secret (spec scenario "Repository search" reworded).

## 4. Deploy and cutover

- [x] 4.1 **(user)** Commit with prefix `add-dumont-dyndns:`, push, and run `nix run .#deploy-dumont`. Verify that
  all health checks pass and the generation becomes the boot default.
  Result 2026-12-03: `3944ec9` deployed, live revision matches. The timer fired at activation and the journal shows
  `created … HTTP 201`, so the system-only sandbox settings work.
  Found 2026-12-03: `dyndns_record` held the full name, so the record was created one zone too deep and every run
  reported `unchanged`. Script now refuses a record name that ends in the zone. Open: fix the sops value, delete
  the stray record in the Console, deploy again.
  Done 2026-12-03: sops value corrected, stray record deleted, `f79a545` deployed.
- [x] 4.2 **(user)** Start the service once by hand on dumont. Verify that the journal shows a created record, that
  a query to an authoritative name server returns the current public address with TTL 60, and that the journal
  contains no token.
  Result 2026-12-03: not started by hand; the timer run at activation of `f79a545` logged `created … HTTP 201`.
  An authoritative name server answers with the current public address, TTL 60. The wrongly placed name no
  longer resolves. No token-like string or auth header in the day's journal.
- [x] 4.3 Start the service a second time. Verify that the journal reports "unchanged" and no API call.
  Result 2026-12-03: the next timer run logged only `unchanged: … is published`; that path ends before any API
  call.
- [x] 4.4 Verify the timer: `systemctl list-timers` on dumont shows the next run within 5 minutes, and a later look
  at the journal shows runs 5 minutes apart.
  Result 2026-12-03: next run always within 5 minutes; runs at 23:30 and 23:35, about 5 minutes apart before
  that as well (plus the configured jitter).
- [x] 4.5 **(user)** Change the endpoint host in each VPN client to the DynDNS name, keeping the port. Verify from
  mobile data that the tunnel connects and a LAN host answers.
  Result 2026-12-04: the user changed the endpoint to the DynDNS name and reports that the VPN client works.
- [x] 4.6 **(user)** Failure path, without touching the real record: run the deployed script once in a transient
  unit (`systemd-run` with `DynamicUser`) whose credentials are the real zone, an unused throwaway label as record
  name and an invalid token. Verify that the run exits non-zero, the journal shows the API's 401 without the token,
  the throwaway label still does not resolve, and the regular timer keeps running.
  Result 2026-12-04: transient unit exited 1 with `API read failed: HTTP 401 unauthorized; record left untouched`,
  no token in its journal. The throwaway label is NXDOMAIN at an authoritative name server, the real record still
  matches the public address, the regular timer ran on schedule before and after.

## Workflow follow-up

- Archive the change once 4.5 has held through at least one real address change.
- Separate topics, not part of this change: failure notifications for the fleet, cleaning up stale records in the
  zone, mail DNS.
