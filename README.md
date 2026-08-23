# AI Video Transcription Queue Manager

A lightweight FastAPI service that enqueues video transcription jobs onto an Azure Storage Queue and lets clients poll for the finished transcription text. It is the **client-facing half** of a two-repo pipeline: this service exposes the public HTTP API, while a separate worker does the actual downloading, audio extraction, and transcription.

**This service does no transcription itself.** It only writes job messages to a queue and reads result JSON files back from Blob Storage.

## Related Repository

- **[AI Video Transcription Processor](https://github.com/seattletimes/AI-video-transcription-processor-public)** — the worker that does the real work. It polls the same Azure Storage Queue this service writes to, then:
  - Downloads the video from the submitted URL
  - Extracts audio with `ffmpeg` and chunks it if needed (files > 25MB, in 10-minute segments)
  - Transcribes each chunk with the OpenAI Whisper API and concatenates the results
  - Uploads the final transcription JSON to the same Blob Storage container this service reads from
  - Runs as an Azure Container App and scales from 0 to 10 replicas via KEDA based on queue length

Both repos must point at the **same Azure Storage Queue and Blob Storage container**, and agree on the same queue message schema, to interoperate. See [Contract with the Processor](#contract-with-the-processor) below.

## Architecture

```
Client → THIS SERVICE (FastAPI) → Azure Storage Queue (transcription-jobs) → Processor (separate repo, ACA worker)
                ↑                                                                        │
                └──────────────────── Blob Storage (transcription JSON) ←────────────────┘
```

1. Client calls `POST /transcribe_url` on this service with a video URL.
2. This service generates a `job_id` and `blob_file_name`, enqueues `{job_id, url, language, blob_file_name}` onto the `transcription-jobs` queue, and immediately returns a `transcription_url` — the future location of the result blob.
3. The **Processor** (separate repo) picks the message off the queue, transcribes the video, and uploads the result JSON to that exact blob location.
4. Client polls `POST /get_transcription_text` on this service with the `transcription_url`. This service fetches that blob over HTTP and reports `"pending"` (blob not there yet, or has no `transcription` field) or `"completed"` (with the text).

This service has no knowledge of whether a job succeeded, failed, or is still processing beyond "is there a readable JSON at this URL yet" — all real job state lives in the queue and in the blob the Processor writes.

## Contract with the Processor

These two repos are independently deployable but share:

- **The same Azure Storage Queue** (`QUEUE_NAME`, default `transcription-jobs`) — this service enqueues, the Processor dequeues.
- **The same Blob Storage container** (`ai-transcriber-files`, under `transcriptions/`) — the Processor writes `transcriptions/{blob_file_name}`, this service reads it back via `TRANSCRIPTION_BLOB_URL_PREFIX` + `blob_file_name`.
- **The queue message schema**: `{"job_id": "...", "url": "...", "language": "en-US", "blob_file_name": "transcription_XXXXXX.json"}`. Changing this schema requires a matching change in the Processor.

If you're only running this service, you can exercise the API end-to-end without the Processor — `POST /transcribe_url` will succeed and enqueue a message — but `POST /get_transcription_text` will report `"pending"` forever unless something is actually draining the queue and writing the result blob.

## API Endpoints

### 1. Enqueue a transcription job
**POST** `/transcribe_url`

```json
{
  "url": "https://example.com/media/sample-video.mp4",
  "language": "en-US"
}
```

Returns:
```json
{
  "ok": true,
  "message": "Transcription job enqueued successfully",
  "job_id": "job_123456",
  "transcription_url": "https://<storage-account>.blob.core.windows.net/ai-transcriber-files/transcriptions/transcription_123456.json"
}
```

### 2. Poll for the transcription result
**POST** `/get_transcription_text`

```json
{
  "transcription_url": "https://<storage-account>.blob.core.windows.net/ai-transcriber-files/transcriptions/transcription_123456.json"
}
```

Returns `"transcription_status": "pending"` (with `transcription_text: null`) until the Processor has written the result, then `"completed"` with the text.

### 3. Health check
**GET** `/health`

### 4. Root
**GET** `/`

See [openapi.yaml](openapi.yaml) for the full request/response schemas.

## Environment Settings

Create a `.env` file in the project root:

```bash
cp env.example .env
# then edit .env with your settings
```

**Required:**
```bash
# Connection string for the queue storage account (either name works)
AzureWebJobsStorage=DefaultEndpointsProtocol=https;AccountName=...;AccountKey=...;EndpointSuffix=core.windows.net
# AZURE_STORAGE_CONNECTION_STRING=DefaultEndpointsProtocol=https;AccountName=...;AccountKey=...;EndpointSuffix=core.windows.net

# Prefix used to build/read transcription_url — must point at the same container the Processor writes to
TRANSCRIPTION_BLOB_URL_PREFIX=https://<storage-account>.blob.core.windows.net/ai-transcriber-files/transcriptions/
```

**Optional:**
```bash
QUEUE_NAME=transcription-jobs   # must match the Processor's QUEUE_NAME
HOST=0.0.0.0
PORT=8000
DEBUG=True
```

Note: this service never talks to OpenAI and doesn't need blob write credentials — it only does an HTTP `GET` on the `transcription_url` it already knows. Those credentials (`OPENAI_API_KEY`, blob account name/key) belong to the **Processor's** environment, not this one.

## Quick Start with Docker (Recommended)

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

# Create .env file
cp env.example .env
# Edit .env with your Azure Storage settings

# Start the server
python start_server.py
```

## Azure Deployment

### 1. Create Azure Infrastructure (One-time)

```bash
./new_deploy.sh
```

This creates:
- Resource group: `rg-ai-transcription-service`
- Storage account: `aitranscriberstorage`
- Storage container: `ai-transcriber-files`
- Storage queue: `transcription-jobs`
- App Service Plan: `asp-ai-transcriber`
- Web App: `ai-video-transcriber-queue-manager`

### 2. Deploy the Docker Image

```bash
./deploy_docker.sh
```

Builds the image, pushes it to Azure Container Registry, and deploys it to the Web App using managed identity (no registry credentials needed on the app).

### 3. Configure Environment Variables

After running either script, set these in the Web App's Configuration > Application settings (both scripts print the exact values to add):

```bash
AzureWebJobsStorage=<connection-string>
QUEUE_NAME=transcription-jobs
TRANSCRIPTION_BLOB_URL_PREFIX=https://<storage-account>.blob.core.windows.net/ai-transcriber-files/transcriptions/
HOST=0.0.0.0
PORT=8000
DEBUG=False
```

### 4. Verify Deployment

```bash
WEBAPP_URL=$(az webapp show --name ai-video-transcriber-queue-manager --resource-group rg-ai-transcription-service --query defaultHostName -o tsv)
curl https://$WEBAPP_URL/health
az webapp log tail --name ai-video-transcriber-queue-manager --resource-group rg-ai-transcription-service
```

For detailed Docker setup instructions, see [DOCKER_SETUP.md](DOCKER_SETUP.md). For a step-by-step local Docker walkthrough, see [QUICK_START.md](QUICK_START.md).

Remember: this deployment only gets you the queue-writing/polling API. For jobs to actually complete, the [Processor](https://github.com/seattletimes/AI-video-transcription-processor-public) must be deployed separately and pointed at the same queue and storage account.

## Testing

```bash
# Enqueue a job
curl -X POST "http://localhost:8000/transcribe_url" \
  -H "Content-Type: application/json" \
  -d '{"url": "https://example.com/media/sample-video.mp4", "language": "en-US"}'

# Poll for the result (use the transcription_url returned above)
curl -X POST "http://localhost:8000/get_transcription_text" \
  -H "Content-Type: application/json" \
  -d '{"transcription_url": "https://<storage-account>.blob.core.windows.net/ai-transcriber-files/transcriptions/transcription_123456.json"}'
```

## API Documentation

Once running, visit:
- **Swagger UI**: http://localhost:8000/docs
- **ReDoc**: http://localhost:8000/redoc
- **OpenAPI spec**: [openapi.yaml](openapi.yaml)

## License

MIT License — see [LICENSE](LICENSE) for details.
