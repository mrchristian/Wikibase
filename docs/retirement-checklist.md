# Legacy Server Retirement Checklist (semanticclimate -> tibwiki)

Date: 2026-11-18
Owner: ClimateKG Ops
Scope: retire old semanticclimate infrastructure after cutover to tibwiki hosts.

## Preconditions

1. Confirm canonical deployment scripts point to tibwiki hosts:
   - `scripts/deploy/deploy-dev.sh`
   - `scripts/deploy/deploy-test.sh`
   - `scripts/deploy/deploy-prod.sh`
2. Confirm operational verification passes on new environments:
   - `powershell -File scripts/verify-env-sync.ps1 -ExcludeLocal`
3. Confirm DB parity and application checks are complete for DEV/TEST/PROD on tibwiki domains.
4. Confirm DNS and reverse proxy for tibwiki are stable for at least 7 days.

## DNS Checklist

1. Remove or disable legacy A/AAAA records that point semanticclimate hostnames to retired servers.
2. Verify no production clients depend on legacy semanticclimate hostnames.
3. Keep a dated export of DNS zone records before changes.
4. Lower TTL 24h before retirement if rollback window is needed.
5. After cut, query externally from at least two networks:
   - `nslookup dev-climatekg.tibwiki.io`
   - `nslookup test-climatekg.tibwiki.io`
   - `nslookup climatekg.tibwiki.io`

## Firewall Checklist

1. New TIB hosts: keep only required inbound rules (typically 22 and 80; TLS is terminated upstream).
2. Old servers: block public ingress first, keep SSH temporarily for rollback window.
3. Remove old server rules from cloud firewalls/security groups.
4. Archive firewall configs/screenshots for audit.

## Shutdown Order

1. Freeze writes on old PROD (if still reachable) and notify stakeholders.
2. Disable old PROD public ingress.
3. Validate tibwiki PROD health:
   - Wiki main page 200
   - Query UI 200
   - SPARQL endpoint responds
4. Disable old TEST public ingress.
5. Disable old DEV public ingress.
6. Stop application stack on old PROD, then old TEST, then old DEV:
   - `docker compose -f docker-compose.yml -f docker-compose.<env>.yml down`
7. Keep database/data volumes and disk snapshots for retention period.
8. Power off/deallocate old VMs only after rollback window closes.

## Post-Retirement Validation

1. Run:
   - `powershell -File scripts/verify-env-sync.ps1 -ExcludeLocal`
2. Validate application endpoints:
   - `https://dev-climatekg.tibwiki.io/wiki/Main_Page`
   - `https://test-climatekg.tibwiki.io/wiki/Main_Page`
   - `https://climatekg.tibwiki.io/wiki/Main_Page`
3. Validate query endpoints:
   - `https://dev-climatekg.tibwiki.io/query/`
   - `https://test-climatekg.tibwiki.io/query/`
   - `https://climatekg.tibwiki.io/query/`
4. Validate SPARQL endpoint responses on all environments.

## Rollback Plan

1. Re-enable old server ingress rules.
2. Re-enable legacy DNS records (if retained) with previous values.
3. Bring old stacks up from preserved volumes/snapshots.
4. Broadcast rollback status and incident timeline.

## Evidence to Archive

1. `git diff`/commit showing cutover changes.
2. `verify-env-sync` output before and after retirement.
3. DNS before/after exports.
4. Firewall before/after rule snapshots.
5. VM snapshot IDs and retention expiry dates.
