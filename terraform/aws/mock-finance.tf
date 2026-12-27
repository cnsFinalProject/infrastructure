# 외부 모의 금융 독립 VPC 2개 (오픈뱅킹 API·MariaDB, 모의 은행 API·원장 DB) 및 VPC Peering
# 각 EC2(Dev: t3.medium / Prod: t3.small)에서 API와 로컬 DB를 함께 운영하며, DB 포트(3306)는 외부에 개방하지 않는다.
locals {
  mock_finance_nodes = var.enable_mock_finance ? {
    openbanking = {
      cidr      = local.mock_openbanking_cidr
      api_ports = [8080]
    }
    bank = {
      cidr = local.mock_bank_cidr
      # 모의 은행 EC2 1대에서 bank-a(8091) · bank-b(8092) 두 프로세스를 함께 운영한다.
      api_ports = [8091, 8092]
    }
  } : {}
}

data "aws_ami" "mock_finance" {
  count       = var.enable_mock_finance ? 1 : 0
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-6.1-x86_64"]
  }
}

resource "aws_vpc" "mock_finance" {
  for_each             = local.mock_finance_nodes
  cidr_block           = each.value.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${local.name}-${each.key}-vpc" }
}

resource "aws_subnet" "mock_finance" {
  for_each          = local.mock_finance_nodes
  vpc_id            = aws_vpc.mock_finance[each.key].id
  availability_zone = "${local.region}a"
  cidr_block        = cidrsubnet(each.value.cidr, 8, 0)
  tags              = { Name = "${local.name}-${each.key}-public-a" }
}

resource "aws_internet_gateway" "mock_finance" {
  for_each = local.mock_finance_nodes
  vpc_id   = aws_vpc.mock_finance[each.key].id
  tags     = { Name = "${local.name}-${each.key}-igw" }
}

resource "aws_route_table" "mock_finance" {
  for_each = local.mock_finance_nodes
  vpc_id   = aws_vpc.mock_finance[each.key].id
  tags     = { Name = "${local.name}-${each.key}-rt" }
}

resource "aws_route" "mock_finance_egress" {
  for_each               = local.mock_finance_nodes
  route_table_id         = aws_route_table.mock_finance[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.mock_finance[each.key].id
}

resource "aws_route_table_association" "mock_finance" {
  for_each       = local.mock_finance_nodes
  subnet_id      = aws_subnet.mock_finance[each.key].id
  route_table_id = aws_route_table.mock_finance[each.key].id
}

# 메인 VPC ↔ 각 모의 금융 VPC Peering
resource "aws_vpc_peering_connection" "main_to_mock" {
  for_each    = local.mock_finance_nodes
  vpc_id      = aws_vpc.this.id
  peer_vpc_id = aws_vpc.mock_finance[each.key].id
  auto_accept = true
  tags        = { Name = "${local.name}-to-${each.key}" }
}

resource "aws_route" "app_to_mock" {
  for_each                  = local.mock_finance_nodes
  route_table_id            = aws_route_table.app.id
  destination_cidr_block    = each.value.cidr
  vpc_peering_connection_id = aws_vpc_peering_connection.main_to_mock[each.key].id
}

resource "aws_route" "mock_to_main" {
  for_each                  = local.mock_finance_nodes
  route_table_id            = aws_route_table.mock_finance[each.key].id
  destination_cidr_block    = local.vpc_cidr
  vpc_peering_connection_id = aws_vpc_peering_connection.main_to_mock[each.key].id
}

# 오픈뱅킹 VPC ↔ 모의 은행 VPC 직접 Peering (VPC Peering은 전이적 라우팅 미지원)
resource "aws_vpc_peering_connection" "openbanking_to_bank" {
  count       = var.enable_mock_finance ? 1 : 0
  vpc_id      = aws_vpc.mock_finance["openbanking"].id
  peer_vpc_id = aws_vpc.mock_finance["bank"].id
  auto_accept = true
  tags        = { Name = "${local.name}-openbanking-to-bank" }
}

resource "aws_route" "openbanking_to_bank" {
  count                     = var.enable_mock_finance ? 1 : 0
  route_table_id            = aws_route_table.mock_finance["openbanking"].id
  destination_cidr_block    = local.mock_bank_cidr
  vpc_peering_connection_id = aws_vpc_peering_connection.openbanking_to_bank[0].id
}

resource "aws_route" "bank_to_openbanking" {
  count                     = var.enable_mock_finance ? 1 : 0
  route_table_id            = aws_route_table.mock_finance["bank"].id
  destination_cidr_block    = local.mock_openbanking_cidr
  vpc_peering_connection_id = aws_vpc_peering_connection.openbanking_to_bank[0].id
}

resource "aws_security_group" "mock_finance" {
  for_each = local.mock_finance_nodes
  name     = "${local.name}-${each.key}"
  vpc_id   = aws_vpc.mock_finance[each.key].id

  dynamic "ingress" {
    for_each = toset([for p in each.value.api_ports : tostring(p)])
    content {
      description = "API port ${ingress.value} from main app subnets and peer finance VPC"
      protocol    = "tcp"
      from_port   = tonumber(ingress.value)
      to_port     = tonumber(ingress.value)
      cidr_blocks = concat(
        [for subnet in aws_subnet.app : subnet.cidr_block],
        each.key == "bank" ? [local.mock_openbanking_cidr] : []
      )
    }
  }

  egress {
    protocol    = "-1"
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# 모의 금융 EC2는 SSH(22) 개방 없이 SSM Session Manager로 접속하고 ECR 이미지를 Pull한다.
resource "aws_iam_role" "mock_finance" {
  count = var.enable_mock_finance ? 1 : 0
  name  = "${local.name}-mock-finance"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "mock_finance" {
  for_each = var.enable_mock_finance ? toset([
    "AmazonSSMManagedInstanceCore",
    "AmazonEC2ContainerRegistryPullOnly",
  ]) : toset([])
  role       = aws_iam_role.mock_finance[0].name
  policy_arn = "arn:aws:iam::aws:policy/${each.value}"
}

resource "aws_iam_instance_profile" "mock_finance" {
  count = var.enable_mock_finance ? 1 : 0
  name  = "${local.name}-mock-finance"
  role  = aws_iam_role.mock_finance[0].name
}

resource "aws_eip" "mock_finance" {
  for_each = local.mock_finance_nodes
  domain   = "vpc"
  tags     = { Name = "${local.name}-${each.key}-eip" }
}

resource "aws_instance" "mock_finance" {
  for_each               = local.mock_finance_nodes
  ami                    = data.aws_ami.mock_finance[0].id
  instance_type          = local.mock_finance_instance_type
  subnet_id              = aws_subnet.mock_finance[each.key].id
  vpc_security_group_ids = [aws_security_group.mock_finance[each.key].id]
  iam_instance_profile   = aws_iam_instance_profile.mock_finance[0].name
  metadata_options {
    http_tokens = "required"
  }
  root_block_device {
    volume_type           = "gp3"
    volume_size           = 20
    encrypted             = true
    delete_on_termination = true
  }
  tags       = { Name = "${local.name}-${each.key}" }
  depends_on = [aws_route_table_association.mock_finance, aws_iam_role_policy_attachment.mock_finance]
}

resource "aws_eip_association" "mock_finance" {
  for_each      = local.mock_finance_nodes
  allocation_id = aws_eip.mock_finance[each.key].id
  instance_id   = aws_instance.mock_finance[each.key].id
}

output "mock_finance_endpoints" {
  value = { for k, inst in aws_instance.mock_finance : k => {
    private_ip = inst.private_ip
    public_ip  = aws_eip.mock_finance[k].public_ip
  } }
}
