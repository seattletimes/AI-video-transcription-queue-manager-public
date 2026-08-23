# Quick Start Guide - Build and Test Docker Container Locally

## Prerequisites Check

```bash
# Verify Docker is installed and running
docker --version
docker ps

# Verify you have a .env file
ls -la .env
```

## Step-by-Step Instructions

### Step 1: Build the Docker Image

```bash
docker build -t ai-video-transcriber-queue-manager .
```

**Expected output:**
```
[+] Building ...
 => [1/6] FROM ...
 => [2/6] RUN apt-get update ...
 => [3/6] WORKDIR /app
 => [4/6] COPY requirements.txt .
 => [5/6] RUN pip install ...
 => [6/6] COPY . .
 => exporting to image ...
```

**Time:** ~2-5 minutes (first build), ~30 seconds (subsequent builds with cache)

### Step 2: Start the Container

**Option A: Using docker-compose (Recommended)**

```bash
docker-compose up -d
```

**Option B: Using docker run**

```bash
docker run -d \
  --name ai-video-transcriber-queue-manager \
  -p 8000:8000 \
  --env-file .env \
  ai-video-transcriber-queue-manager
```

### Step 3: Check Container Status

```bash
# Check if container is running
docker ps

# View logs (real-time)
docker logs -f ai-video-transcriber-queue-manager

# Or with docker-compose
docker-compose logs -f
```

**Expected log output:**
```
INFO:     Started server process
INFO:     Waiting for application startup.
INFO:     Application startup complete.
INFO:     Uvicorn running on http://0.0.0.0:8000
```

### Step 4: Test the API

```bash
# Health check
curl http://localhost:8000/health

# Expected response:
# {"status":"healthy","service":"ai-video-transcription-queue-manager"}
```

```bash
# Root endpoint
curl http://localhost:8000/

# Expected response:
# {"message":"AI Video Transcription Queue Manager API running"}
```

```bash
# Test transcription (replace with your test video URL)
curl -X POST "http://localhost:8000/transcribe_url" \
  -H "Content-Type: application/json" \
  -d '{
    "url": "https://example.com/media/sample-video.mp4",
    "language": "en-US"
  }'
```

### Step 5: Stop and Clean Up

```bash
# Stop container
docker stop ai-video-transcriber-queue-manager

# Remove container
docker rm ai-video-transcriber-queue-manager

# Or with docker-compose
docker-compose down
```

## Troubleshooting

### Issue: "Cannot connect to Docker daemon"

**Solution:**
```bash
# Start Docker Desktop (macOS/Windows)
# Or start Docker service (Linux)
sudo systemctl start docker
```

### Issue: Environment variables not loading

**Solution:**
- Verify `.env` file exists in project root
- Check `.env` file has correct format (no spaces around `=`)
- For docker-compose, ensure variables are in `.env` file

### Issue: Port 8000 already in use

**Solution:**
```bash
# Change port in docker-compose.yml or use different port
docker run -d -p 8001:8000 --env-file .env ai-video-transcriber-queue-manager
```

### Issue: Container exits immediately

**Solution:**
```bash
# Check logs for errors (real-time)
docker logs -f ai-video-transcriber-queue-manager

# Or view last 100 lines without following
docker logs --tail 100 ai-video-transcriber-queue-manager

# Run container interactively to see errors
docker run -it --env-file .env ai-video-transcriber-queue-manager
```

## Next Steps

- Read [DOCKER_SETUP.md](DOCKER_SETUP.md) for detailed Docker information
- Read [README.md](README.md) for full documentation
- Deploy to Azure: 
  1. Run `./new_deploy.sh` to create Azure infrastructure
  2. Run `./deploy_docker.sh` to deploy the Docker image

