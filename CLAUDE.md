# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this service actually is

This is **not** a transcription engine — it's a thin queue-manager, and the client-facing half of a two-repo pipeline. All real transcription work (downloading media, chunking audio, calling Whisper, writing results to Blob Storage) happens in a separate repo, the **[AI Video Transcription Processor](https://github.com/seattletimes/AI-video-transcription-processor-public)** — an Azure Container App worker that polls the same queue this service writes to. This repo's app only:

1. Accepts a video URL and enqueues a job message onto an Azure Storage Queue (`/transcribe_url`).
2. Polls a known Blob Storage URL for the resulting transcription JSON and reports whether it's ready (`/get_transcription_text`).

The entire app is a single file: [main.py](main.py). There is no database, no auth, no background worker in this repo.

**Shared contract with the Processor repo** — changing any of these here requires a matching change there:
- The queue itself (`QUEUE_NAME`, default `transcription-jobs`)
- The queue message schema: `{job_id, url, language, blob_file_name}`, built in `transcribe_url()`
- The blob path convention: results land at `transcriptions/{blob_file_name}` in the `ai-transcriber-files` container, which is exactly what `TRANSCRIPTION_BLOB_URL_PREFIX` + `blob_file_name` must resolve to for `get_transcription_text()` to find them

Because these two repos are independently deployed, you can run and test this service's endpoints in isolation — `/transcribe_url` will happily enqueue a message with no consumer — but `/get_transcription_text` will report `"pending"` forever unless the Processor (or something else) is actually draining the queue and writing result blobs.

**`transcribe_service/`** contains only a stale `__pycache__/` directory (compiled `.pyc` files for `audio_chunker`, `azure_blob_storage`, `azure_speech_diarizer`, `media_downloader`, `openai_transcriber` — no `.py` source is present, and it's untracked in git). This is a leftover from a prior architecture and is **not imported by `main.py`**. Don't assume this code path is live; if you need it, treat it as needing to be rewritten from scratch, not resurrected.

## Commands

```bash
# Install deps
pip install -r requirements.txt

# Run locally (loads .env, then starts uvicorn with reload)
python start_server.py

# Run via Docker
docker build -t ai-video-transcriber-queue-manager .
docker-compose up -d
# or
docker run -d --name ai-video-transcriber-queue-manager -p 8000:8000 --env-file .env ai-video-transcriber-queue-manager

# Manual smoke test
curl http://localhost:8000/health
curl -X POST http://localhost:8000/transcribe_url \
  -H "Content-Type: application/json" \
  -d '{"url": "https://example.com/video.mp4", "language": "en-US"}'

# Azure deploy (one-time infra, then image push+deploy)
./new_deploy.sh       # creates resource group, storage account, app service plan, web app
./deploy_docker.sh    # builds image, pushes to ACR, deploys to the web app
```

There is no automated test suite, linter, or formatter in this repo. `/get_transcription_text` will only ever return `"pending"` when exercised standalone — see [Contract with the Processor](README.md#contract-with-the-processor) for why.

## Architecture

- **Startup ([main.py](main.py))**: reads `AzureWebJobsStorage` or `AZURE_STORAGE_CONNECTION_STRING` at import time and raises immediately if neither is set. It then eagerly creates a `QueueClient` and calls `create_queue()` (ignoring `ResourceExistsError`). This means the app **fails to start** without valid Azure Storage Queue credentials — there's no lazy/deferred initialization.
- **`POST /transcribe_url`**: generates `job_id` as `job_<6 random digits>` (no collision check against existing jobs) and a deterministic `blob_file_name` (`transcription_<numeric part>.json`) derived from it, builds `transcription_url` by concatenating `TRANSCRIPTION_BLOB_URL_PREFIX` + that filename, and enqueues a JSON message `{job_id, url, language, blob_file_name}`. It never checks that the blob is actually produced — the URL is just a predicted future location.
- **`POST /get_transcription_text`**: does a plain `requests.get` against the caller-supplied `transcription_url` (no validation that it matches the expected prefix/pattern) and maps outcomes to `{ok, transcription_status, transcription_text}`. A 404 or any request/parsing error is treated as `"pending"` rather than surfaced as an error — callers are expected to poll.
- Job state lives entirely externally: **in the queue message and in the blob the external worker writes**. This service has no persistence or memory of its own beyond the running process.
- Config is env-var driven (see [env.example](env.example)): `QUEUE_NAME` (default `transcription-jobs`), `TRANSCRIPTION_BLOB_URL_PREFIX` (must end in `/`, no default — required for URL construction), `HOST`/`PORT`/`DEBUG` (used only by `start_server.py`, not by `main.py` directly).
- [openapi.yaml](openapi.yaml) is the hand-maintained spec for the two real endpoints, kept in sync with README.md (see below).

## Documentation

README.md, [openapi.yaml](openapi.yaml), [env.example](env.example), [QUICK_START.md](QUICK_START.md), and [DOCKER_SETUP.md](DOCKER_SETUP.md) are all kept consistent with the current queue-manager design (README.md previously described an older, direct-transcription architecture that no longer matches the code — it was rewritten to fix that). If you change an endpoint, the message schema, or an env var in `main.py`, update all of these together, and check whether the change also needs to be reflected in the [Processor repo](https://github.com/seattletimes/AI-video-transcription-processor-public)'s docs since they describe the same contract from the other side.
