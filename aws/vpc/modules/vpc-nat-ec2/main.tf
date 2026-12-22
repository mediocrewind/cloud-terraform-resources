// ---------------------------------------------------------------------------------------------------------
// aws latest ami (amazonlinux2)
data "aws_ami" "this" {
  most_recent = true
  owners      = ["099720109477"]
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

// ---------------------------------------------------------------------------------------------------------
// aws ec2 nat instance role
resource "aws_iam_role" "this" {
  name = "${var.resource_name}-nat-ec2-instance-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow",
        Principal = {
          Service = "ec2.amazonaws.com"
        },
        Action = "sts:AssumeRole"
      },
    ]
  })
  tags = merge(
    {
      Name = "${var.resource_name}-nat-ec2-instance-role"
    },
    var.tags
  )
}
// aws ec2 iam-policy attached policies
resource "aws_iam_role_policy_attachment" "AmazonSSMManagedInstanceCore" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"   
}

// ---------------------------------------------------------------------------------------------------------
// aws ec2 nat instance-profile
resource "aws_iam_instance_profile" "this" {
  name = "${var.resource_name}-nat-ec2-instance-role"
  role = aws_iam_role.this.name
  tags = merge(
    {
      Name = "${var.resource_name}-nat-ec2-instance-role"
    },
    var.tags
  )
}

// ---------------------------------------------------------------------------------------------------------
// aws vpc ec2-nat security-group
resource "aws_security_group" "pass_through" {
  name   = "${var.resource_name}-nat-ec2-pass-through-sg"
  vpc_id = var.vpc_id
  ingress {
    description = "default security-group ingress"
    protocol    = "icmp"
    from_port   = 8
    to_port     = 8
    self        = true
  }
  egress {
    protocol    = "all"
    from_port   = 0
    to_port     = 0    
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = merge(
    {
      Name = "${var.resource_name}-nat-ec2-pass-through-sg"
    },
    var.tags
  )
}
resource "aws_security_group" "this" {
  name   = "${var.resource_name}-nat-ec2-sg"
  vpc_id = var.vpc_id
  ingress {
    description = "default security-group ingress"
    protocol    = "icmp"
    from_port   = 8
    to_port     = 8
    self        = true
  }
  ingress {
    description = "allow ssh remote access rule"
    protocol    = "tcp"
    from_port   = 22
    to_port     = 22
    cidr_blocks = [var.vpc_cidr_block]
  }
  ingress {
    description = "allow traffic pass through for internet connection"
    protocol    = "-1"
    from_port   = 0
    to_port     = 0
    security_groups = [aws_security_group.pass_through.id]
  }  
  egress {
    protocol    = "all"
    from_port   = 0
    to_port     = 0    
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = merge(
    {
      Name = "${var.resource_name}-nat-ec2-sg"
    },
    var.tags
  )
}

// ---------------------------------------------------------------------------------------------------------
// aws vpc ec2-nat ec2 launch-template
resource "aws_launch_template" "this" {
  name          = "${var.resource_name}-nat-ec2-lt"
  image_id      = data.aws_ami.this.id
  instance_type = "t3a.micro"
  block_device_mappings {
    device_name ="/dev/sda1"
    ebs {
      volume_size           = 15
      volume_type           = "gp3"
      delete_on_termination = true
      encrypted             = false
    }
  }
  user_data = filebase64("${path.module}/user-data.sh")
  tag_specifications {
    resource_type = "instance"
    tags = merge(
      {
        Name = "${var.resource_name}-nat-ec2"
      },
      var.tags
    )
  }
  tag_specifications {
    resource_type = "volume"
    tags = merge(
      {
        Name = "${var.resource_name}-nat-ec2"
      },
      var.tags
    )
  }
  iam_instance_profile {
    arn = aws_iam_instance_profile.this.arn
  }
  instance_initiated_shutdown_behavior = "stop"
  disable_api_termination              = true
  // dependencies
  depends_on = [
    aws_security_group.this,
    aws_iam_instance_profile.this
  ]
}

// ---------------------------------------------------------------------------------------------------------
// aws vpc ec2-nat network interface
resource "aws_network_interface" "this" {
  count = var.multiple_nat != true ? 1 : length(var.private_subnets)
  subnet_id         = element(var.nat_ec2_subnet_ids.*, count.index)
  security_groups   = [aws_security_group.this.id]
  source_dest_check = false
  tags = merge(
    {
      Name = "${var.resource_name}-nat-ec2-eni"
    },
    var.tags
  )
}

// ---------------------------------------------------------------------------------------------------------
// aws vpc nat-ec2
resource "aws_instance" "this" {
  count = var.multiple_nat != true ? 1 : length(var.private_subnets)
  launch_template {
    id      = aws_launch_template.this.id
    version = "$Latest"
  }
  primary_network_interface {
    network_interface_id = aws_network_interface.this[count.index].id
  }
  //subnet_id                   = element(var.nat_ec2_subnet_ids.*, count.index)
  associate_public_ip_address = true  
  //source_dest_check           = false
  //security_groups             = [aws_security_group.this.id]
  metadata_options {
    http_tokens = "required"
  }
  tags = merge(
    {
      Name = "${var.resource_name}-nat-ec2"
    },
    var.tags
  )
  lifecycle {
    ignore_changes = [
      source_dest_check
    ]
  }
//user_data = <<EOF
//Content-Type: multipart/mixed; boundary="//"
//MIME-Version: 1.0
//
//--//
//Content-Type: text/cloud-config; charset="us-ascii"
//MIME-Version: 1.0
//Content-Transfer-Encoding: 7bit
//Content-Disposition: attachment; filename="cloud-config.txt"
//
//#cloud-config
//repo_upgrade: none
//
//--//
//Content-Type: text/x-shellscript; charset="us-ascii"
//MIME-Version: 1.0
//Content-Transfer-Encoding: 7bit
//Content-Disposition: attachment; filename="userdata.txt"
//
//#!/bin/bash
//sudo apt update
//sudo apt install iptables iptables-persistent -y
//sudo echo "net.ipv4.ip_forward=1" | sudo tee /etc/sysctl.d/custom-ip-forwarding.conf > /dev/null
//sudo sysctl -p /etc/sysctl.d/custom-ip-forwarding.conf
//sudo iptables -t nat -A POSTROUTING -o ens5 -j MASQUERADE
//sudo iptables -F FORWARD
//sudo netfilter-persistent save
//sudo systemctl enable netfilter-persistent
//sudo systemctl start netfilter-persistent
//--//--
//EOF
  // dependencies
  depends_on = [
    aws_launch_template.this
  ]
}

// ---------------------------------------------------------------------------------------------------------
// aws route table entry for accessing public internet from private subnets
resource "aws_route" "this" {
  count = var.multiple_nat != true ? 1 : length(var.private_subnets)
  route_table_id         = element(var.vpc_private_route_table[*], count.index)
  destination_cidr_block = "0.0.0.0/0"
  //network_interface_id   = element(aws_instance.this[*].primary_network_interface_id, count.index)
  network_interface_id = aws_network_interface.this[count.index].id
  // dependencies
  depends_on = [
    aws_instance.this
  ]
}
