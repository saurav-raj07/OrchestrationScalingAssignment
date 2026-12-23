# Terraform AWS infrastructure

This directory is the infrastructure-as-code entry point for the AWS layer:

- VPC, public/private subnets, and a single NAT gateway
- Five ECR repositories with scan-on-push and image retention
- EKS control plane and managed worker nodes
- EKS addons, including the EBS CSI driver and Pod Identity agent
- OIDC and the least-privilege IAM role used by the EBS CSI controller
- Jenkins EC2 instance, security group, instance profile, and bootstrap script

Terraform creates and names the required IAM roles:

- `${project}-${environment}-cluster` for the EKS control plane
- `${project}-${environment}-workers` for the managed worker nodes
- `${project}-${environment}-ebs-csi` for EBS CSI
- `${project}-${environment}-jenkins` for the Jenkins EC2 instance

Jenkins and Helm remain the application delivery layer. Terraform creates the
AWS resources; Jenkins builds and pushes images; Helm deploys those images to
EKS.

## First use

Terraform state is intentionally not committed. For a team setup, configure a
remote S3 backend with locking before applying. The AWS identity running
Terraform needs permissions for VPC, EC2, ECR, EKS, IAM pass-role, and
CloudFormation-backed module resources.

```bash
cd infra/terraform
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your SSH public key and restricted source CIDR.
terraform init
terraform fmt -recursive
terraform validate
terraform plan
terraform apply
```

The EKS module creates OIDC before the EBS CSI addon and attaches
`AmazonEBSCSIDriverPolicy` to the addon service account, so the manual
`eksctl` OIDC/IAM recovery sequence is not needed for a new environment.

After apply:

```bash
terraform output -raw eks_cluster_name
aws eks update-kubeconfig --region ap-southeast-2 --name streaming-app-dev
terraform output -raw ecr_registry
```

Use the registry output as Jenkins' `ECR_REGISTRY` parameter. The Jenkins EC2
role can authenticate to ECR and describe the EKS cluster without storing AWS
access keys on the instance.

## Existing manually-created resources

Terraform does not automatically adopt resources that were created with the
AWS console or `eksctl`. Do not run `apply` against the existing environment
until it has been imported or intentionally replaced.

For ECR repositories and standalone IAM resources, use `terraform import` and
then reconcile the plan. An `eksctl`-created EKS cluster has many dependent
resources, so the safer migration is usually to create a separate Terraform
environment, validate it, switch Jenkins/Helm to it, and then retire the old
environment deliberately.

Never commit `terraform.tfvars`, state files, private keys, AWS credentials,
JWT secrets, or kubeconfig files.

## Naming

AWS names cannot consistently contain spaces, so the project uses the stable
slug `streaming-app`. With `environment = "dev"`, the main names are
`streaming-app-dev` and `streaming-app-dev-vpc`. Resources also receive
`Project=streaming-app`, `Application=streaming-app`, `Environment=dev`, and
`ManagedBy=Terraform` tags.

The Terraform stack currently owns the AWS resources listed above. It does not
yet create an application media S3 bucket, an ALB, Route 53 records, or
CloudWatch alarms. Add those as Terraform resources before using them in
production; do not create them manually if Terraform is the source of truth.
