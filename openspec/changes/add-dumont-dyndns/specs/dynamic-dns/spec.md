# Spec Delta

## Purpose

Keeps one public DNS name pointed at the home connection's current public IPv4 address, so that services reached
from outside (the router's VPN server) have a stable endpoint although the provider changes the address.

## ADDED Requirements

### Requirement: Published address follows the public address
dumont SHALL check every 5 minutes whether the A record of the configured DynDNS name equals the home connection's
current public IPv4 address, and SHALL update the record when it differs. It SHALL NOT publish an AAAA record.

#### Scenario: Address changed
- **WHEN** the provider assigns a new public IPv4 address
- **THEN** the authoritative name servers return the new address for the DynDNS name within 10 minutes

#### Scenario: Address unchanged
- **WHEN** a check finds the published address equal to the current public address
- **THEN** dumont makes no call to the DNS provider's API and the run ends successfully

#### Scenario: After a reboot
- **WHEN** dumont has booted and its network is up
- **THEN** the first check runs within 5 minutes without operator action

### Requirement: Record is created when missing
dumont SHALL create the A record with a TTL of 60 seconds when the zone has no A record for the DynDNS name.

#### Scenario: First run
- **WHEN** the authoritative name servers answer NXDOMAIN or an empty NOERROR for the DynDNS name
- **THEN** dumont creates the A record with the current public address and a TTL of 60 seconds

### Requirement: Only a plausible public address is published
dumont SHALL obtain the public address over HTTPS from a primary echo service and SHALL use a second, independent
service only when the primary gives no usable answer. It SHALL publish an answer only if it is a single well-formed
IPv4 address outside the private, carrier-grade NAT, loopback, link-local, multicast and reserved ranges.

#### Scenario: Primary service down
- **WHEN** the primary echo service times out or returns an error
- **THEN** dumont uses the answer of the second service

#### Scenario: Implausible answer
- **WHEN** an echo service returns HTML, an empty body or an address such as `192.168.1.1` or `100.64.0.1`
- **THEN** dumont treats that service as having given no usable answer

### Requirement: No write when in doubt
dumont SHALL leave the record untouched and end the run as failed when it cannot determine the public address, when
it cannot get a definite answer about the published address, or when the provider's API rejects a request. The next
scheduled check SHALL run regardless of earlier failures.

#### Scenario: No echo service usable
- **WHEN** neither echo service returns a plausible address
- **THEN** the record is unchanged, the run is marked failed and the reason is in the journal

#### Scenario: Authoritative servers unreachable
- **WHEN** no authoritative name server returns a definite answer (timeout, SERVFAIL, REFUSED)
- **THEN** dumont does not create or change the record and the run is marked failed

#### Scenario: Token rejected
- **WHEN** the provider's API answers with an authentication or other non-success status
- **THEN** the run is marked failed, the status is in the journal, and the next check runs 5 minutes later

### Requirement: Public name and token stay out of the repository and the logs
The API token, the zone name and the record name SHALL come only from dumont's own sops file. The repository,
including documentation and this change, SHALL NOT contain the real public name or the WAN address. The token SHALL
NOT appear in the journal or in any process's command line.

#### Scenario: Repository search
- **WHEN** the repository is searched for the DynDNS host name (label and zone together)
- **THEN** there is no match; the zone name alone is not secret

#### Scenario: Journal after an update
- **WHEN** a run has updated the record
- **THEN** the journal shows that an update happened but not the token

### Requirement: Updater is isolated from the rest of the host
The updater SHALL run without root privileges under an identity used by nothing else on dumont, and its failure
SHALL NOT affect DNS or DHCP service for the LAN.

#### Scenario: Updater fails permanently
- **WHEN** every run fails, for example because the token was revoked
- **THEN** Pi-hole keeps answering DNS and DHCP and a deploy's health checks still pass
