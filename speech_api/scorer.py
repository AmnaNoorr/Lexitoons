import os
import re
from itertools import groupby
import numpy as np
import librosa
import torch
import torch.nn.functional as F
from transformers import Wav2Vec2Processor, Wav2Vec2ForCTC


class PronunciationScorer:
    def __init__(self, model_name="slplab/wav2vec2-large-robust-L2-english-phoneme-recognition"):
        self.device = "cuda" if torch.cuda.is_available() else "cpu"
        self.processor = Wav2Vec2Processor.from_pretrained(model_name)
        self.model = Wav2Vec2ForCTC.from_pretrained(model_name).to(self.device)
        self.model.eval()

    def preprocess_audio(self, filepath, target_sr=16000):
        if not os.path.exists(filepath):
            return None, f"file_not_found: {filepath}"

        speech, _ = librosa.load(filepath, sr=target_sr, mono=True)
        speech, _ = librosa.effects.trim(speech, top_db=35)
        if len(speech) < int(target_sr * 0.25):
            return None, "too_short"
        max_val = np.max(np.abs(speech))
        if max_val > 0:
            speech = speech / max_val
        # Add 0.1s silence padding on both sides so edge phonemes aren't clipped
        pad = np.zeros(int(target_sr * 0.1), dtype=speech.dtype)
        speech = np.concatenate([pad, speech, pad])
        return speech, "ok"

    def decode_phonemes(self, ids):
        ids = [id_ for id_, _ in groupby(ids.tolist())]
        special_ids = set(
            self.processor.tokenizer.all_special_ids + [self.processor.tokenizer.word_delimiter_token_id]
        )
        phonemes = [self.processor.decode(id_).strip() for id_ in ids if id_ not in special_ids]
        return self.fix_arpabet(" ".join([p for p in phonemes if p]))

    def fix_arpabet(self, seq):
        seq = re.sub(r"[_]+", " ", str(seq)).strip()
        pairs = {
            "a e": "ae", "a h": "ah", "a x": "ax", "a y": "ay", "a a": "aa", "a o": "ao", "a w": "aw",
            "e h": "eh", "e r": "er", "e y": "ey", "i h": "ih", "i y": "iy",
            "o w": "ow", "o y": "oy", "u h": "uh", "u w": "uw",
            "c h": "ch", "s h": "sh", "t h": "th", "d h": "dh", "n g": "ng", "z h": "zh", "j h": "jh"
        }
        for split, joined in pairs.items():
            seq = re.sub(rf"\b{split}\b", joined, seq)
        return " ".join(seq.split())

    def normalize_phonemes(self, seq):
        """Collapses harmless model/accent variations before scoring."""
        equiv = {
            "a": "ae",     # L2 model often outputs 'a' for 'ae'
            "ax": "ah",    # schwa equivalence
            "g": "k",      # optional: if short clips voice 'k' as 'g'
        }
        tokens = str(seq).split()
        return " ".join(equiv.get(t, t) for t in tokens)

    def phoneme_distance(self, a, b):
        a, b = str(a).split(), str(b).split()
        dp = [[i + j if i == 0 or j == 0 else 0 for j in range(len(b) + 1)] for i in range(len(a) + 1)]
        for i in range(1, len(a) + 1):
            for j in range(1, len(b) + 1):
                cost = 0 if a[i - 1] == b[j - 1] else 1
                dp[i][j] = min(dp[i - 1][j] + 1, dp[i][j - 1] + 1, dp[i - 1][j - 1] + cost)
        return dp[-1][-1]

    def detect_patterns(self, target_phonemes, predicted_phonemes, age_band="4-5", age_subs=None):
        """
        Detects specific dyslexia-related phonetic patterns (UC 10).
        Returns: (list_of_flags, is_age_typical)
        """
        t_tokens = str(target_phonemes).split()
        p_tokens = str(predicted_phonemes).split()
        flags = []

        # 1. Age-typical substitution check (e.g., r -> w)
        is_age_typical = False
        if age_subs:
            for rule in age_subs:
                if age_band in rule.get("age_bands", []):
                    if rule["from"] in t_tokens and rule["to"] in p_tokens:
                        is_age_typical = True

        if t_tokens == p_tokens:
            return flags, False

        # 2. Omission / Insertion
        if len(p_tokens) < len(t_tokens):
            flags.append("omission")
        elif len(p_tokens) > len(t_tokens):
            flags.append("insertion")

        # 3. Reversal / Transposition
        if len(t_tokens) >= 2 and sorted(t_tokens) == sorted(p_tokens) and t_tokens != p_tokens:
            flags.append("reversal")
        else:
            for i in range(min(len(t_tokens), len(p_tokens)) - 1):
                if t_tokens[i] == p_tokens[i + 1] and t_tokens[i + 1] == p_tokens[i] and t_tokens[i] != t_tokens[i + 1]:
                    flags.append("reversal")
                    break

        # 4. Voicing / Letter Confusion pairs
        confusion_pairs = [
            {"b", "d"}, {"b", "p"}, {"g", "k"},
            {"t", "d"}, {"f", "v"}, {"s", "z"}
        ]
        for t, p in zip(t_tokens, p_tokens):
            if t != p and {t, p} in confusion_pairs:
                pair_label = f"{min(t, p)}/{max(t, p)}_confusion"
                if pair_label not in flags:
                    flags.append(pair_label)

        # 5. Vowel substitution
        vowels = {
            "aa", "ae", "ah", "ao", "aw", "ax", "ay", "eh", "er", "ey",
            "ih", "iy", "ow", "oy", "uh", "uw", "a", "e", "i", "o", "u"
        }
        for t, p in zip(t_tokens, p_tokens):
            if t != p and t in vowels and p in vowels:
                if "vowel_substitution" not in flags:
                    flags.append("vowel_substitution")

        if not flags and not is_age_typical:
            flags.append("substitution")

        return flags, is_age_typical

    def score(self, filepath, target_phonemes, age_band="4-5", age_subs=None, conf_threshold=0.55):
        speech, status = self.preprocess_audio(filepath)
        if status != "ok":
            return {
                "status": status,
                "action": "Retry (audio unavailable or too short)",
                "raw_score": 0,
                "age_adjusted_score": 0,
                "confidence": 0.0,
                "predicted_phonemes": "",
                "detected_patterns": [],
                "analysis_status": "skipped"
            }

        inputs = self.processor(speech, sampling_rate=16000, return_tensors="pt", padding=True)
        with torch.no_grad():
            logits = self.model(inputs.input_values.to(self.device)).logits

        probs = F.softmax(logits, dim=-1)
        max_probs, predicted_ids = torch.max(probs, dim=-1)
        non_blank = predicted_ids[0] != self.processor.tokenizer.pad_token_id
        avg_conf = max_probs[0][non_blank].mean().item() if non_blank.sum() > 0 else 0.0

        pred = self.decode_phonemes(predicted_ids[0])
        if avg_conf < conf_threshold:
            return {
                "status": "repeat_unclear_audio",
                "action": "Gentle retry (unclear audio)",
                "raw_score": 0,
                "age_adjusted_score": 0,
                "confidence": round(avg_conf, 2),
                "predicted_phonemes": pred,
                "detected_patterns": [],
                "analysis_status": "skipped_low_conf"
            }

        norm_target = self.normalize_phonemes(target_phonemes)
        norm_pred = self.normalize_phonemes(pred)

        dist = self.phoneme_distance(norm_target, norm_pred)
        raw_score = max(0, 10 - (dist * 3))

        # UC 10: Phonetic pattern detection with safe fallback (Exceptional Flow)
        patterns = []
        is_age_typical = False
        analysis_status = "ok"
        try:
            patterns, is_age_typical = self.detect_patterns(
                target_phonemes=norm_target,
                predicted_phonemes=norm_pred,
                age_band=age_band,
                age_subs=age_subs
            )
        except Exception as e:
            patterns = []
            is_age_typical = False
            analysis_status = f"fallback: {str(e)}"

        if dist == 0:
            adj_score, action = 10, "Pass"
            patterns = []
        elif is_age_typical:
            adj_score, action = max(6, 10 - 2), "Gentle hint (no flag)"
            patterns = []
        else:
            adj_score, action = min(3, raw_score), "Retry + Flag"

        return {
            "status": "valid",
            "predicted_phonemes": pred,
            "confidence": round(avg_conf, 2),
            "raw_score": raw_score,
            "age_adjusted_score": adj_score,
            "action": action,
            "detected_patterns": patterns,
            "analysis_status": analysis_status
        }