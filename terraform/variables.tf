variable "use_emulator" {
  type    = bool
  default = false
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "budget_email" {
  description = "The email to receive alerts when budget reaches threshold."
  type        = string
}

variable "project_name" {
  description = "The name of the project. Used to prefix and tag resources."
  type        = string
  default     = "project-bedrock"
}

variable "vpc_cidr" {
  description = "The IP range (CIDR block) for the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr_block" {
  description = "The CIDR block the public subnet's resources can reside in the VPC."
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "private_subnet_cidr_block" {
  description = "The CIDR block the private subnet's resources can reside in the VPC."
  type        = list(string)
  default     = ["10.0.3.0/24", "10.0.4.0/24"]
}

variable "ecr_services" {
  description = "The services to be stored in ECR"
  type    = set(string)
  default = ["adservice", "cartservice", "checkoutservice", "currencyservice", "emailservice", "frontend", "loadgenerator", "paymentservice", "productcatalogservice", "recommendationservice", "shippingservice"]
}
