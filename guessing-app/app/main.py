from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
import os
import random
from typing import Dict, Any

app = FastAPI(
    title="Guessing Game API", 
    version="1.0.0",
    openapi_url="/openapi.json",
    docs_url="/docs"
)

# État du jeu (Redis/KeyVault pour prod)
secret_number = int(os.getenv("SECRET_NUMBER", str(random.randint(1, 100))))
attempts = 0

class GuessRequest(BaseModel):
    guess: int

@app.post("/check-guess", summary="Check player guess", tags=["game"])
async def check_guess(req: GuessRequest) -> Dict[str, Any]:
    global attempts, secret_number
    attempts += 1
    
    if req.guess == secret_number:
        result = {
            "result": "correct",
            "number": secret_number,
            "attempts": attempts,
            "message": f"🎉 Correct! Found in {attempts} attempts."
        }
    elif req.guess < secret_number:
        result = {
            "result": "too_low",
            "attempts": attempts,
            "message": f"📈 Too low! Try higher. (Attempt {attempts})"
        }
    else:
        result = {
            "result": "too_high", 
            "attempts": attempts,
            "message": f"📉 Too high! Try lower. (Attempt {attempts})"
        }
    
    return result

@app.get("/status", summary="Get current game status", tags=["game"])
async def get_status() -> Dict[str, Any]:
    return {
        "attempts": attempts,
        "secret_number_set": True,
        "range": [1, 100]
    }

@app.post("/reset", summary="Start new game", tags=["game"])
async def reset_game() -> Dict[str, Any]:
    global secret_number, attempts
    secret_number = random.randint(1, 100)
    attempts = 0
    return {
        "reset": True, 
        "new_game": True,
        "message": f"New game started! Secret: {secret_number} (debug)"
    }

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8080)
