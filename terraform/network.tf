# Own VPC with the variant CIDR: one public and one private subnet.
# No NAT gateway (cost): the private subnet has no route to the internet.

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${var.prefix}-vpc" }
}

# Lock down the VPC's default security group: no rules at all.
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.prefix}-default-sg-unused" }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.prefix}-igw" }
}

resource "aws_subnet" "public" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.public_subnet_cidr
  availability_zone = var.availability_zone
  # No auto-assigned public IPs: the node gets one Elastic IP explicitly.
  map_public_ip_on_launch = false

  tags = { Name = "${var.prefix}-public-a", Tier = "public" }
}

resource "aws_subnet" "private" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.private_subnet_cidr
  availability_zone       = var.availability_zone
  map_public_ip_on_launch = false

  tags = { Name = "${var.prefix}-private-a", Tier = "private" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.prefix}-rt-public" }
}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.main.id
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# Private route table: only the implicit local route (10.96.0.0/16).
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.prefix}-rt-private" }
}

resource "aws_route_table_association" "private" {
  subnet_id      = aws_subnet.private.id
  route_table_id = aws_route_table.private.id
}

# Security group of the k3s node: only HTTP/HTTPS in. No SSH (SSM instead),
# no 6443 (Kubernetes API), no 3306 (MySQL is ClusterIP-only inside k3s).
resource "aws_security_group" "node" {
  name        = "${var.prefix}-node-sg"
  description = "k3s node: HTTP/HTTPS from the internet only"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${var.prefix}-node-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "http" {
  security_group_id = aws_security_group.node.id
  description       = "HTTP to Traefik ingress"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
  tags              = { Name = "${var.prefix}-in-http" }
}

resource "aws_vpc_security_group_ingress_rule" "https" {
  security_group_id = aws_security_group.node.id
  description       = "HTTPS to Traefik ingress"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
  tags              = { Name = "${var.prefix}-in-https" }
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.node.id
  description       = "Outbound: SSM, ECR, S3, k3s/Helm downloads (no NAT, no VPC endpoints)"
  ip_protocol       = "-1"
  #trivy:ignore:AVD-AWS-0104 node needs outbound HTTPS to AWS APIs and registries (see docs/security-gates.md)
  cidr_ipv4 = "0.0.0.0/0"
  tags      = { Name = "${var.prefix}-out-all" }
}
