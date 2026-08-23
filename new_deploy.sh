#!/bin/bash

# Azure Infrastructure Setup Script for AI Video Transcription Service
# This script creates the required Azure resources before deploying with Docker

set -e  # Exit on any error

# Configuration Variables
RESOURCE_GROUP="rg-ai-transcription-service"
STORAGE_ACCOUNT="aitranscriberstorage"
APP_SERVICE_PLAN="asp-ai-transcriber"
APP_NAME="ai-video-transcriber-queue-manager"
CONTAINER_NAME="ai-transcriber-files"
LOCATION="westus"

echo "🚀 Azure Infrastructure Setup for AI Video Transcription Service"
echo "================================================================="
echo ""

# Check if Azure CLI is installed
if ! command -v az &> /dev/null; then
    echo "❌ Azure CLI is not installed. Please install it first."
    echo "   macOS: brew install azure-cli"
    echo "   Or visit: https://docs.microsoft.com/en-us/cli/azure/install-azure-cli"
    exit 1
fi

# Check if user is logged in to Azure
if ! az account show &> /dev/null; then
    echo "❌ Not logged in to Azure. Please run 'az login' first."
    exit 1
fi

echo "✅ Prerequisites check passed"
echo ""

# Get current subscription
SUBSCRIPTION_ID=$(az account show --query id -o tsv)
SUBSCRIPTION_NAME=$(az account show --query name -o tsv)
echo "📋 Using Azure Subscription: $SUBSCRIPTION_NAME ($SUBSCRIPTION_ID)"
echo ""

# Create Resource Group
echo "📦 Step 1: Creating Resource Group..."
if az group show --name "$RESOURCE_GROUP" &> /dev/null; then
    echo "   ✅ Resource Group '$RESOURCE_GROUP' already exists"
else
    az group create \
        --name "$RESOURCE_GROUP" \
        --location "$LOCATION"
    echo "   ✅ Resource Group '$RESOURCE_GROUP' created successfully"
fi
echo ""

# Create Storage Account
echo "📦 Step 2: Creating Storage Account..."
if az storage account show --name "$STORAGE_ACCOUNT" --resource-group "$RESOURCE_GROUP" &> /dev/null; then
    echo "   ✅ Storage Account '$STORAGE_ACCOUNT' already exists"
else
    # Storage account names must be globally unique and lowercase
    echo "   Creating storage account: $STORAGE_ACCOUNT"
    az storage account create \
        --name "$STORAGE_ACCOUNT" \
        --resource-group "$RESOURCE_GROUP" \
        --location "$LOCATION" \
        --sku Standard_LRS
    
    echo "   ✅ Storage Account '$STORAGE_ACCOUNT' created successfully"
fi
echo ""

# Create Storage Container
echo "📦 Step 3: Creating Storage Container..."
STORAGE_KEY=$(az storage account keys list \
    --resource-group "$RESOURCE_GROUP" \
    --account-name "$STORAGE_ACCOUNT" \
    --query "[0].value" -o tsv)

if az storage container show \
    --name "$CONTAINER_NAME" \
    --account-name "$STORAGE_ACCOUNT" \
    --account-key "$STORAGE_KEY" &> /dev/null; then
    echo "   ✅ Container '$CONTAINER_NAME' already exists"
else
    az storage container create \
        --name "$CONTAINER_NAME" \
        --account-name "$STORAGE_ACCOUNT" \
        --account-key "$STORAGE_KEY" \
        --public-access off
    echo "   ✅ Container '$CONTAINER_NAME' created successfully"
fi
echo ""

# Create Storage Queue
echo "📦 Step 3.5: Creating Storage Queue..."
QUEUE_NAME="transcription-jobs"
if az storage queue exists \
    --name "$QUEUE_NAME" \
    --account-name "$STORAGE_ACCOUNT" \
    --account-key "$STORAGE_KEY" \
    --query "exists" -o tsv | grep -q "true"; then
    echo "   ✅ Queue '$QUEUE_NAME' already exists"
else
    az storage queue create \
        --name "$QUEUE_NAME" \
        --account-name "$STORAGE_ACCOUNT" \
        --account-key "$STORAGE_KEY"
    echo "   ✅ Queue '$QUEUE_NAME' created successfully"
fi
echo ""

# Create App Service Plan
echo "📦 Step 4: Creating App Service Plan..."
if az appservice plan show --name "$APP_SERVICE_PLAN" --resource-group "$RESOURCE_GROUP" &> /dev/null; then
    echo "   ✅ App Service Plan '$APP_SERVICE_PLAN' already exists"
else
    echo "   Creating App Service Plan: $APP_SERVICE_PLAN (Linux, B1)"
    az appservice plan create \
        --name "$APP_SERVICE_PLAN" \
        --resource-group "$RESOURCE_GROUP" \
        --location "$LOCATION" \
        --is-linux \
        --sku B1
    echo "   ✅ App Service Plan '$APP_SERVICE_PLAN' created successfully"
fi
echo ""

# Create Web App
echo "📦 Step 5: Creating Web App..."
if az webapp show --name "$APP_NAME" --resource-group "$RESOURCE_GROUP" &> /dev/null; then
    echo "   ✅ Web App '$APP_NAME' already exists"
else
    echo "   Creating Web App: $APP_NAME"
    az webapp create \
        --name "$APP_NAME" \
        --resource-group "$RESOURCE_GROUP" \
        --plan "$APP_SERVICE_PLAN" \
        --runtime "PYTHON|3.12"
    echo "   ✅ Web App '$APP_NAME' created successfully"
fi
echo ""

# Configure Web App settings
echo "📦 Step 6: Configuring Web App settings..."
echo "   Setting always-on and timeout configurations..."

# Enable always on (for Basic tier and above)
az webapp config set \
    --name "$APP_NAME" \
    --resource-group "$RESOURCE_GROUP" \
    --always-on true

# Set app settings for longer timeouts and request limits
az webapp config appsettings set \
    --name "$APP_NAME" \
    --resource-group "$RESOURCE_GROUP" \
    --settings \
        WEBSITES_CONTAINER_START_TIME_LIMIT=1800 \
        WEBSITES_ENABLE_APP_SERVICE_STORAGE=false \
        WEBSITES_REQUEST_TIMEOUT=1800 \
        WEBSITES_LOAD_USER_PROFILE=1

echo "   ✅ Web App configuration completed"
echo ""

# Get Web App URL
WEBAPP_URL=$(az webapp show --name "$APP_NAME" --resource-group "$RESOURCE_GROUP" --query defaultHostName -o tsv)

echo ""
echo "🎉 Infrastructure Setup Summary"
echo "================================"
echo "✅ Resource Group: $RESOURCE_GROUP"
echo "✅ Storage Account: $STORAGE_ACCOUNT"
echo "✅ Storage Container: $CONTAINER_NAME"
echo "✅ Storage Queue: transcription-jobs"
echo "✅ App Service Plan: $APP_SERVICE_PLAN"
echo "✅ Web App Name: $APP_NAME"
echo "✅ Web App URL: https://$WEBAPP_URL"
echo ""
echo "📋 Next Steps:"
echo "1. Deploy Docker image:"
echo "   ./deploy_docker.sh"
echo ""
echo "2. Configure environment variables in Azure Portal:"
echo "   - Go to: https://portal.azure.com"
echo "   - Navigate to: $APP_NAME > Configuration > Application settings"
echo "   - Add: AzureWebJobsStorage=<connection-string>"
echo "     (Get from: Storage Account > Access Keys > Connection string)"
echo "   - Add: QUEUE_NAME=transcription-jobs"
echo "   - Add: TRANSCRIPTION_BLOB_URL_PREFIX=https://$STORAGE_ACCOUNT.blob.core.windows.net/$CONTAINER_NAME/transcriptions/"
echo "   - Add: HOST=0.0.0.0"
echo "   - Add: PORT=8000"
echo "   - Add: DEBUG=False"
echo ""
echo "   Note: Alternatively, you can use AZURE_STORAGE_CONNECTION_STRING instead of AzureWebJobsStorage"
echo ""
echo "3. Test the deployment:"
echo "   curl https://$WEBAPP_URL/health"
echo ""
echo "🎉 Infrastructure setup completed successfully!"

