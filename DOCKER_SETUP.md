# Docker Setup and Deployment Guide

This guide explains how to build, test, and deploy the AI Video Transcription Service using Docker.

## Prerequisites

- Docker installed and running on your machine
- Azure CLI installed and configured
- Azure account with appropriate permissions
- `.env` file configured with required environment variables

## Local Development

### 1. Build the Docker Image

```bash
docker build -t ai-video-transcriber-queue-manager .
```

### 2. Test Locally with Docker Run

```bash
docker run -d \
  --name ai-video-transcriber-queue-manager \
  -p 8000:8000 \
  --env-file .env \
  ai-video-transcriber-queue-manager
```

Or use the provided docker-compose file:

```bash
docker-compose up -d
```

### 3. Verify the Container is Running

```bash
# Check container status
docker ps

# View logs (real-time)
docker logs -f ai-video-transcriber-queue-manager

# Or with docker-compose
docker-compose logs -f
```

### 4. Test the API

```bash
# Health check
curl http://localhost:8000/health

# Enqueue a transcription job (replace with your test URL)
curl -X POST "http://localhost:8000/transcribe_url" \
  -H "Content-Type: application/json" \
  -d '{
    "url": "https://example.com/media/sample-video.mp4",
    "language": "en-US"
  }'
```

### 5. Stop and Remove Container

```bash
# Stop container
docker stop ai-video-transcriber-queue-manager
docker rm ai-video-transcriber-queue-manager

# Or with docker-compose
docker-compose down
```

## Docker Image Details

### Base Image
- `python:3.12-slim` - Lightweight Python 3.12 image

### System Packages Installed
- `curl` - For health checks

### Image Size
- Base: ~150MB
- With dependencies: ~500-600MB

## Azure Deployment

### 1. Initial Setup (One-time)

```bash
# Create Azure infrastructure (Resource Group, Storage Account, App Service Plan, Web App)
./new_deploy.sh
```

This script will create:
- Resource Group: `rg-ai-transcription-service`
- Storage Account: `aitranscriberstorage`
- Storage Container: `ai-transcriber-files`
- App Service Plan: `asp-ai-transcriber`
- Web App: `ai-video-transcriber-queue-manager`

### 2. Deploy Docker Image

```bash
# Build and deploy to Azure Container Registry and Web App
./deploy_docker.sh
```

This script will:
1. Build the Docker image locally
2. Create Azure Container Registry (if needed)
3. Push image to Azure Container Registry
4. Deploy to Azure Web App
5. Restart the Web App

### 3. Configure Environment Variables

After deployment, configure environment variables in Azure Portal:

1. Go to [Azure Portal](https://portal.azure.com)
2. Navigate to: `ai-video-transcriber-queue-manager` > Configuration > Application settings
3. Add the following variables:
   - `AzureWebJobsStorage` - Connection string for the queue storage account (or `AZURE_STORAGE_CONNECTION_STRING`)
   - `TRANSCRIPTION_BLOB_URL_PREFIX` - Prefix used to build/read `transcription_url`, e.g. `https://<storage-account>.blob.core.windows.net/ai-transcriber-files/transcriptions/`
   - `QUEUE_NAME` - Queue name (default: `transcription-jobs`) - must match the [Processor](https://github.com/seattletimes/AI-video-transcription-processor-public)'s queue
   - `HOST=0.0.0.0`
   - `PORT=8000`
   - `DEBUG=False`

### 4. Verify Deployment

```bash
# Get Web App URL
WEBAPP_URL=$(az webapp show --name ai-video-transcriber-queue-manager --resource-group rg-ai-transcription-service --query defaultHostName -o tsv)

# Test health endpoint
curl https://$WEBAPP_URL/health

# View logs
az webapp log tail --name ai-video-transcriber-queue-manager --resource-group rg-ai-transcription-service
```

## Troubleshooting

### Container Won't Start

```bash
# Check logs (real-time)
docker logs -f ai-video-transcriber-queue-manager

# Or view last 100 lines without following
docker logs --tail 100 ai-video-transcriber-queue-manager
```

### Environment Variables Not Loading

- Ensure `.env` file exists and has correct values
- For docker-compose, ensure variables are set in `.env` file
- For Azure, verify Application Settings in Azure Portal

## Development Workflow

1. **Make code changes**
2. **Rebuild image**: `docker build -t ai-video-transcriber-queue-manager .`
3. **Test locally**: `docker-compose up`
4. **Deploy to Azure**: `./deploy_docker.sh`

## Image Optimization

The current Dockerfile uses multi-stage caching for faster rebuilds. To further optimize:

- Use `.dockerignore` to exclude unnecessary files
- Consider using Alpine-based images for smaller size (may require additional dependencies)
- Use Docker BuildKit for parallel builds

## Clean Up

```bash
# Remove local images
docker rmi ai-video-transcriber-queue-manager

# Remove unused Docker resources
docker system prune -a
```

