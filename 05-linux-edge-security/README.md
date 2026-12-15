# 05 — Linux Edge VM Security Hardening & Safe Rollback

Battle-tested hardening template for internet-facing Debian/Ubuntu VMs (`vm_hardening.sh`) + `fail2ban` scanner filter (`nginx-scanner.conf`):

## Engineering Highlights

1. **Zero-Lockout Firewall Deployment:** Uses `systemd-run --on-active=180` to automatically flush `nftables` after 3 minutes if the operator loses SSH connectivity, then cancels the timer once a new SSH session is verified.
2. **Strict Egress Filtering + Conntrack Fix:** Outbound traffic is allowlisted strictly to DNS/DHCP/NTP/HTTP/HTTPS; blocked outbound connections are logged (`nft-out-drop`) and alerted to Telegram. Includes a real-world fix for `ACK/PSH/FIN` packets from Nginx (`sport 80/443`) to clients that abruptly closed TCP connections — preventing false-positive "outbound intrusion" alerts.
3. **False-Positive-Free `fail2ban` Scanner Filter (`nginx-scanner.conf`):** Matches **only `4xx` responses** on non-GET/HEAD methods or typical vulnerability-scanner paths (`.env`, `.git`, `wp-login`, `phpmyadmin`, `../`). Legitimate `200/304` application assets (even ones containing words like `shell` in `/styles/app-shell.css`) are never banned.
4. **Forced-Command Watchdog Key:** Dedicated SSH monitoring key restricted via `restrict,from="...",command="/usr/local/sbin/sec-watchdog"` in `authorized_keys`.

## Files

* [`vm_hardening.sh`](vm_hardening.sh) — Sanitized SSH, `nftables` ingress/egress, `fail2ban`, and unattended-upgrades bootstrapper.
* [`nginx-scanner.conf`](nginx-scanner.conf) — Production `fail2ban` filter matching 4xx scanner probes only.
