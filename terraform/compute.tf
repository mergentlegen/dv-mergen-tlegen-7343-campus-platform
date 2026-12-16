# One EC2 VM in the public subnet running a single-node k3s cluster
# (variant cluster: k3s-1-node). Bootstrap is fully automated by user data.

data "aws_ssm_parameter" "ubuntu_ami" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

resource "aws_instance" "node" {
  ami                    = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.node.id]
  iam_instance_profile   = aws_iam_instance_profile.node.name
  # No key pair: access only through SSM Session Manager.

  user_data = templatefile("${path.module}/templates/user-data.sh.tftpl", {
    prefix                          = var.prefix
    region                          = var.region
    k3s_version                     = var.k3s_version
    ecr_credential_provider_version = var.ecr_credential_provider_version
    ecr_credential_provider_sha256  = var.ecr_credential_provider_sha256
    ecr_registry                    = split("/", aws_ecr_repository.app.repository_url)[0]
  })
  user_data_replace_on_change = true

  metadata_options {
    http_tokens                 = "required" # IMDSv2 only
    http_endpoint               = "enabled"
    http_put_response_hop_limit = 2 # pods (ESO, Fluent Bit) reach IMDS through one extra hop
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_gb
    encrypted             = true
    delete_on_termination = true
    tags                  = { Name = "${var.prefix}-node-root" }
  }

  credit_specification {
    cpu_credits = "standard" # no surprise "unlimited" surplus charges
  }

  lifecycle {
    # A newer Ubuntu AMI must not replace the running node on every plan.
    ignore_changes = [ami]
  }

  tags = { Name = "${var.prefix}-k3s-node-1" }
}

# One stable public IP for the app URL (survives stop/start).
resource "aws_eip" "node" {
  domain   = "vpc"
  instance = aws_instance.node.id
  tags     = { Name = "${var.prefix}-node-eip" }

  depends_on = [aws_internet_gateway.main]
}
