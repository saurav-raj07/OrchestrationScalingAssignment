variable "aws_region" {
  description = "AWS region for all resources."
  type        = string
  default     = "ap-southeast-2"
}

variable "project_name" {
  description = "Short name used in resource names."
  type        = string
  default     = "streaming-app"
}

variable "environment" {
  description = "Deployment environment."
  type        = string
  default     = "dev"
}

variable "vpc_cidr" {
  description = "CIDR range for the application VPC."
  type        = string
  default     = "10.42.0.0/16"
}

variable "availability_zones" {
  description = "Availability zones used by the VPC."
  type        = list(string)
  default     = ["ap-southeast-2a", "ap-southeast-2b", "ap-southeast-2c"]
}

variable "eks_version" {
  description = "Kubernetes version for EKS."
  type        = string
  default     = "1.36"
}

variable "eks_node_instance_type" {
  description = "EC2 instance type for EKS managed nodes."
  type        = string
  default     = "t3.small"
}

variable "eks_node_min_size" {
  type    = number
  default = 2
}

variable "eks_node_desired_size" {
  type    = number
  default = 2
}

variable "eks_node_max_size" {
  type    = number
  default = 3
}

variable "jenkins_instance_type" {
  description = "EC2 instance type for Jenkins."
  type        = string
  default     = "t3.small"
}

variable "jenkins_public_key" {
  description = "SSH public key installed on the Jenkins EC2 instance."
  type        = string
  sensitive   = true
}

variable "jenkins_ingress_cidr_blocks" {
  description = "CIDR blocks allowed to access Jenkins SSH and port 8080. Use your IP/32, not 0.0.0.0/0."
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Additional tags applied to all supported resources."
  type        = map(string)
  default     = {}
}
