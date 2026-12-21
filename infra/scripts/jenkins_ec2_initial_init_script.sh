#!/usr/bin/env bash
set -Eeuo pipefail

# Jenkins EC2 bootstrap script for Amazon Linux 2023.
# Run as EC2 user-data or as root after SSHing to the instance.
# Jenkins plugins are installed separately from the Jenkins UI after the
# initial setup wizard creates the administrator account.

exec > >(tee -a /var/log/jenkins-ec2-init.log | logger -t jenkins-ec2-init -s 2>/dev/console) 2>&1

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run this script as root or through EC2 user-data."
  exit 1
fi

echo "Updating Amazon Linux packages..."
dnf update -y

echo "Installing Java, download tools, and utilities..."
# Amazon Linux 2023 already includes curl-minimal, which provides the curl
# command. Installing the full curl package alongside it causes a package
# conflict, so do not request curl here.
dnf install -y java-21-amazon-corretto wget unzip tar gzip git nodejs npm
java -version
node --version
npm --version

echo "Installing Jenkins repository and package..."
wget -qO /etc/yum.repos.d/jenkins.repo \
  https://pkg.jenkins.io/rpm-stable/jenkins.repo
rpm --import https://pkg.jenkins.io/rpm-stable/jenkins.io-2026.key
dnf install -y jenkins

echo "Installing Docker..."
dnf install -y docker
systemctl enable --now docker

echo "Installing Docker Compose v2 CLI plugin..."
docker_compose_plugin_dir=/usr/local/lib/docker/cli-plugins
mkdir -p "$docker_compose_plugin_dir"
curl -fsSL \
  https://github.com/docker/compose/releases/latest/download/docker-compose-linux-x86_64 \
  -o "$docker_compose_plugin_dir/docker-compose"
chmod 0755 "$docker_compose_plugin_dir/docker-compose"
docker compose version

echo "Allowing ec2-user and jenkins to access Docker..."
groupadd -f docker
usermod -aG docker ec2-user
usermod -aG docker jenkins

echo "Installing AWS CLI..."
if ! command -v aws >/dev/null 2>&1; then
  curl -fsSL https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip -o /tmp/awscliv2.zip
  rm -rf /tmp/aws
  unzip -q /tmp/awscliv2.zip -d /tmp
  /tmp/aws/install
fi
aws --version

echo "Installing kubectl..."
kubectl_version="$(curl -fsSL https://dl.k8s.io/release/stable.txt)"
curl -fsSLo /tmp/kubectl \
  "https://dl.k8s.io/release/${kubectl_version}/bin/linux/amd64/kubectl"
install -o root -g root -m 0755 /tmp/kubectl /usr/local/bin/kubectl
rm -f /tmp/kubectl
kubectl version --client

echo "Installing eksctl..."
case "$(uname -m)" in
  x86_64)
    eksctl_arch="amd64"
    ;;
  aarch64)
    eksctl_arch="arm64"
    ;;
  *)
    echo "Unsupported architecture for eksctl: $(uname -m)"
    exit 1
    ;;
esac
eksctl_platform="$(uname -s)_${eksctl_arch}"
curl -fsSLo /tmp/eksctl.tar.gz \
  "https://github.com/eksctl-io/eksctl/releases/latest/download/eksctl_${eksctl_platform}.tar.gz"
tar -xzf /tmp/eksctl.tar.gz -C /tmp eksctl
install -o root -g root -m 0755 /tmp/eksctl /usr/local/bin/eksctl
rm -f /tmp/eksctl.tar.gz /tmp/eksctl
eksctl version

echo "Installing Helm..."
curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
helm version

echo "Starting Jenkins..."
systemctl enable --now jenkins
systemctl restart jenkins

echo
echo "Software installation completed."
echo "Jenkins status:"
systemctl --no-pager --full status jenkins || true
echo
echo "Docker status:"
systemctl --no-pager --full status docker || true
echo
echo "Jenkins initial administrator password:"
if [[ -f /var/lib/jenkins/secrets/initialAdminPassword ]]; then
  cat /var/lib/jenkins/secrets/initialAdminPassword
else
  echo "Not available yet; check: sudo journalctl -u jenkins -n 100 --no-pager"
fi
echo
echo "Important: log out and reconnect before testing Docker as ec2-user."
echo "Then run: docker ps"
echo "For Jenkins Docker access, verify with: sudo -u jenkins docker ps"
echo "For Jenkins Compose access, verify with: sudo -u jenkins docker compose version"
