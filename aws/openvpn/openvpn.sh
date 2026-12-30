#!/bin/bash
# Description: Deployment Template Configuration for OpenVPN


#VARIABLES ++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++

BASE_DIRECTORY=/home/ubuntu
EASYRSA_DIR=~/easy-rsa
OVPN_NET="192.168.100.0"                               # adjust to required network subnet
OVPN_MASK="255.255.255.0"                              # adjust to required subnet mask
DESTINATION_NETWORK=(
  "172.20.0.0 255.255.0.0"
  "10.0.0.0 255.255.0.0"
  "192.168.0.0 255.255.255.0"
)          # adjust to required destination network
PUBLIC_IP=$(curl -s http://checkip.amazonaws.com)
IFACE=$(ip route get 1.1.1.1 | awk '{print $5; exit}')

#FUNCTIONS ++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++

chkcom() {
  "$@"
  local status=$?
  if [ $status -ne 0 ]; then
    echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
    echo "STOPPED DUE TO ERROR"
    echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
  fi
  return $status
}

install-openvpn() {
  set -e
  echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
  echo "INSTALL OPENVPN AND DEPENDENCIES"
  echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
  sudo apt-get install -yq zip tzdata && sudo ln -fs /usr/share/zoneinfo/Asia/Manila /etc/localtime && sudo dpkg-reconfigure -f noninteractive tzdata
  # iptables non-interactive (avoid prompts)
  export DEBIAN_FRONTEND=noninteractive
  echo iptables-persistent iptables-persistent/autosave_v4 boolean true | sudo debconf-set-selections
  echo iptables-persistent iptables-persistent/autosave_v6 boolean true | sudo debconf-set-selections
  # install packages non-interactively
  sudo apt update
  sudo apt install -y openvpn easy-rsa iptables-persistent curl unzip 
  # enable ip forwarding
  sudo sed -i '/^#net.ipv4.ip_forward=1/c\net.ipv4.ip_forward=1' /etc/sysctl.conf
  sudo sysctl -p
}

setup-ca() { 
  set -e
  echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
  echo "SETUP CERTIFICATE AUTHORITY"
  echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
  # set up easy-rsa
  cd ${BASE_DIRECTORY}
  make-cadir "$EASYRSA_DIR" && cd "$EASYRSA_DIR"
  # - create easy-rsa directory specific
  ./easyrsa init-pki
  # - initializes the Public Key Infrastructure (PKI) directory for Easy-RSA 3.x
  mkdir openvpn-clients
  # - directory for openvpn client configurations 
  # set up certificate-authority, diffie-hellman parameters and tls authentication key
  echo | ./easyrsa build-ca nopass
  # - create certificate authority
  ./easyrsa gen-dh
  # - generates the Diffie-Hellman (DH) parameters, which are necessary for the TLS handshake process in OpenVPN to provide perfect forward secrecy
  ./easyrsa gen-crl
  # - generates the Certificate Revocation List
  openvpn --genkey secret openvpn-shared.key
  # - generate a shared static key for TLS authentication in OpenVPN; enables HMAC-based packet authentication 
  # copy certificates and keys to openvpn configuration directory
  sudo cp pki/ca.crt /etc/openvpn/
  sudo cp pki/dh.pem /etc/openvpn/
  sudo cp pki/crl.pem /etc/openvpn/
  sudo cp openvpn-shared.key /etc/openvpn/
}

setup-server() {
  set -e
  echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
  echo "SETUP OPENVPN SERVER"
  echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
  # setup server certificate  
  cd ${BASE_DIRECTORY}
  cd ${EASYRSA_DIR}              
  ./easyrsa --batch gen-req server nopass <<EOF
server
EOF
  # - generates a certificate signing request (CSR) and private key for a server named server, without password protection on the key
  echo yes | ./easyrsa sign-req server server
  # - sign server certificate request generating issued/server.crt 
  # copy certificates and keys to openvpn configuration directory
  sudo cp pki/issued/server.crt /etc/openvpn/
  sudo cp pki/private/server.key /etc/openvpn/
  # create openvpn server config
  sudo tee /etc/openvpn/server.conf > /dev/null <<EOF
port 1194
proto udp
dev tun
ca ca.crt
cert server.crt
key server.key
dh dh.pem
tls-auth openvpn-shared.key 0
topology subnet
server ${OVPN_NET} ${OVPN_MASK}
ifconfig-pool-persist ipp.txt
$(for network in "${DESTINATION_NETWORK[@]}"; do
    echo "push \"route ${network}\""
done)
keepalive 10 120
data-ciphers AES-256-GCM:AES-128-GCM:AES-256-CBC
data-ciphers-fallback AES-256-CBC
crl-verify crl.pem
auth SHA256
user nobody
group nogroup
persist-key
persist-tun
status openvpn-status.log
log-append /var/log/openvpn.log
verb 3
explicit-exit-notify 1
EOF
  # ---------------------------------------------------------------------------------------------------------
  # setup nat
  sudo iptables -t nat -A POSTROUTING -s ${OVPN_NET}/${OVPN_MASK} -o $IFACE -j MASQUERADE
  sudo netfilter-persistent save
  # ---------------------------------------------------------------------------------------------------------
  # start openvpn service
  sudo systemctl enable openvpn@server
  sudo systemctl start openvpn@server
  # ---------------------------------------------------------------------------------------------------------
  # push "route ${DESTINATION_NETWORK}" 
  #  - dds a route on the client machine for ${DESTINATION_NETWORK}
  #  - use if you do not want to route all Internet traffic through the VPN but want access to specific internal/private networks 
  # push "redirect-gateway def1 bypass-dhcp
  #  - This makes all client Internet traffic go through your EC2 server (VPN gateway).
  # push "dhcp-option DNS 8.8.8.8" 
  #  - push DNS server addresses to the client; prevents DNS leaks by avoiding your local ISP’s DNS servers; ensures name resolution goes through the tunnel too
}

reset-crl() { 
  set -e
  echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
  echo "RESET CERTIFICATE REVOCATION LIST"
  echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
  # set up easy-rsa
  cd ${BASE_DIRECTORY}
  cd ${EASYRSA_DIR}  
  ./easyrsa gen-crl
  sudo cp pki/crl.pem /etc/openvpn/
}

client-create() {
  set -e
  echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
  echo "SETUP OPENVPN CLIENT"
  echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
  printf 'SPECIFY ACCOUNT NAME:'
  read -r reply
  #  create openvpn client account
  cd ${EASYRSA_DIR}
  rm -rf openvpn-clients/$reply
  rm -rf ${EASYRSA_DIR}/pki/issued/$reply.crt
  rm -rf ${EASYRSA_DIR}/pki/reqs/$reply.reqs
  rm -rf ${EASYRSA_DIR}/pki/private/$reply.key
  rm -rf $HOME/$reply.zip
  mkdir openvpn-clients/$reply
  ./easyrsa gen-req $reply <<< $reply
  echo yes | ./easyrsa sign-req client $reply
  cat > openvpn-clients/$reply/$reply.ovpn <<EOF
client
dev tun
proto udp
remote ${PUBLIC_IP} 1194
resolv-retry infinite
nobind
persist-key
persist-tun
remote-cert-tls server
data-ciphers AES-256-GCM:AES-128-GCM:AES-256-CBC
data-ciphers-fallback AES-256-CBC
auth SHA256
key-direction 1
verb 3
ca ca.crt
tls-auth openvpn-shared.key
cert $reply.crt
key $reply.key
EOF
  # finalize openvpn-client setup
  cp ${EASYRSA_DIR}/pki/ca.crt openvpn-clients/$reply/
  cp ${EASYRSA_DIR}/openvpn-shared.key openvpn-clients/$reply/
  cp ${EASYRSA_DIR}/pki/issued/$reply.crt openvpn-clients/$reply/
  cp ${EASYRSA_DIR}/pki/private/$reply.key openvpn-clients/$reply/
  cd openvpn-clients
  zip -r $reply.zip $reply
  mv $reply.zip $HOME/
}

client-revoke() {
  set -e
  echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
  echo "REVOKE OPENVPN CLIENT"
  echo "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
  printf 'SPECIFY ACCOUNT NAME TO REVOKE:'
  read -r reply
  #  create openvpn client account
  cd ${EASYRSA_DIR}
  ./easyrsa revoke $reply
  ./easyrsa gen-crl
  sudo cp pki/crl.pem /etc/openvpn/
  sudo chown nobody:nogroup /etc/openvpn/crl.pem 
  rm -rf openvpn-clients/$reply
  rm -rf $HOME/$reply.zip
  sudo systemctl restart openvpn@server.service
}



#CASE EXECUTIONS ++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++

case $1 in

  install-openvpn)
    install-openvpn
  ;;

  setup-ca)
    setup-ca
  ;;

  setup-server)
    setup-server
  ;;

  reset-crl)
    reset-crl
  ;;

  client-create)
    client-create
  ;;

  client-revoke)
    client-revoke
  ;;

  *)

    echo "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
    echo "OPENVPN SETUP"
    echo "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
    echo "Usage: $prog { install-openvpn | setup-ca | setup-server | client-create | client-revoke }"
    echo "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
    echo "install-openvpn : install openvpn server"
    echo "setup-ca        : setup certificate authority"
    echo "setup-server    : setup openvpn server"
    echo "reset-crl       : reset certificate revocation list (need to reset every 6 months when expired, else all clients will get rejected)"
    echo "client-create   : create openvpn client"
    echo "client-revoke   : delete openvpn client"
    echo "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
    exit 1

esac

exit $status
