#!/bin/bash

# Azure Web App Docker Deployment Script for AI Video Transcription Service
# This script builds a Docker image and deploys it to Azure Container Registry and Web App

set -e  # Exit on any error

# Configuration Variables
RESOURCE_GROUP="rg-ai-transcription-service"
APP_NAME="ai-video-transcriber-queue-manager"
ACR_NAME="aitranscriberacr"  # Azure Container Registry name (must be globally unique)
IMAGE_NAME="${APP_NAME}:latest"
LOCATION="westus"

echo "🚀 Starting Docker Deployment for AI Video Transcription Service"
echo "================================================================="

# Check if Azure CLI is installed
if ! command -v az &> /dev/null; then
    echo "❌ Azure CLI is not installed. Please install it first."
    exit 1
fi

# Check if Docker is installed
if ! command -v docker &> /dev/null; then
    echo "❌ Docker is not installed. Please install it first."
    exit 1
fi

# Check if user is logged in to Azure
if ! az account show &> /dev/null; then
    echo "❌ Not logged in to Azure. Please run 'az login' first."
    exit 1
fi

echo "✅ Prerequisites check passed"

# Create Azure Container Registry if it doesn't exist
echo "🔍 Checking Azure Container Registry: $ACR_NAME"
if ! az acr show --name "$ACR_NAME" --resource-group "$RESOURCE_GROUP" &> /dev/null; then
    echo "📦 Creating Azure Container Registry: $ACR_NAME"
    az acr create \
        --name "$ACR_NAME" \
        --resource-group "$RESOURCE_GROUP" \
        --sku "Basic" \
        --admin-enabled true
    echo "✅ Container Registry created successfully"
else
    echo "✅ Container Registry '$ACR_NAME' already exists"
fi

# Get ACR login server
ACR_LOGIN_SERVER=$(az acr show --name "$ACR_NAME" --resource-group "$RESOURCE_GROUP" --query loginServer -o tsv)
FULL_IMAGE_NAME="${ACR_LOGIN_SERVER}/${IMAGE_NAME}"

# Enable managed identity for the web app (if not already enabled)
echo "🔐 Configuring managed identity for web app..."
WEBAPP_IDENTITY=$(az webapp identity show --name "$APP_NAME" --resource-group "$RESOURCE_GROUP" --query principalId -o tsv 2>/dev/null || echo "")

if [ -z "$WEBAPP_IDENTITY" ]; then
    echo "   Enabling managed identity..."
    WEBAPP_IDENTITY=$(az webapp identity assign \
        --name "$APP_NAME" \
        --resource-group "$RESOURCE_GROUP" \
        --query principalId -o tsv)
    echo "   ✅ Managed identity enabled"
else
    echo "   ✅ Managed identity already enabled"
fi

# Grant AcrPull permission to the managed identity
echo "🔐 Granting ACR pull permissions to web app managed identity..."
ACR_ID=$(az acr show --name "$ACR_NAME" --resource-group "$RESOURCE_GROUP" --query id -o tsv)
az role assignment create \
    --assignee "$WEBAPP_IDENTITY" \
    --role "AcrPull" \
    --scope "$ACR_ID" \
    --output none 2>/dev/null || echo "   (Role assignment may already exist)"

echo "📦 Building Docker image for linux/amd64 platform..."
docker build --platform linux/amd64 -t "$IMAGE_NAME" .

echo "🏷️  Tagging image for Azure Container Registry..."
docker tag "$IMAGE_NAME" "$FULL_IMAGE_NAME"

echo "🔐 Logging into Azure Container Registry..."
az acr login --name "$ACR_NAME"

echo "📤 Pushing image to Azure Container Registry..."
docker push "$FULL_IMAGE_NAME"

echo "🚀 Deploying to Azure Web App..."
# Use managed identity for authentication (no username/password needed)
az webapp config container set \
    --name "$APP_NAME" \
    --resource-group "$RESOURCE_GROUP" \
    --docker-custom-image-name "$FULL_IMAGE_NAME" \
    --docker-registry-server-url "https://${ACR_LOGIN_SERVER}"

# Restart the web app to pick up the new image
echo "🔄 Restarting Web App..."
az webapp restart \
    --name "$APP_NAME" \
    --resource-group "$RESOURCE_GROUP"

# Get Web App URL
WEBAPP_URL=$(az webapp show --name "$APP_NAME" --resource-group "$RESOURCE_GROUP" --query defaultHostName -o tsv)

echo ""
echo "🎉 Deployment Summary"
echo "======================"
echo "✅ Container Registry: $ACR_NAME"
echo "✅ Image: $FULL_IMAGE_NAME"
echo "✅ Web App Name: $APP_NAME"
echo "✅ Web App URL: https://$WEBAPP_URL"
echo ""
echo "📋 Next Steps:"
echo "1. Configure environment variables in Azure Portal:"
echo "   - Go to: https://portal.azure.com"
echo "   - Navigate to: $APP_NAME > Configuration > Application settings"
echo "   - Add: AzureWebJobsStorage=<connection-string>"
echo "     (Get from: Storage Account > Access Keys > Connection string)"
echo "   - Add: QUEUE_NAME=transcription-jobs"
echo "   - Add: TRANSCRIPTION_BLOB_URL_PREFIX=https://<storage-account>.blob.core.windows.net/<container>/transcriptions/"
echo "   - Add: HOST=0.0.0.0"
echo "   - Add: PORT=8000"
echo "   - Add: DEBUG=False"
echo ""
echo "2. Test the deployment:"
echo "   curl https://$WEBAPP_URL/health"
echo ""
echo "3. View logs:"
echo "   az webapp log tail --name $APP_NAME --resource-group $RESOURCE_GROUP"
echo ""

echo "🎉 Docker deployment completed successfully!"

