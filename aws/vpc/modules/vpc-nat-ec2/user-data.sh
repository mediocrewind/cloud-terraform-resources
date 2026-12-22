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

#updates
apt-get install && apt-get upgrade -y
apt-get update
apt-get install -yq tzdata && ln -fs /usr/share/zoneinfo/Asia/Manila /etc/localtime && dpkg-reconfigure -f noninteractive tzdata

#setup nat configuration
sudo apt update
sudo apt install iptables iptables-persistent -y
sudo echo "net.ipv4.ip_forward=1" | sudo tee /etc/sysctl.d/custom-ip-forwarding.conf > /dev/null
sudo sysctl -p /etc/sysctl.d/custom-ip-forwarding.conf
sudo iptables -t nat -A POSTROUTING -o ens5 -j MASQUERADE
sudo iptables -F FORWARD
sudo netfilter-persistent save
sudo systemctl enable netfilter-persistent
sudo systemctl start netfilter-persistent

--//--
