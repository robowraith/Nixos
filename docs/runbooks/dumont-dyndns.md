# DynDNS updater on dumont

dumont keeps one public A record ("the DynDNS name") equal to the home connection's public IPv4 address. A timer
runs `dyndns.service` every 5 minutes; the unit and script are in `system/hosts/dumont/modules/dyndns.nix` and
`dyndns.sh`. The zone, the record name and the API token exist only in `secrets/dumont.yaml` (`dyndns_zone`,
`dyndns_record`, `dyndns_token`). This repo is public: never write the real name, the WAN address or the token into
a file, a commit message or pasted output. Below, `<zone>` and `<record>` stand for the real values.

The updater is not part of the deploy health checks and has no alerting: a broken updater is only noticed here.

## Check status
```
ssh yori@192.168.1.2 systemctl list-timers dyndns.timer      # NEXT is at most 5 min away
ssh yori@192.168.1.2 systemctl status dyndns.service         # "inactive (dead)" + status=0/SUCCESS is the normal state
ssh yori@192.168.1.2 journalctl -u dyndns.service -n 20 --no-pager   # yori may read the journal, no sudo
```
A healthy journal shows one `unchanged: … is published` line per run, and `created:` or `updated:` when the address
changed. The journal contains the WAN address, so do not paste it into the repo.

## Run by hand
```
ssh -t yori@192.168.1.2 sudo systemctl start dyndns.service
ssh yori@192.168.1.2 journalctl -u dyndns.service -n 5 --no-pager
```
`start` returns non-zero when the run failed. The timer keeps its schedule either way.

## Compare published and real address
From a desktop on the home LAN (it leaves through the same connection):
```
curl -4 -s https://ipv4.nsupdate.info/myip; echo
dig +short NS <zone>
dig +short +norecurse @<one of those name servers> <record>.<zone> A
```
Both addresses must be equal. Public resolvers may lag by the TTL (60 s). For the first hour after the record was
created, a resolver that asked before may still answer "no such name" (negative caching).

Whether an address would be accepted by the script's filter:
`ssh yori@192.168.1.2 'sh -c "$(systemctl show -P ExecStart dyndns.service | grep -o "/nix/store/[^ ;]*dumont-dyndns" | head -n 1) check-ip 192.0.2.1; echo \$?"'`
(0 = would be published, 1 = rejected).

## Rotate the token
1. Hetzner Console, the project that holds only the DNS zones → Security → API tokens: create a new read+write
   token.
2. `sops secrets/dumont.yaml`, replace `dyndns_token`. Commit, push, `nix run .#deploy-dumont`.
3. Run by hand (above); the journal must show `unchanged`, `created` or `updated`. `unchanged` does not use the
   token, so to prove the new one works look for the next real update, or test it from a desktop:
   `GET https://api.hetzner.cloud/v1/zones/<zone>` with the token must return 200.
4. Delete the old token in the Console.

The token can change every zone in that project. If dumont may have been compromised, do step 4 first.

## Failure messages
Every failure leaves the record untouched and ends the run as failed (`systemctl --failed` lists the unit until the
next successful run).

| Journal line | Meaning | What to do |
|---|---|---|
| `no usable answer from <url>` | That echo service timed out, or returned something that is not one plausible public IPv4 address. Not a failure on its own if the other service answered | Nothing, unless it repeats for days: then replace the service in `dyndns.sh` |
| `no echo service returned a plausible public address` | Both echo services failed: no internet, DNS on dumont broken, or the connection is behind carrier-grade NAT | Check `dig @192.168.1.2 example.com` and the router's status page |
| `no name servers found for the zone` | The NS lookup for the zone failed (resolver down) or `dyndns_zone` is wrong | Check dumont's DNS; check the zone name in sops |
| `no authoritative name server gave a definite answer` | Every name server timed out or answered SERVFAIL/REFUSED | Provider outage: wait. If it persists, check the zone in the Console |
| `API read failed: HTTP 401 …` | Token revoked, wrong or read from a truncated secret | Rotate the token |
| `API read failed: HTTP 404 …` (not `not_found`) or other status | Zone not in the token's project, or the API changed | Check zone and project in the Console; compare with Hetzner's API docs |
| `API write failed: HTTP 403 …` | The token is read-only | Create a read+write token |
| `API write failed: HTTP 4xx/5xx …` | The API refused the create or update, e.g. another record type (CNAME) exists under that name, or rate limiting | Look at the record in the Console |
| `record name must be the label only, without the zone` | `dyndns_record` holds the full name; the API would create `<record>.<zone>.<zone>` | Put only the label into `secrets/dumont.yaml`; delete a wrongly created record in the Console |
| `… has unexpected characters` | A sops value contains spaces, upper case or a trailing dot | Fix the value in `secrets/dumont.yaml` |

## Remove
Delete `dyndns.nix`, `dyndns.sh` and the three sops keys, deploy, delete the token in the Console. The record keeps
its last value until it is deleted by hand.
