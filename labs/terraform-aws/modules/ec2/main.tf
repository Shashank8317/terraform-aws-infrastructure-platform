variable "name" {
  description = "Environment-specific name for this model."
  type        = string
}
variable "subnet_id" {
  description = "First private application subnet ID."
  type        = string
}
variable "group_id" {
  description = "Security group ID for this tier."
  type        = string
}
variable "profile" {
  description = "EC2 instance profile with read access to release objects."
  type        = string
}

resource "aws_instance" "app" {
  ami                         = "ami-00000000000000000" # Synthetic fixture
  instance_type               = "t3.micro"
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = [var.group_id]
  iam_instance_profile        = var.profile
  associate_public_ip_address = false
  metadata_options {
    http_tokens = "required"
  }
  root_block_device {
    encrypted = true
  }
  tags = { Name = var.name }
}

output "settings" {
  description = "Instance placement, identity, metadata and disk controls."
  value = {
    subnet    = aws_instance.app.subnet_id
    groups    = aws_instance.app.vpc_security_group_ids
    profile   = aws_instance.app.iam_instance_profile
    public    = aws_instance.app.associate_public_ip_address
    tokens    = aws_instance.app.metadata_options[0].http_tokens
    encrypted = aws_instance.app.root_block_device[0].encrypted
  }
}
