Content-Type: multipart/mixed; boundary="//"
MIME-Version: 1.0

--//
Content-Type: text/cloud-config; charset="us-ascii"
MIME-Version: 1.0
Content-Transfer-Encoding: 7bit
Content-Disposition: attachment; filename="cloud-config.txt"

#cloud-config
repo_upgrade: none

--//
Content-Type: text/x-shellscript; charset="us-ascii"
MIME-Version: 1.0
Content-Transfer-Encoding: 7bit
Content-Disposition: attachment; filename="userdata.txt"

#!/bin/bash
set -e

apt-get update
apt-get upgrade -y
apt-get install -yq tzdata && \
ln -fs /usr/share/zoneinfo/Asia/Manila /etc/localtime && \
dpkg-reconfigure -f noninteractive tzdata

export DEBIAN_FRONTEND=noninteractive
apt-get install iptables iptables-persistent -y
echo "net.ipv4.ip_forward=1" > /etc/sysctl.d/custom-ip-forwarding.conf
sysctl -p /etc/sysctl.d/custom-ip-forwarding.conf
iptables -t nat -A POSTROUTING -o ens5 -j MASQUERADE
iptables -F FORWARD
netfilter-persistent save
systemctl enable netfilter-persistent
systemctl start netfilter-persistent

--//--
