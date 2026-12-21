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

## 2. AWS prerequisites

Install and configure the AWS CLI, Docker, `kubectl`, `helm`, and `eksctl`. Use an IAM user or role with least-privilege permissions for ECR, EKS, CloudFormation, EC2, IAM pass-role, and CloudWatch. Verify the caller before creating resources:

```bash
aws sts get-caller-identity
aws configure set region ap-southeast-2
```

Create the five ECR repositories:

```bash
AWS_REGION=ap-southeast-2 ./infra/scripts/create-ecr-repositories.sh
```

The Jenkins credential ID expected by the pipeline is `aws-jenkins`; store it in Jenkins Credentials rather than in the Jenkinsfile.

## 3. EKS

Review `infra/scripts/create-eks-cluster.yaml`, especially region, Kubernetes version, instance size, and desired capacity, then create the cluster:

```bash
eksctl create cluster -f infra/scripts/create-eks-cluster.yaml
aws eks update-kubeconfig --region ap-southeast-2 --name streaming-app
kubectl get nodes
```

For production, use an external MongoDB service such as Amazon DocumentDB or MongoDB Atlas instead of the single-replica demo MongoDB StatefulSet in this chart.

## 4. Helm deployment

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

## 5. Jenkins CI/CD

Create a Pipeline job from SCM pointing at this repository. Install Pipeline, Git, Docker Pipeline, AWS Credentials, Kubernetes CLI, and credentials-binding plugins. Configure a GitHub webhook to Jenkins at `/github-webhook/`. Add an AWS credential with ID `aws-jenkins`, then set the job parameters `AWS_REGION`, `ECR_REGISTRY`, and `EKS_CLUSTER`. Keep `DEPLOY_TO_EKS` disabled until the EKS target is ready.

The pipeline validates Compose, runs the frontend test/build, builds five images tagged with the Git commit, pushes them to ECR, and optionally performs a Helm upgrade.

## 6. Monitoring and logging

Enable EKS control-plane logs in the eksctl config. Install the Amazon CloudWatch Observability EKS add-on or AWS for Fluent Bit to ship container logs to CloudWatch Logs. Create alarms for node CPU, pod restarts, deployment replica availability, ALB 5xx responses, and application error rates. Record log group names and alarm ARNs in the final submission; they are environment-specific and should not be hardcoded here.

## 7. Final validation checklist

- Frontend loads through the LoadBalancer or Ingress hostname.
- Registration and login work and cookies/JWT requests are accepted.
- Streaming catalogue and chat health endpoints return HTTP 200.
- Admin upload is tested with a non-production S3 object.
- `kubectl get hpa -n streaming-app` shows targets after metrics-server is available.
- A test commit triggers Jenkins, pushes all five image tags, and deploys only when approved.
- CloudWatch receives application and Kubernetes logs.
- No credentials, secrets, kubeconfig files, or generated build artifacts are committed.
