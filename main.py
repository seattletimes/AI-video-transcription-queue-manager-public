"""
AI Video Transcription Queue Manager
Simplified service that enqueues transcription jobs to Azure Storage Queue
and provides endpoints to retrieve completed transcriptions.
"""

import os
import json
import random
import string
import logging
from typing import Optional

import requests
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from azure.storage.queue import QueueClient
from azure.core.exceptions import ResourceExistsError

# ==========================================================
# LOGGING
# ==========================================================
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s"
)
logger = logging.getLogger(__name__)

# ==========================================================
# CONFIGURATION
# ==========================================================
QUEUE_NAME = os.getenv("QUEUE_NAME", "transcription-jobs")
TRANSCRIPTION_BLOB_URL_PREFIX = os.getenv("TRANSCRIPTION_BLOB_URL_PREFIX")

def get_storage_connection_string():
    """Get storage connection string from environment."""
    conn_str = os.getenv("AzureWebJobsStorage") or os.getenv("AZURE_STORAGE_CONNECTION_STRING")
    return conn_str

# Get connection string
conn_str = get_storage_connection_string()
if not conn_str:
    raise RuntimeError(
        "Missing required environment variable: AzureWebJobsStorage or AZURE_STORAGE_CONNECTION_STRING"
    )

# ==========================================================
# AZURE QUEUE INITIALIZATION
# ==========================================================
try:
    queue_client = QueueClient.from_connection_string(conn_str, QUEUE_NAME)
    try:
        queue_client.create_queue()
        logger.info(f"Queue '{QUEUE_NAME}' created successfully.")
    except ResourceExistsError:
        logger.info(f"Queue '{QUEUE_NAME}' already exists.")
except Exception as e:
    logger.error(f"Failed to initialize Azure Queue: {e}")
    raise

# ==========================================================
# FASTAPI APP
# ==========================================================
app = FastAPI(title="AI Video Transcription Queue Manager")

# ==========================================================
# HELPER FUNCTIONS
# ==========================================================
def generate_job_id() -> str:
    """Generate unique job_id in format 'job_XXXXXX' where X is numeric."""
    numeric_id = "".join(random.choices(string.digits, k=6))
    return f"job_{numeric_id}"


def generate_blob_file_name(job_id: str) -> str:
    """Generate blob file name from job_id in format 'transcription_XXXXXX.json'."""
    # Extract numeric part from job_id (e.g., "job_123456" -> "123456")
    numeric_part = job_id.replace("job_", "")
    return f"transcription_{numeric_part}.json"


# ==========================================================
# FASTAPI ENDPOINTS
# ==========================================================
class TranscribeUrlRequest(BaseModel):
    url: str
    language: Optional[str] = "en-US"


class GetTranscriptionRequest(BaseModel):
    transcription_url: str


@app.post("/transcribe_url")
async def transcribe_url(request: TranscribeUrlRequest):
    """
    Enqueue a transcription job to Azure Storage Queue.
    
    Generates a unique job_id and blob_file_name, constructs the transcription_url,
    and enqueues the job message to the queue.
    """
    try:
        # Generate unique job_id and blob_file_name
        job_id = generate_job_id()
        blob_file_name = generate_blob_file_name(job_id)
        
        # Construct transcription_url
        transcription_url = f"{TRANSCRIPTION_BLOB_URL_PREFIX}{blob_file_name}"
        
        # Create queue message
        queue_message = {
            "job_id": job_id,
            "url": request.url,
            "language": request.language,
            "blob_file_name": blob_file_name
        }
        
        # Enqueue message
        message_content = json.dumps(queue_message)
        resp = queue_client.send_message(message_content)
        
        logger.info(f"Enqueued transcription job: {job_id} for URL: {request.url}")
        
        return {
            "ok": True,
            "message": "Transcription job enqueued successfully",
            "job_id": job_id,
            "transcription_url": transcription_url
        }
        
    except Exception as e:
        logger.exception(f"Failed to enqueue transcription job: {e}")
        raise HTTPException(status_code=500, detail=f"Failed to enqueue job: {str(e)}")


@app.post("/get_transcription_text")
async def get_transcription_text(request: GetTranscriptionRequest):
    """
    Retrieve transcription text from the completed transcription JSON.
    
    Fetches the JSON from the transcription_url and extracts the 'transcription' field.
    Returns transcription_status as 'completed' if the URL works and has text,
    'pending' if the transcription is not ready yet.
    """
    try:
        # Fetch the JSON from the transcription_url
        response = requests.get(request.transcription_url, timeout=30)
        
        if response.status_code == 404:
            return {
                "ok": True,
                "transcription_status": "pending",
                "transcription_text": None
            }
        
        response.raise_for_status()
        
        # Parse JSON and extract transcription
        transcription_data = response.json()
        
        if "transcription" not in transcription_data:
            return {
                "ok": True,
                "transcription_status": "pending",
                "transcription_text": None
            }
        
        transcription_text = transcription_data["transcription"]
        
        return {
            "ok": True,
            "transcription_status": "completed",
            "transcription_text": transcription_text
        }
        
    except requests.exceptions.RequestException as e:
        logger.exception(f"Failed to fetch transcription: {e}")
        return {
            "ok": True,
            "transcription_status": "pending",
            "transcription_text": None
        }
    except json.JSONDecodeError as e:
        logger.exception(f"Failed to parse transcription JSON: {e}")
        return {
            "ok": True,
            "transcription_status": "pending",
            "transcription_text": None
        }
    except Exception as e:
        logger.exception(f"Unexpected error retrieving transcription: {e}")
        return {
            "ok": True,
            "transcription_status": "pending",
            "transcription_text": None
        }


@app.get("/health")
def health():
    """Health check endpoint for container health checks."""
    return {"status": "healthy", "service": "ai-video-transcription-queue-manager"}


@app.get("/")
def root():
    """Root endpoint."""
    return {"message": "AI Video Transcription Queue Manager API running"}
