# AI Transcription Service - FastAPI

A FastAPI application that transcribes audio/video files using OpenAI Whisper API with intelligent chunking for large files. Files are stored in Azure Blob Storage for persistence and re-processing.

## Features

- **URL Transcription**: Download and transcribe from video URLs
- **Large File Support**: Automatic chunking for files > 25MB
- **File Persistence**: Stores videos, audio, and transcriptions in Azure Blob Storage
- **RESTful API**: Clean FastAPI endpoints with automatic documentation

## API Endpoints

### 1. Transcribe from URL
**POST** `/transcribe`

```json
{
  "url": "https://example.com/media/sample-video.mp4",
  "language": "en-US"
}
```

### 2. Health Check
**GET** `/health`

## Environment Settings

Create a `.env` file in the project root:

```bash
# Copy the example file
cp env.example .env

# Edit the .env file with your settings
nano .env
```

**Required:**
```bash
OPENAI_API_KEY=your-openai-api-key-here
AZURE_STORAGE_ACCOUNT_NAME=your-storage-account-name
AZURE_STORAGE_CONTAINER_NAME=ai-transcriber-files
```

**Optional:**
```bash
HOST=0.0.0.0
PORT=8000
DEBUG=True
CHUNK_DURATION_MINUTES=20
AUDIO_SAMPLE_RATE=16000
AUDIO_BITRATE=128k
DOWNLOAD_TIMEOUT=1800
TRANSCRIPTION_TIMEOUT=600
```

## Quick Start with Docker (Recommended)

The easiest way to run this service is using Docker, which includes all dependencies.

```bash
# Build the Docker image
docker build -t ai-video-transcriber-queue-manager .

# Run with docker-compose (recommended)
docker-compose up -d

# Or run directly with docker
docker run -d \
  --name ai-video-transcriber-queue-manager \
  -p 8000:8000 \
  --env-file .env \
  ai-video-transcriber-queue-manager

# Test the API
curl http://localhost:8000/health
```

See [DOCKER_SETUP.md](DOCKER_SETUP.md) for detailed Docker instructions.

## Local Development Setup (Without Docker)

```bash
# Create virtual environment
python -m venv .venv
source .venv/bin/activate  # Windows: .venv\Scripts\activate

# Install Python dependencies
pip install -r requirements.txt

# Create .env file with your OpenAI API key
cp env.example .env
# Edit .env file and add your OPENAI_API_KEY

# Start the server
python start_server.py
```

## Azure Blob Storage Setup

Before running the application, you need to set up Azure Blob Storage. This provides production-parity storage with persistent file storage that survives server restarts.

### Prerequisites

1. **Azure Account**: You need an active Azure subscription
2. **Azure CLI**: Install and login to Azure
3. **Storage Account**: Create an Azure Storage Account

### Setup Steps

#### 1. Install Azure CLI

```bash
# macOS
brew install azure-cli

# Or download from: https://docs.microsoft.com/en-us/cli/azure/install-azure-cli
```

#### 2. Login to Azure

```bash
az login
```

#### 3. Deploy Azure Infrastructure

Run the setup script to create all required Azure resources:

```bash
# Deploy Azure infrastructure (resource group, storage account, app service plan, web app)
./new_deploy.sh
```

This script will create:
- Resource group: `rg-ai-transcription-service`
- Storage account: `aitranscriberstorage`
- Storage container: `ai-transcriber-files`
- App Service Plan: `asp-ai-transcriber`
- Web App: `ai-video-transcriber-queue-manager`

**Alternative: Manual Setup**
If you prefer to create resources manually, you can use Azure CLI commands (see the script for details) or use the Azure Portal.

#### 4. Authentication Options

Azure provides several ways to authenticate locally:

**Option A: Azure CLI Authentication (Recommended)**
```bash
# Login to Azure CLI
az login

# The DefaultAzureCredential will automatically use your CLI credentials
```

**Option B: Service Principal Authentication**
```bash
# Create a service principal
az ad sp create-for-rbac --name "ai-transcriber-local" --role "Storage Blob Data Contributor" --scopes "/subscriptions/YOUR_SUBSCRIPTION_ID/resourceGroups/rg-ai-transcription-service"

# Set environment variables
export AZURE_CLIENT_ID="your-client-id"
export AZURE_CLIENT_SECRET="your-client-secret"
export AZURE_TENANT_ID="your-tenant-id"
```

**Option C: Connection String Authentication**
```bash
# Get connection string
az storage account show-connection-string --name aitranscriberstorage --resource-group rg-ai-transcription-service

# Set environment variable
export AZURE_STORAGE_CONNECTION_STRING="your-connection-string"
```

### Troubleshooting

**"Azure services not initialized"**
- Check if `AZURE_STORAGE_ACCOUNT_NAME` is set
- Verify you're logged in with `az login`
- Check if the storage account exists

**"Authentication failed"**
- Try `az login` again
- Check if your account has access to the storage account
- Verify the storage account name is correct

**"Container not found"**
- The container should be created automatically
- Check if you have permissions to create containers
- Verify the container name is correct

## File Storage Structure

The application uses Azure Blob Storage for persistent file storage:

```
Azure Blob Storage Container: ai-transcriber-files
├── videos/           # Original video files
├── audio/           # Extracted audio files  
└── transcriptions/  # JSON transcription results
```

### Benefits of Using Azure Blob Storage

1. **Real Storage**: Files persist between server restarts
2. **Production Testing**: Test the exact same setup as production
3. **Scalability**: Built for cloud-scale applications
4. **Integration**: Seamless Azure ecosystem integration
5. **Reliability**: Enterprise-grade storage with redundancy

### Cost Considerations

- Azure Storage has a free tier (5GB)
- Pay-per-use pricing for additional storage
- Consider using Azure Storage Emulator for development (free)

## Azure App Service Deployment (Docker)

### Prerequisites

1. **Docker**: Docker installed and running locally
2. **Azure CLI**: Installed and logged in (`az login`)
3. **Azure Infrastructure**: Resource group, Container Registry, App Service Plan, and Web App created

### Deployment Steps

#### 1. Create Azure Infrastructure (One-time)

```bash
# Create Resource Group, Storage Account, App Service Plan, and Web App
./new_deploy.sh
```

This creates:
- Resource group: `rg-ai-transcription-service`
- Storage account: `aitranscriberstorage`
- Storage container: `ai-transcriber-files`
- App Service Plan: `asp-ai-transcriber`
- Web App: `ai-video-transcriber-queue-manager`

#### 2. Deploy Docker Image

```bash
# Build and deploy Docker image to Azure
./deploy_docker.sh
```

This script will:
- Build the Docker image locally
- Create Azure Container Registry (if needed)
- Push image to Azure Container Registry
- Deploy to Azure Web App
- Configure container settings

#### 3. Configure Environment Variables

After deployment, configure environment variables in Azure Portal:

1. Go to [Azure Portal](https://portal.azure.com)
2. Navigate to: `ai-video-transcriber-queue-manager` > Configuration > Application settings
3. Add the following application settings:

```bash
OPENAI_API_KEY=your-openai-api-key
AZURE_STORAGE_ACCOUNT_NAME=aitranscriberstorage
AZURE_STORAGE_CONTAINER_NAME=ai-transcriber-files
HOST=0.0.0.0
PORT=8000
DEBUG=False
DOWNLOAD_TIMEOUT=1800
TRANSCRIPTION_TIMEOUT=600
CHUNK_DURATION_MINUTES=20
AUDIO_SAMPLE_RATE=16000
AUDIO_BITRATE=128k
```

#### 4. Verify Deployment

```bash
# Get Web App URL
WEBAPP_URL=$(az webapp show --name ai-video-transcriber-queue-manager --resource-group rg-ai-transcription-service --query defaultHostName -o tsv)

# Test health endpoint
curl https://$WEBAPP_URL/health

# View logs
az webapp log tail --name ai-video-transcriber-queue-manager --resource-group rg-ai-transcription-service
```

For detailed Docker setup instructions, see [DOCKER_SETUP.md](DOCKER_SETUP.md).

## Large File Support

- **Files ≤ 25MB**: Direct OpenAI Whisper API
- **Files > 25MB**: Automatic chunking (20-minute segments)
- **Chunking**: Processes each chunk separately and stitches results
- **Timestamps**: Each chunk includes start/end time information

## Technical Features

- **Azure App Service Optimized**: No system-level dependencies required
- **SSL Certificate Support**: Handles corporate proxy environments (Zscaler, etc.)
- **Memory Efficient**: Streaming audio processing for large files
- **Reliable Deployment**: Automated Azure infrastructure setup

## Testing

```bash
# Test URL transcription
curl -X POST "http://localhost:8000/transcribe" \
  -H "Content-Type: application/json" \
  -d '{
    "url": "https://example.com/media/sample-video.mp4",
    "language": "en-US"
  }'
```

## API Documentation

Once running, visit:
- **Swagger UI**: http://localhost:8000/docs
- **ReDoc**: http://localhost:8000/redoc
