# StreamingApp deployment runbook

This runbook is intentionally parameterized. Do not commit AWS access keys, Jenkins passwords, JWT secrets, kubeconfig files, or `.env` files.

## 1. Local validation

```bash
docker compose config -q
docker compose up --build
```

The frontend is available at `http://localhost:3000`. Backend health endpoints are:

| Service | Health URL |
| --- | --- |
| Auth | `http://localhost:3001/health` |
| Streaming | `http://localhost:3002/api/health` |
| Admin | `http://localhost:3003/api/health` |
| Chat | `http://localhost:3004/api/health` |

## 2. Terraform infrastructure

The recommended path is to provision AWS through Terraform. Terraform owns the
VPC, ECR repositories, EKS cluster, EBS CSI IAM role, Jenkins EC2 instance,
Jenkins instance profile, and EKS access for Jenkins.

See [`infra/terraform/README.md`](../infra/terraform/README.md). The basic
workflow is:

```bash
cd infra/terraform
cp terraform.tfvars.example terraform.tfvars
# Set your SSH public key and a restricted Jenkins ingress CIDR.
terraform init
terraform validate
terraform plan
terraform apply
```

Do not apply this configuration against the existing manually-created
resources until they have been imported or you have chosen to create a fresh
Terraform-managed environment. Terraform state is the record of ownership.

## 3. AWS prerequisites

Install and configure the AWS CLI, Docker, `kubectl`, `helm`, and `eksctl`. Use an IAM user or role with least-privilege permissions for ECR, EKS, CloudFormation, EC2, IAM pass-role, and CloudWatch. Verify the caller before creating resources:

```bash
aws sts get-caller-identity
aws configure set region ap-southeast-2
```

The Jenkins credential ID expected by the existing pipeline is `aws-jenkins`;
store it in Jenkins Credentials rather than in the Jenkinsfile. When Jenkins
runs on the Terraform-created EC2 instance, prefer its instance role instead
of storing long-lived AWS access keys.

## 4. EKS

For new environments, Terraform creates EKS. The older `eksctl` configuration
at `infra/scripts/create-eks-cluster.yaml` is retained as a reference and
fallback, but should not be used alongside Terraform for the same environment.

If using the fallback configuration, review the region, Kubernetes version,
instance size, and desired capacity, then create the cluster:

```bash
eksctl create cluster -f infra/scripts/create-eks-cluster.yaml
aws eks update-kubeconfig --region ap-southeast-2 --name streaming-app
kubectl get nodes
```

The EKS configuration enables `iam.withOIDC: true` before creating the
`aws-ebs-csi-driver` addon. This lets the addon controller call the EC2 APIs
needed for EBS volume provisioning. The addon also declares
`wellKnownPolicies.ebsCSIController`, so a new cluster should not require the
manual IAM repair steps described by a failed installation.

Verify the addon after cluster creation:

```bash
aws eks describe-addon \
  --cluster-name streaming-app \
  --addon-name aws-ebs-csi-driver \
  --region ap-southeast-2 \
  --query 'addon.status'

kubectl get pods -n kube-system | grep ebs
```

The expected addon status is `ACTIVE`, and the EBS CSI controller and node
pods should be `Running`.

For production, use an external MongoDB service such as Amazon DocumentDB or MongoDB Atlas instead of the single-replica demo MongoDB StatefulSet in this chart.

## 5. Helm deployment

Supply the real ECR registry, hostname, S3 bucket, and JWT secret at deployment time:

```bash
helm upgrade --install streaming infra/helm/streaming-app \
  --namespace streaming-app --create-namespace \
  --set images.auth.repository="$ECR_REGISTRY/streaming-auth" \
  --set images.streaming.repository="$ECR_REGISTRY/streaming-streaming" \
  --set images.admin.repository="$ECR_REGISTRY/streaming-admin" \
  --set images.chat.repository="$ECR_REGISTRY/streaming-chat" \
  --set images.frontend.repository="$ECR_REGISTRY/streaming-frontend" \
  --set-string global.jwtSecret="$JWT_SECRET" \
  --set-string global.awsS3Bucket="$AWS_S3_BUCKET" \
  --set-string global.clientUrl="http://$APP_HOST"
```

Enable the AWS Load Balancer Controller and set `ingress.enabled=true` with controller annotations before exposing the frontend publicly. Verify rollout and autoscaling:

```bash
kubectl get pods,svc,hpa -n streaming-app
kubectl rollout status deployment/streaming-streaming-app-frontend -n streaming-app
```

## 6. Jenkins CI/CD

Create a Pipeline job from SCM pointing at this repository. Install Pipeline, Git, Docker Pipeline, AWS Credentials, Kubernetes CLI, and credentials-binding plugins. Configure a GitHub webhook to Jenkins at `/github-webhook/`. Add an AWS credential with ID `aws-jenkins`, then set the job parameters `AWS_REGION`, `ECR_REGISTRY`, and `EKS_CLUSTER`. Keep `DEPLOY_TO_EKS` disabled until the EKS target is ready.

The pipeline validates Compose, runs the frontend test/build, builds five images tagged with the Git commit, pushes them to ECR, and optionally performs a Helm upgrade.

## 7. Monitoring and logging

Enable EKS control-plane logs in the eksctl config. Install the Amazon CloudWatch Observability EKS add-on or AWS for Fluent Bit to ship container logs to CloudWatch Logs. Create alarms for node CPU, pod restarts, deployment replica availability, ALB 5xx responses, and application error rates. Record log group names and alarm ARNs in the final submission; they are environment-specific and should not be hardcoded here.

## 8. Final validation checklist

- Frontend loads through the LoadBalancer or Ingress hostname.
- Registration and login work and cookies/JWT requests are accepted.
- Streaming catalogue and chat health endpoints return HTTP 200.
- Admin upload is tested with a non-production S3 object.
- `kubectl get hpa -n streaming-app` shows targets after metrics-server is available.
- A test commit triggers Jenkins, pushes all five image tags, and deploys only when approved.
- CloudWatch receives application and Kubernetes logs.
- No credentials, secrets, kubeconfig files, or generated build artifacts are committed.
