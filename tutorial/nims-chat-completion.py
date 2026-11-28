"""nims-chat-completion.py"""
import json
import os
import urllib.error
import urllib.request

# 0. Endpoint & Auth
URL = "https://integrate.api.nvidia.com/v1/chat/completions"

from dotenv import load_dotenv
load_dotenv()  # reads .env from the current working directory
API_KEY = os.environ.get("NVIDIA_API_KEY"); # print(API_KEY)

# Checking Available Models
# req = urllib.request.Request(
#     url="https://integrate.api.nvidia.com/v1/models",
#     headers={"Authorization": f"Bearer {API_KEY}"})
# with urllib.request.urlopen(req) as r:
#     models = json.loads(r.read())["data"]
#     print("---MODELS---")
#     print("\n".join(m["id"] for m in models if "instruct" in m["id"] or "nemotron" in m["id"]))
#     print("----------------------------------------------------------------------------------")

if not API_KEY:
    raise RuntimeError("Missing NVIDIA_API_KEY environment variable")

# 1. Capture user input from the terminal
user_prompt = input("Ask anything: ").strip()
if not user_prompt:
    raise ValueError("Prompt cannot be empty.")

headers = {
    "Accept": "application/json",
    "Content-Type": "application/json",
    "Authorization": f"Bearer {API_KEY}",
}
# 2. Requesting Body (Non-streaming JSON)
payload = {
    "model": "nvidia/nemotron-3-ultra-550b-a55b",
    "messages": [
        {"role": "user", "content": user_prompt}
    ],
    "temperature": 1,
    "top_p": 0.95,
    "max_tokens": 512,
    "reasoning_effort": "high",
    "reasoning_budget": 16384,
    "seed": 42,
    "stream": False
}



# Encode dict -> JSON string -> UTF-8 bytes for HTTP transport
body_bytes = json.dumps(payload).encode("utf-8")

# 3. Build & Send the HTTPS POST Request
req = urllib.request.Request(
    url=URL,
    data=body_bytes,
    headers=headers,
    method="POST",
)

try: 
    with urllib.request.urlopen(req, timeout=60) as resp:
        raw_bytes = resp.read()
        result = json.loads(raw_bytes.decode("utf-8"))

        # 4. Extract Output (OpenAI/Nvidia schema)
        message = result["choices"][0]["message"]

        # Reasoning models may populate 'reasoning_content' alongside 'content'
        if message.get("reasoning_content"):
            print("\n","--- REASONING ---")
            print(message["reasoning_content"],"\n")

        print("--- ANSWER ---")
        print(message["content"],"\n")

        print("\n--- USAGE ---")
        print(result.get("usage"))

except  urllib.error.HTTPError as e:
    #Crucial for Debugging: read the server's JSON error body on 401/403/429
    error_body=e.read().decode("utf-8", errors="replace")
    print(f"HTTP {e.code} {e.reason}:\n{error_body}")