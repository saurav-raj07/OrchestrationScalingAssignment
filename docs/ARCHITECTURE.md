# StreamingApp architecture

```mermaid
flowchart LR
    User[Browser] --> Ingress[ALB / Ingress]
    Ingress --> Frontend[React frontend\nNginx pods]
    Frontend --> Auth[Auth service]
    Frontend --> Streaming[Streaming service]
    Frontend --> Admin[Admin service]
    Frontend --> Chat[Chat service + Socket.IO]
    Auth --> Mongo[(MongoDB)]
    Streaming --> Mongo
    Admin --> Mongo
    Chat --> Mongo
    Streaming --> S3[(Amazon S3 / CDN)]
    Admin --> S3
    Jenkins[Jenkins webhook pipeline] --> ECR[Amazon ECR]
    ECR --> Frontend
    ECR --> Auth
    ECR --> Streaming
    ECR --> Admin
    ECR --> Chat
    EKS[EKS cluster] --> CloudWatch[CloudWatch Logs, metrics, alarms]
```

The frontend and each backend service are independently containerized. Kubernetes keeps backend services internal with ClusterIP Services; only the frontend is intended to be exposed through an ALB-backed Ingress. Backend Deployments start with two replicas and have CPU-based Horizontal Pod Autoscalers with a maximum of six replicas.

## Production configuration note

Create the frontend image with public API URLs for the environment being deployed. React reads `REACT_APP_*` values during `npm run build`, so changing Kubernetes environment variables after the image is built will not change those URLs. For example:

```bash
docker build -t "$ECR_REGISTRY/streaming-frontend:$IMAGE_TAG" frontend \
  --build-arg REACT_APP_AUTH_API_URL=https://app.example.com/auth-api \
  --build-arg REACT_APP_STREAMING_API_URL=https://app.example.com/streaming-api \
  --build-arg REACT_APP_ADMIN_API_URL=https://app.example.com/admin-api \
  --build-arg REACT_APP_CHAT_API_URL=https://app.example.com/chat-api \
  --build-arg REACT_APP_CHAT_SOCKET_URL=https://app.example.com
```

The exact URLs depend on the chosen ALB path-routing rules. Keep the local Compose defaults for local development and pass environment-specific values in Jenkins or a separate, uncommitted build configuration.

