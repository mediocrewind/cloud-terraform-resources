variable "resource_name" {
  type    = string
  default = "resource"
}

variable "resource_tags" {
  type    = map(string)
  default = {}
}

variable "tags" {
  default = {}
  type    = map(string)
}

variable "vpc_id" {
  type = string
}

variable "vpc_cidr_block" {
  type = list
}

variable "security_groups" {
  type    = list
  default = []
}

variable "key_pair_public" {
  type    = string
  default = null
}

variable "subnet_id" {
  type    = string
}

variable "instance_type" {
  type    = string
  default = "t3a.micro"
}
