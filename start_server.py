#!/usr/bin/env python3
"""
Startup script for the AI Transcription Service
"""

import os
from dotenv import load_dotenv
import uvicorn

# Load environment variables from .env file BEFORE importing main
load_dotenv()

from main import app

if __name__ == "__main__":
    host = os.getenv("HOST", "0.0.0.0")
    port = int(os.getenv("PORT", 8000))
    debug = os.getenv("DEBUG", "True").lower() == "true"
    
    uvicorn.run(
        "main:app",
        host=host,
        port=port,
        reload=debug,
        log_level="info"
    )
