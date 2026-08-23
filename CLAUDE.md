# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this service actually is

This is **not** a transcription engine — it's a thin queue-manager. All real transcription work (downloading media, chunking audio, calling Whisper/Azure Speech, writing results to Blob Storage) happens in a separate, external worker/Function that this repo does not contain. This app only:

1. Accepts a video URL and enqueues a job message onto an Azure Storage Queue (`/transcribe_url`).
2. Polls a known Blob Storage URL for the resulting transcription JSON and reports whether it's ready (`/get_transcription_text`).

The entire app is a single file: [main.py](main.py). There is no database, no auth, no background worker in this repo.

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

# Scripted test suite (calls the live/local API over HTTP; see run_tests.sh header for toggling
# USE_LOCAL and individual TEST_N_* flags)
./run_tests.sh
./run_tests.sh http://localhost:8000   # override target URL

# Azure deploy (one-time infra, then image push+deploy)
./new_deploy.sh       # creates resource group, storage account, app service plan, web app
./deploy_docker.sh    # builds image, pushes to ACR, deploys to the web app
```

There is no Python unit test suite (pytest, etc.) — correctness is verified via `run_tests.sh` (black-box HTTP calls against a running instance) and the TestSprite-generated cases under `testsprite_tests/`.

## Architecture

- **Startup ([main.py](main.py))**: reads `AzureWebJobsStorage` or `AZURE_STORAGE_CONNECTION_STRING` at import time and raises immediately if neither is set. It then eagerly creates a `QueueClient` and calls `create_queue()` (ignoring `ResourceExistsError`). This means the app **fails to start** without valid Azure Storage Queue credentials — there's no lazy/deferred initialization.
- **`POST /transcribe_url`**: generates `job_id` as `job_<6 random digits>` (no collision check against existing jobs) and a deterministic `blob_file_name` (`transcription_<numeric part>.json`) derived from it, builds `transcription_url` by concatenating `TRANSCRIPTION_BLOB_URL_PREFIX` + that filename, and enqueues a JSON message `{job_id, url, language, blob_file_name}`. It never checks that the blob is actually produced — the URL is just a predicted future location.
- **`POST /get_transcription_text`**: does a plain `requests.get` against the caller-supplied `transcription_url` (no validation that it matches the expected prefix/pattern) and maps outcomes to `{ok, transcription_status, transcription_text}`. A 404 or any request/parsing error is treated as `"pending"` rather than surfaced as an error — callers are expected to poll.
- Job state lives entirely externally: **in the queue message and in the blob the external worker writes**. This service has no persistence or memory of its own beyond the running process.
- Config is env-var driven (see [env.example](env.example)): `QUEUE_NAME` (default `transcription-jobs`), `TRANSCRIPTION_BLOB_URL_PREFIX` (must end in `/`, no default — required for URL construction), `HOST`/`PORT`/`DEBUG` (used only by `start_server.py`, not by `main.py` directly).
- [openapi.yaml](openapi.yaml) is the accurate, hand-maintained spec for the two real endpoints — prefer it over README.md when reconciling behavior (see below).

## Known documentation drift

**README.md is stale and describes a different, older architecture** (direct OpenAI Whisper transcription with audio chunking, `OPENAI_API_KEY`, videos/audio/transcriptions stored directly by this service in Blob Storage, endpoint `POST /transcribe`). None of that matches the current code. The accurate docs are:
- [openapi.yaml](openapi.yaml) — correct endpoint names/schemas (`/transcribe_url`, `/get_transcription_text`)
- [env.example](env.example) — correct required env vars (Azure Storage connection string + queue, no OpenAI key)
- [QUICK_START.md](QUICK_START.md), [DOCKER_SETUP.md](DOCKER_SETUP.md), [TEST_CASES.md](TEST_CASES.md), [testsprite_tests/PRD.md](testsprite_tests/PRD.md) — all consistent with the current queue-manager design

When editing docs or behavior, treat README.md as needing a rewrite to match the queue-manager model, not as ground truth.
