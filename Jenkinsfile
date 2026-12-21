pipeline {
  agent any
  options { timestamps(); disableConcurrentBuilds(); buildDiscarder(logRotator(numToKeepStr: '10')) }
  parameters {
    string(name: 'AWS_REGION', defaultValue: 'ap-south-1', description: 'AWS region containing ECR and EKS')
    string(name: 'ECR_REGISTRY', defaultValue: '', description: 'Account registry, for example 123456789012.dkr.ecr.ap-south-1.amazonaws.com')
    string(name: 'EKS_CLUSTER', defaultValue: '', description: 'EKS cluster name for deployment')
    string(name: 'HELM_RELEASE', defaultValue: 'streaming', description: 'Helm release name')
    booleanParam(name: 'DEPLOY_TO_EKS', defaultValue: false, description: 'Deploy after pushing images')
  }
  environment {
    IMAGE_TAG = "${env.GIT_COMMIT ?: 'local'}"
    CHART = 'infra/helm/streaming-app'
  }
  stages {
    stage('Validate') {
      steps {
        sh 'test -n "$ECR_REGISTRY" || { echo "Set the ECR_REGISTRY parameter"; exit 1; }'
        sh 'test -f frontend/package.json'
        sh 'for service in authService streamingService adminService chatService; do test -f backend/$service/package.json; done'
        sh 'docker compose config >/dev/null'
      }
    }
    stage('Build and Test Frontend') {
      steps {
        dir('frontend') {
          sh 'npm ci'
          sh 'CI=true npm test -- --watchAll=false'
          sh 'npm run build'
        }
      }
    }
    stage('Build Images') {
      steps {
        sh "docker build -t ${params.ECR_REGISTRY}/streaming-auth:${env.IMAGE_TAG} backend/authService"
        sh "docker build -t ${params.ECR_REGISTRY}/streaming-streaming:${env.IMAGE_TAG} -f backend/streamingService/Dockerfile backend"
        sh "docker build -t ${params.ECR_REGISTRY}/streaming-admin:${env.IMAGE_TAG} -f backend/adminService/Dockerfile backend"
        sh "docker build -t ${params.ECR_REGISTRY}/streaming-chat:${env.IMAGE_TAG} -f backend/chatService/Dockerfile backend"
        sh "docker build -t ${params.ECR_REGISTRY}/streaming-frontend:${env.IMAGE_TAG} frontend"
      }
    }
    stage('Push Images') {
      steps {
        withCredentials([[$class: 'AmazonWebServicesCredentialsBinding', credentialsId: 'aws-jenkins']]) {
          sh 'aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$ECR_REGISTRY"'
          sh "docker push ${params.ECR_REGISTRY}/streaming-auth:${env.IMAGE_TAG}"
          sh "docker push ${params.ECR_REGISTRY}/streaming-streaming:${env.IMAGE_TAG}"
          sh "docker push ${params.ECR_REGISTRY}/streaming-admin:${env.IMAGE_TAG}"
          sh "docker push ${params.ECR_REGISTRY}/streaming-chat:${env.IMAGE_TAG}"
          sh "docker push ${params.ECR_REGISTRY}/streaming-frontend:${env.IMAGE_TAG}"
        }
      }
    }
    stage('Deploy to EKS') {
      when { expression { params.DEPLOY_TO_EKS && params.EKS_CLUSTER?.trim() } }
      steps {
        withCredentials([[$class: 'AmazonWebServicesCredentialsBinding', credentialsId: 'aws-jenkins']]) {
          sh 'aws eks update-kubeconfig --region "$AWS_REGION" --name "$EKS_CLUSTER"'
          sh "helm upgrade --install ${params.HELM_RELEASE} ${env.CHART} --namespace streaming-app --create-namespace --set images.auth.repository=${params.ECR_REGISTRY}/streaming-auth --set images.auth.tag=${env.IMAGE_TAG} --set images.streaming.repository=${params.ECR_REGISTRY}/streaming-streaming --set images.streaming.tag=${env.IMAGE_TAG} --set images.admin.repository=${params.ECR_REGISTRY}/streaming-admin --set images.admin.tag=${env.IMAGE_TAG} --set images.chat.repository=${params.ECR_REGISTRY}/streaming-chat --set images.chat.tag=${env.IMAGE_TAG} --set images.frontend.repository=${params.ECR_REGISTRY}/streaming-frontend --set images.frontend.tag=${env.IMAGE_TAG}"
          sh "kubectl rollout status deployment/${params.HELM_RELEASE}-streaming-app-frontend -n streaming-app --timeout=5m"
        }
      }
    }
  }
}

