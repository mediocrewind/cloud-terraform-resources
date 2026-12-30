// ---------------------------------------------------------------------------------------------------------
// ami image
data "aws_ami" "this" {
  most_recent = true
  owners      = ["099720109477"]
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

// ---------------------------------------------------------------------------------------------------------
// openvpn ec2 instance role
resource "aws_iam_role" "this" {
  name  = "${var.resource_name}-openvpn-instance-role"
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
      Name = "${var.resource_name}-openvpn-instance-role"
    },
    var.resource_tags
  )
}
// openvpn ec2 iam-policy attached policies
resource "aws_iam_role_policy_attachment" "AmazonSSMManagedInstanceCore" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"   
}

// ---------------------------------------------------------------------------------------------------------
// openvpn ec2 instance-profile
resource "aws_iam_instance_profile" "this" {
  name  = "${var.resource_name}-openvpn-instance-role"
  role  = aws_iam_role.this.name
  tags  = merge(
    {
      Name = "${var.resource_name}-openvpn-instance-role"
    },
    var.resource_tags
  )
}

// ---------------------------------------------------------------------------------------------------------
// openvpn security-group
resource "aws_security_group" "this" {
  name   = "${var.resource_name}-openvpn-sg"
  vpc_id = var.vpc_id
  ingress {
    description = "allow openvpn tunnel access rule"
    protocol    = "udp"
    from_port   = 1194
    to_port     = 1194
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    description = "allow ssh remote access rule"
    protocol    = "tcp"
    from_port   = 22
    to_port     = 22
    cidr_blocks = var.vpc_cidr_block
  }
  egress {
    protocol    = "all"
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = merge(
    {
      Name = "${var.resource_name}-openvpn-sg"
    },
    var.resource_tags
  )
}

// ---------------------------------------------------------------------------------------------------------
// ec2 network interface
resource "aws_network_interface" "this" {
  subnet_id         = var.subnet_id
  security_groups   = [aws_security_group.this.id]
  source_dest_check = false
  tags = merge(
    {
      Name = "${var.resource_name}-openvpn-eni"
    },
    var.resource_tags
  )
}

// ---------------------------------------------------------------------------------------------------------
// ec2 key-pair
resource "aws_key_pair" "this" {
  key_name   = "${var.resource_name}-openvpn-kp"
  public_key = var.key_pair_public
}

// ---------------------------------------------------------------------------------------------------------
// ec2 launch-template
resource "aws_launch_template" "this" {
  name          = "${var.resource_name}-openvpn-lt"
  image_id      = data.aws_ami.this.id
  instance_type = var.instance_type
  key_name      = aws_key_pair.this.key_name
  block_device_mappings {
    device_name ="/dev/sda1"
    ebs {
      volume_size           = 15
      volume_type           = "gp3"
      delete_on_termination = true
      encrypted             = false
    }
  }
  tag_specifications {
    resource_type = "instance"
    tags = merge(
      {
        Name = "${var.resource_name}-openvpn"
      },
      var.resource_tags
    )
  }
  tag_specifications {
    resource_type = "volume"
    tags = merge(
      {
        Name = "${var.resource_name}-openvpn"
      },
      var.resource_tags
    )
  }
  iam_instance_profile {
    arn = aws_iam_instance_profile.this.arn
  }
  instance_initiated_shutdown_behavior = "stop"
  disable_api_termination              = true
}

// ---------------------------------------------------------------------------------------------------------
// elastic-ip address
resource "aws_eip" "this" {
  domain = "vpc"
  // naming convention variable values
  tags = merge(
    {
      Name = "${var.resource_name}-openvpn"
    },
    var.tags
  )
}

// ---------------------------------------------------------------------------------------------------------
// ec2 openvpn
resource "aws_instance" "this" {
  launch_template {
    id      = aws_launch_template.this.id
    version = "$Latest"
  }
  primary_network_interface {
    network_interface_id = aws_network_interface.this.id
  }
  metadata_options {
    http_tokens = "required"
  }
  tags = merge(
    {
      Name = "${var.resource_name}-openvpn"
    },
    var.tags
  )
  lifecycle {
    ignore_changes = [
      source_dest_check
    ]
  }
  // dependencies
  depends_on = [
    aws_launch_template.this
  ]
}

resource "aws_eip_association" "this" {
  instance_id   = aws_instance.this.id
  allocation_id = aws_eip.this.id
}
