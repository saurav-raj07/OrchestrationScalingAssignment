# Orchestration and Scaling Assignment — Progress Notes

This document records the work I completed for the Orchestration and Scaling assignment. I wrote it in first person so that I can use it as the basis for my final submission and demonstration.

## 1. Repository and application preparation

I maintained my working version of the StreamingApp MERN application in my GitHub repository:

```text
https://github.com/saurav-raj07/OrchestrationScalingAssignment.git
```

The application is organized as a React frontend and four Node.js backend microservices:

| Component | Purpose | Port |
| --- | --- | ---: |
| `frontend` | React single-page application served by Nginx | 3000 locally / 80 in the container |
| `authService` | Registration, login, and JWT authentication | 3001 |
| `streamingService` | Video catalogue and streaming APIs | 3002 |
| `adminService` | Video administration and S3 upload APIs | 3003 |
| `chatService` | REST and Socket.IO chat service | 3004 |
| `mongo` | Shared MongoDB database | 27017 |

I reviewed the Docker Compose setup, Dockerfiles, Helm chart, Jenkinsfile, ECR script, EKS configuration, architecture document, and deployment runbook before connecting the application to Jenkins and AWS.

## 2. Jenkins EC2 instance setup

I created and used an Amazon EC2 instance as the Jenkins server. The instance runs Amazon Linux 2023 and is accessed through SSH as `ec2-user`. Jenkins is available through the instance public address on port `8080`.

I used the following bootstrap script to automate the server setup:

```text
infra/scripts/jenkins_ec2_initial_init_script.sh
```

The script performs these tasks:

1. Updates Amazon Linux packages with `dnf update -y`.
2. Installs Java 21 using Amazon Corretto for Jenkins.
3. Installs Git, `wget`, `unzip`, `tar`, `gzip`, Node.js, and npm.
4. Adds the Jenkins RPM repository and installs Jenkins.
5. Installs Docker and enables the Docker service.
6. Installs Docker Compose v2 as the Docker CLI plugin.
7. Adds both `ec2-user` and `jenkins` to the Docker group.
8. Installs the AWS CLI.
9. Installs the latest stable `kubectl` client.
10. Installs `eksctl` from the official release and supports both `x86_64` and `aarch64` architectures.
11. Installs Helm.
12. Enables and starts Docker and Jenkins.
13. Prints Jenkins and Docker status at the end of the setup.

I verified the installed tools with commands such as:

```bash
java -version
node --version
npm --version
docker --version
docker compose version
aws --version
kubectl version --client
eksctl version
helm version
```

I also verified Jenkins Docker access with:

```bash
sudo -u jenkins docker ps
sudo -u jenkins docker compose version
```

## 3. Jenkins memory issue and resolution

During the first frontend build, Jenkins restarted while React was compiling. I checked the EC2 memory and kernel logs and found that the instance had about 2 GiB RAM and no swap:

```text
Mem:  1.9Gi
Swap: 0B
```

The kernel log confirmed that the Node.js process used by the React build was killed by the OOM killer:

```text
Out of memory: Killed process ... (node-18)
```

I added a swap file to the EC2 instance and verified it with:

```bash
free -h
swapon --show
```

The Jenkins restart shown in the console was also associated with installing the Jenkins Rebuild plugin. The plugin installation scheduled a safe Jenkins restart. The later build interruption was caused by the EC2 memory shortage, not by the npm deprecation warnings.

## 4. Jenkins credentials and pipeline job

I configured Jenkins with an AWS credential whose Jenkins credential ID is:

```text
aws-jenkins
```

The credential is referenced through Jenkins credentials binding. AWS access keys and Jenkins passwords are not stored in the repository.

I created a Jenkins Pipeline job from SCM using the GitHub repository and the `main` branch. The job reads the repository `Jenkinsfile`.

The pipeline parameters are:

| Parameter | Purpose |
| --- | --- |
| `AWS_REGION` | AWS region containing ECR and EKS; currently `ap-southeast-2` |
| `ECR_REGISTRY` | AWS account registry, for example `664683969939.dkr.ecr.ap-southeast-2.amazonaws.com` |
| `EKS_CLUSTER` | EKS cluster name used for deployment; intended to be `streaming-app` |
| `HELM_RELEASE` | Helm release name; currently `streaming` |
| `DEPLOY_TO_EKS` | Controls whether the optional EKS deployment stage runs |

## 5. ECR repository creation and image publishing

I used this repository script to create the ECR repositories:

```text
infra/scripts/create-ecr-repositories.sh
```

I ran it with the AWS region set to `ap-southeast-2`:

```bash
AWS_REGION=ap-southeast-2 ./infra/scripts/create-ecr-repositories.sh
```

The script creates or confirms these repositories and enables image scanning on push:

```text
streaming-auth
streaming-streaming
streaming-admin
streaming-chat
streaming-frontend
```

I confirmed that Jenkins successfully built and pushed all five application images to the ECR registry.

## 6. Jenkins pipeline stages

### Validate

The pipeline checks that:

- `ECR_REGISTRY` is supplied.
- The frontend package file exists.
- All four backend package files exist.
- Docker Compose configuration is valid.
- The Helm chart passes `helm lint`.

### Build Images

The pipeline builds five Docker images and tags each image with the Git commit SHA:

```text
streaming-auth:<commit-sha>
streaming-streaming:<commit-sha>
streaming-admin:<commit-sha>
streaming-chat:<commit-sha>
streaming-frontend:<commit-sha>
```

The frontend production build is performed inside `frontend/Dockerfile`. I removed the separate Jenkins-only frontend build stage because it compiled the frontend twice and used unnecessary memory on the small EC2 instance.

The Dockerfiles use `npm ci` or `npm ci --omit=dev` so that image dependencies are installed reproducibly from the lock files.

### Push Images

The pipeline logs into ECR using the Jenkins AWS credential and pushes all five images.

I added `changeset` conditions to `Build Images` and `Push Images`. A pipeline run with no repository changes should skip image building and pushing. A pipeline run containing a new repository change should build and push new commit-tagged images.

### Deploy to EKS

The EKS deployment stage is optional and runs only when both conditions are true:

- `DEPLOY_TO_EKS` is enabled.
- `EKS_CLUSTER` is supplied.

When enabled, the stage updates kubeconfig, runs `helm upgrade --install`, passes the ECR repositories and image tag to Helm, and waits for the frontend deployment rollout.

## 7. Frontend build failures and fixes

The original pipeline contained this test command:

```groovy
sh 'CI=true npm test -- --watchAll=false'
```

Jest failed to parse axios with an import/module syntax error, so I removed that command as requested.

The frontend build later failed under Jenkins because `CI=true` causes Create React App to treat ESLint warnings as errors. The two actual lint problems were:

- `AuthContext.js` used `handleLogout` inside `useEffect` without declaring it as a dependency.
- `AdminDashboard.js` declared a `theme` variable that was never used.

I fixed both issues and verified the build with:

```bash
CI=true npm run build
```

The build completed successfully. The remaining Browserslist and dependency deprecation messages were warnings and did not stop compilation.

## 8. EKS configuration and creation attempt

I installed `eksctl` on the EC2 instance and prepared the cluster configuration here:

```text
infra/scripts/create-eks-cluster.yaml
```

The current configuration uses:

```yaml
metadata:
  name: streaming-app
  region: ap-southeast-2
  version: "1.35"
managedNodeGroups:
  - name: streaming-workers
    instanceType: t3.small
    minSize: 2
    desiredCapacity: 2
    maxSize: 3
```

The configuration enables EKS control-plane logging for the API, audit, authenticator, controller manager, and scheduler log types.

I also updated the EKS configuration to include the AWS EBS CSI addon. I added the following storage-related configuration to the Helm chart:

- A configurable `gp3` StorageClass using the `ebs.csi.aws.com` provisioner.
- `WaitForFirstConsumer` volume binding.
- Volume expansion support.
- An explicit `storageClassName` for the MongoDB persistent volume claim.

These changes are intended to make MongoDB storage reproducible when creating a new cluster and deploying the Helm chart.

I attempted to create the cluster with:

```bash
eksctl create cluster \
  -f infra/scripts/create-eks-cluster.yaml
```

The command created the CloudFormation stack and waited for the EKS control plane. I interrupted the command while it was waiting, then ran `eksctl delete cluster`. The stack entered `DELETE_IN_PROGRESS`.

Before starting another creation attempt, I need to wait until deletion is complete and confirm that:

```bash
aws eks list-clusters --region ap-southeast-2
```

returns no `streaming-app` cluster. I should not start a second creation while the previous CloudFormation stack still exists.

After cleanup, the intended creation command is:

```bash
eksctl create cluster \
  -f infra/scripts/create-eks-cluster.yaml
```

After creation, I will configure kubectl and verify the worker nodes:

```bash
aws eks update-kubeconfig \
  --region ap-southeast-2 \
  --name streaming-app

kubectl get nodes
kubectl get pods -A
```

### EKS deployment attempt and troubleshooting

After the cluster was created, I updated the kubeconfig and deployed the Helm release using the ECR image tag:

```bash
aws eks update-kubeconfig \
  --region ap-southeast-2 \
  --name streaming-app

helm upgrade --install streaming infra/helm/streaming-app \
  --namespace streaming-app \
  --set images.auth.repository="$ECR_REGISTRY/streaming-auth" \
  --set images.auth.tag="$IMAGE_TAG" \
  --set images.streaming.repository="$ECR_REGISTRY/streaming-streaming" \
  --set images.streaming.tag="$IMAGE_TAG" \
  --set images.admin.repository="$ECR_REGISTRY/streaming-admin" \
  --set images.admin.tag="$IMAGE_TAG" \
  --set images.chat.repository="$ECR_REGISTRY/streaming-chat" \
  --set images.chat.tag="$IMAGE_TAG" \
  --set images.frontend.repository="$ECR_REGISTRY/streaming-frontend" \
  --set images.frontend.tag="$IMAGE_TAG" \
  --set-string global.jwtSecret="$JWT_SECRET" \
  --set global.awsRegion="$AWS_REGION"
```

The first Helm attempt encountered a namespace ownership conflict because the chart defines the `streaming-app` namespace and Helm also created it with `--create-namespace`. I resolved this by adding the Helm ownership labels and annotations to the existing namespace, then installing the release without recreating the namespace.

The frontend pods started successfully, but MongoDB remained `Pending`. The PVC had no StorageClass, and the scheduler reported:

```text
no persistent volumes available for this claim and no storage class is set
```

I installed the EBS CSI addon on the existing cluster. The initial addon controller pods entered `CrashLoopBackOff` because the addon did not have the required IAM permissions. I associated the cluster with an IAM OIDC provider, created the `ebs-csi-controller-sa` IAM service account with the managed `AmazonEBSCSIDriverPolicy`, and restarted the controller deployment. The final result was:

```text
ebs-csi-controller   6/6 Running
ebs-csi-node         3/3 Running
```

The remaining application deployment still needs to be completed. MongoDB storage and the backend pod health should be re-tested on the fresh cluster using the updated EKS and Helm configuration.

## 9. Current status

Completed:

- Jenkins EC2 instance created and configured.
- Jenkins installed and accessible.
- Docker, Docker Compose, AWS CLI, kubectl, Helm, Node.js, npm, and eksctl installed.
- Jenkins Docker permissions configured.
- AWS credentials configured on the EC2 instance.
- Jenkins AWS credential configured with ID `aws-jenkins`.
- ECR repositories created in `ap-southeast-2`.
- Five application images built and pushed to ECR.
- Frontend build and CI lint issues resolved.
- Helm chart and Compose configuration validated by Jenkins.
- EKS configuration prepared.
- EKS cluster created and kubeconfig configured.
- Helm release created in the `streaming-app` namespace.
- Frontend pods successfully started in EKS.
- EBS CSI driver IAM setup tested and controller pods brought to `Running`.
- MongoDB storage automation added to the EKS and Helm configuration.

Not completed yet:

- Stable MongoDB PVC provisioning and MongoDB pod readiness.
- All backend pods becoming ready without restart loops.
- Public frontend access through a LoadBalancer or Ingress.
- CloudWatch application log shipping and alarms.
- End-to-end validation from the deployed frontend.
- Optional SNS and ChatOps notification integration.

## 10. Remaining deployment steps

After recreating the EKS cluster, I will:

1. Wait for the old EKS cluster deletion to finish before creating another cluster with the same name.
2. Create the new cluster from `infra/scripts/create-eks-cluster.yaml`, including the EBS CSI addon.
3. Update kubeconfig and verify the EKS worker nodes.
4. Verify that the EBS CSI controller and node pods are healthy.
5. Deploy the Helm release with the real ECR registry, image tag, JWT secret, S3 bucket, client URL, and ingress settings.
6. Verify MongoDB PVC binding before troubleshooting backend pods.
7. Verify Deployments, Services, Pods, HPA objects, and rollout status.
8. Configure the frontend API URLs for the deployed environment. React `REACT_APP_*` values are compiled into the frontend image at build time, so production URLs must be supplied before building the final frontend image.
9. Install or enable the AWS Load Balancer Controller if an ALB Ingress is required.
10. Configure CloudWatch application log collection and alarms for node CPU, pod restarts, unavailable replicas, ALB 5xx responses, and application errors.
11. Test registration, login, catalogue browsing, video playback, chat, and the admin upload flow.
12. Push the final reviewed repository changes.
13. Submit the repository link and supporting documentation through VLearn.

## 11. Screenshots to add to the final submission

I should add screenshots for the following evidence:

1. EC2 instance details showing the Jenkins host running.
2. Jenkins dashboard showing the pipeline job.
3. Jenkins successful pipeline console output.
4. Jenkins pipeline parameters and SCM configuration.
5. Jenkins credentials page showing the credential ID without exposing the secret value.
6. ECR repository list showing all five repositories.
7. ECR image list showing pushed commit-tagged images.
8. Successful `eksctl create cluster` completion output.
9. EKS cluster details in the AWS console.
10. `kubectl get nodes` showing worker nodes as `Ready`.
11. `kubectl get pods,svc,hpa -n streaming-app` after Helm deployment.
12. Helm release output showing the `streaming` release deployed.
13. The frontend loaded through its public endpoint.
14. CloudWatch log groups and application logs.
15. CloudWatch alarms or a monitoring dashboard.

I will not include screenshots containing passwords, access keys, secret values, kubeconfig contents, or other sensitive information.
