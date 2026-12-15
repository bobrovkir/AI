#!/usr/bin/env bash
# Edge VM security hardening script (Debian / Ubuntu).
# Applies SSH hardening, forced-command monitoring key, fail2ban, and nftables
# with an automatic 180-second firewall rollback timer to prevent admin lockout.
#
# Usage:
#   WATCH_PUB="ssh-ed25519 AAAA..." ADMIN_IPS="198.51.100.10, 203.0.113.20" \
#   SSH_NETS="198.51.100.10, 203.0.113.0/24" WATCH_SRC_IP="198.51.100.10" \
#   bash vm_hardening.sh
#
# Cancel safety rollback after verifying a fresh SSH login:
#   systemctl stop fw-rollback.timer
set -euo pipefail

WATCH_PUB="${WATCH_PUB:?Set WATCH_PUB to the watchdog SSH public key}"
WATCH_SRC_IP="${WATCH_SRC_IP:?Set WATCH_SRC_IP (e.g. 198.51.100.10)}"
ADMIN_IPS="${ADMIN_IPS:?Set ADMIN_IPS for fail2ban ignoreip}"
SSH_NETS="${SSH_NETS:?Set SSH_NETS allowed for TCP/22}"

# --- 1. SSH daemon hardening ---
cat > /etc/ssh/sshd_config.d/10-hardening.conf <<'EOF'
PermitRootLogin prohibit-password
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
LoginGraceTime 20
X11Forwarding no
AllowTcpForwarding no
AllowAgentForwarding no
PermitTunnel no
EOF
sshd -t && systemctl reload ssh

# --- 2. Forced-command monitoring key (least privilege) ---
mkdir -p /var/lib/sec-watchdog && chmod 700 /var/lib/sec-watchdog
grep -v 'sec-watchdog' /root/.ssh/authorized_keys > /root/.ssh/ak.new || true
echo "restrict,from=\"${WATCH_SRC_IP}\",command=\"/usr/local/sbin/sec-watchdog\" ${WATCH_PUB}" >> /root/.ssh/ak.new
install -m 0600 /root/.ssh/ak.new /root/.ssh/authorized_keys
rm -f /root/.ssh/ak.new

# --- 3. Unattended security upgrades (auto-reboot at 01:00 UTC when required) ---
printf '%s\n' \
  'Unattended-Upgrade::Automatic-Reboot "true";' \
  'Unattended-Upgrade::Automatic-Reboot-Time "01:00";' \
  > /etc/apt/apt.conf.d/52unattended-reboot

# --- 4. fail2ban: SSH + 4xx-only nginx scanner protection ---
if [ -f /tmp/nginx-scanner.conf ]; then
  sed 's/\r$//' /tmp/nginx-scanner.conf > /etc/fail2ban/filter.d/nginx-scanner.conf
fi

cat > /etc/fail2ban/jail.local <<EOF
[DEFAULT]
banaction = nftables-multiport
banaction_allports = nftables-allports
backend = systemd
ignoreip = 127.0.0.1/8 ::1 ${ADMIN_IPS//,/}
bantime = 1h
findtime = 10m
maxretry = 5

[sshd]
enabled = true
maxretry = 3

[nginx-scanner]
enabled = true
backend = auto
port = http,https
logpath = /var/log/nginx/access.log
maxretry = 10
findtime = 10m
bantime = 1d
EOF
fail2ban-client -t >/dev/null && systemctl restart fail2ban

# --- 5. nftables: strict ingress & egress with 180s auto-rollback ---
cat > /etc/nftables.conf <<EOF
#!/usr/sbin/nft -f
flush ruleset
table inet filter {
  set admin4 { type ipv4_addr; flags interval; elements = { ${SSH_NETS} } }

  chain input {
    type filter hook input priority filter; policy drop;
    ct state established,related accept
    ct state invalid drop
    iif lo accept
    meta l4proto { icmp, ipv6-icmp } limit rate 20/second accept
    tcp dport { 80, 443 } accept
    ip saddr @admin4 tcp dport 22 accept
  }

  chain forward { type filter hook forward priority filter; policy drop; }

  chain output {
    type filter hook output priority filter; policy drop;
    ct state established,related accept
    # Drop invalid/late ACK+PSH+FIN packets from nginx to abrupt-close clients
    # so conntrack does not misclassify them as outbound intrusion attempts.
    ct state invalid drop
    oif lo accept
    tcp sport { 22, 80, 443 } tcp flags & (syn | ack) != syn accept
    meta l4proto { icmp, ipv6-icmp } accept
    udp dport { 53, 67, 123 } accept
    tcp dport { 53, 80, 443 } accept
    limit rate 6/minute log prefix "nft-out-drop "
  }
}
EOF

nft -c -f /etc/nftables.conf
systemctl stop fw-rollback.timer 2>/dev/null || true
systemd-run --quiet --on-active=180 --unit=fw-rollback /usr/sbin/nft flush ruleset
systemctl restart nftables
systemctl restart fail2ban  # Re-create fail2ban nftables chains after ruleset flush

echo "HARDENING_APPLIED (verify SSH in new terminal, then run: systemctl stop fw-rollback.timer)"
