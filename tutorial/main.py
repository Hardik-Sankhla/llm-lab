import os
import urllib.request
import json

url='https://integrate.api.nvidia.com/v1/chat/completions'

headers = {
    "Content-Type":"application/json",
    "x-api-key":os.environ["NVIDIA_API_KEY"],
    ""
}

