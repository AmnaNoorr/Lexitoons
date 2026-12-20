import os
import tempfile
from datetime import datetime, timezone
from fastapi import FastAPI, UploadFile, File, Form
from pymongo import MongoClient
from scorer import PronunciationScorer

app = FastAPI()
scorer = PronunciationScorer()

MONGO_URI = os.environ["MONGO_URI"]
client = MongoClient(MONGO_URI)
db = client["LexiToons_DB"]
words_col = db["Words"]
attempts_col = db["Attempts"]

@app.post("/score-pronunciation")
async def score_pronunciation(
    audio: UploadFile = File(...),
    word: str = Form(...),
    language: str = Form("en"),
    child_id: str = Form(...),
    age_band: str = Form("4-5")
):
    word_doc = words_col.find_one({"text": word.lower(), "language": language})
    if not word_doc:
        return {"error": f"Word '{word}' not found in Words collection"}

    with tempfile.NamedTemporaryFile(delete=False, suffix=".wav") as tmp:
        tmp.write(await audio.read())
        tmp_path = tmp.name

    try:
        result = scorer.score(
            tmp_path,
            target_phonemes=word_doc["target_phonemes"],
            age_band=age_band,
            age_subs=word_doc.get("age_typical_substitutions", [])
        )
    finally:
        os.remove(tmp_path)

    attempts_col.insert_one({
        "child_id": child_id,
        "age_band": age_band,
        "word_id": word_doc["word_id"],
        "language": language,
        "target_word": word,
        "target_phonemes": word_doc["target_phonemes"],
        **result,
        "timestamp": datetime.now(timezone.utc)
    })

    return result