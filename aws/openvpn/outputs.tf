// ---------------------------------------------------------------------------------------------------------
// aws ami id
output "latest_ami_id" {
  value = data.aws_ami.this.id
}

// ---------------------------------------------------------------------------------------------------------
// openvpn security-group
output "openvpn_sg_output" {
  value = aws_security_group.this.id
}

// ---------------------------------------------------------------------------------------------------------
// openvpn network interface
output "openvpn_eni_output" {
  value = aws_network_interface.this.id
}

// ---------------------------------------------------------------------------------------------------------
// openvpn network
output "openvpn_network_output" {
  value = var.openvpn_network
}
