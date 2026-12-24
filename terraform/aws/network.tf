resource "aws_vpc" "this" {
  cidr_block           = local.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = local.name }
}

resource "aws_subnet" "public" {
  for_each          = local.zones
  vpc_id            = aws_vpc.this.id
  availability_zone = "${local.region}${each.key}"
  cidr_block        = cidrsubnet(local.vpc_cidr, 8, each.value)
  tags = {
    Name                     = "${local.name}-public-${each.key}"
    "kubernetes.io/role/elb" = "1"
  }
}

resource "aws_subnet" "app" {
  for_each          = local.zones
  vpc_id            = aws_vpc.this.id
  availability_zone = "${local.region}${each.key}"
  cidr_block        = cidrsubnet(local.vpc_cidr, 4, 1 + each.value)
  tags = {
    Name                              = "${local.name}-app-${each.key}"
    "kubernetes.io/role/internal-elb" = "1"
  }
}

resource "aws_subnet" "data" {
  for_each          = local.zones
  vpc_id            = aws_vpc.this.id
  availability_zone = "${local.region}${each.key}"
  cidr_block        = cidrsubnet(local.vpc_cidr, 8, 4 + each.value)
  tags              = { Name = "${local.name}-data-${each.key}" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.name}-igw" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
  tags = { Name = "${local.name}-public" }
}

resource "aws_route_table_association" "public" {
  for_each       = local.zones
  subnet_id      = aws_subnet.public[each.key].id
  route_table_id = aws_route_table.public.id
}

# Outbound NAT: Dev는 NAT Instance(t3.small, AZ A) + 고정 EIP, Prod는 AWS 관리형 NAT Gateway + 고정 EIP
resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${local.name}-egress" }
}

resource "aws_nat_gateway" "this" {
  count         = local.use_nat_instance ? 0 : 1
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public["a"].id
  tags          = { Name = "${local.name}-nat-gw" }
  depends_on    = [aws_internet_gateway.this]
}

data "aws_ami" "nat" {
  count       = local.use_nat_instance ? 1 : 0
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-6.1-x86_64"]
  }
}

resource "aws_security_group" "nat" {
  count  = local.use_nat_instance ? 1 : 0
  name   = "${local.name}-nat-instance"
  vpc_id = aws_vpc.this.id

  ingress {
    description = "Outbound NAT traffic from app private subnets"
    protocol    = "-1"
    from_port   = 0
    to_port     = 0
    cidr_blocks = [for subnet in aws_subnet.app : subnet.cidr_block]
  }

  egress {
    protocol    = "-1"
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${local.name}-nat-instance" }
}

# NAT Instance 장애 시 SSH 개방 없이 SSM Session Manager로 점검한다.
resource "aws_iam_role" "nat" {
  count = local.use_nat_instance ? 1 : 0
  name  = "${local.name}-nat-instance"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "nat_ssm" {
  count      = local.use_nat_instance ? 1 : 0
  role       = aws_iam_role.nat[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "nat" {
  count = local.use_nat_instance ? 1 : 0
  name  = "${local.name}-nat-instance"
  role  = aws_iam_role.nat[0].name
}

resource "aws_instance" "nat" {
  count                       = local.use_nat_instance ? 1 : 0
  ami                         = data.aws_ami.nat[0].id
  instance_type               = var.nat_instance_type
  subnet_id                   = aws_subnet.public["a"].id
  vpc_security_group_ids      = [aws_security_group.nat[0].id]
  iam_instance_profile        = aws_iam_instance_profile.nat[0].name
  source_dest_check           = false
  user_data                   = file("${path.module}/nat.sh")
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 20
    encrypted             = true
    delete_on_termination = true
  }

  tags       = { Name = "${local.name}-nat-instance" }
  depends_on = [aws_internet_gateway.this, aws_route_table_association.public, aws_iam_role_policy_attachment.nat_ssm]
}

resource "aws_eip_association" "nat" {
  count         = local.use_nat_instance ? 1 : 0
  allocation_id = aws_eip.nat.id
  instance_id   = aws_instance.nat[0].id
}

resource "aws_route_table" "app" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.name}-app" }
}

resource "aws_route" "app_egress" {
  route_table_id         = aws_route_table.app.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = local.use_nat_instance ? null : aws_nat_gateway.this[0].id
  network_interface_id   = local.use_nat_instance ? aws_instance.nat[0].primary_network_interface_id : null
  depends_on             = [aws_eip_association.nat]
}

resource "aws_route_table_association" "app" {
  for_each       = local.zones
  subnet_id      = aws_subnet.app[each.key].id
  route_table_id = aws_route_table.app.id
}

# DB 서브넷에는 VPC 내부 경로만 둔다.
resource "aws_route_table" "data" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.name}-data" }
}

resource "aws_route_table_association" "data" {
  for_each       = local.zones
  subnet_id      = aws_subnet.data[each.key].id
  route_table_id = aws_route_table.data.id
}

# S3 트래픽은 NAT Gateway를 거치지 않고 VPC 내부 Gateway Endpoint로 직행한다.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${local.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.app.id]
  tags              = { Name = "${local.name}-s3-endpoint" }
}

output "egress_ip" {
  value = aws_eip.nat.public_ip
}
