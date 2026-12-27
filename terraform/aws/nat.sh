#!/bin/bash
set -euo pipefail

# EIP 연결 후 패키지 저장소에 접근할 수 있다.
for attempt in {1..20}; do
  if dnf -y install iptables-services; then break; fi
  sleep 5
done
rpm -q iptables-services
echo 'net.ipv4.ip_forward = 1' > /etc/sysctl.d/90-baroborrow-nat.conf
sysctl -p /etc/sysctl.d/90-baroborrow-nat.conf
device=$(ip -4 route show default | awk 'NR==1 {print $5}')
test -n "$device"
iptables -t nat -A POSTROUTING -o "$device" -j MASQUERADE
iptables -P FORWARD ACCEPT
iptables-save > /etc/sysconfig/iptables
systemctl enable --now iptables
