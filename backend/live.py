"""Read the latest capture frame, recognize calibrated HUD fields and advise."""
import asyncio
import csv
import io
import json
import os
import re
import subprocess
import time
import urllib.request
from contextlib import suppress
from pathlib import Path

WIDTH, HEIGHT = 960, 540
FIELDS = {"round": r"[1-9]-[1-9]", "gold": r"\d{1,3}", "hp": r"\d{1,3}", "level": r"(?:[1-9]|1[0-2])"}
ACTIONS = {"save": "Giữ vàng lấy lãi", "level": "Cân nhắc lên cấp", "roll": "Cân nhắc đổi cửa hàng"}
HTTP = urllib.request.build_opener(urllib.request.ProxyHandler({}))


class LiveCoach:
    def __init__(self, source=""):
        self.source = source
        self.model = os.environ.get("TFT_OLLAMA_MODEL", "tft-qwen3:latest")
        self.compatible_patch = os.environ.get("TFT_GAME_PATCH") == "19.1"
        self.regions = load_regions(os.environ.get("TFT_ROI_FILE"))
        self.frames = asyncio.Queue(maxsize=1)
        self.last_frame = None
        self.state = {}
        self.action = None
        self.status = "Chờ video từ MediaMTX" if self.source else "Chờ ảnh từ Android"

    def snapshot(self):
        expired = self.last_frame is not None and time.monotonic() - self.last_frame > 12
        details = [f"{label} {self.state[key]}" for key, label in
                   (("round", "Vòng"), ("gold", "Vàng"), ("hp", "Máu"), ("level", "Cấp"))
                   if key in self.state]
        return {
            "status": "Đã mất luồng video" if expired else self.status,
            "advice": None if expired else self.action,
            "summary": None if expired else (" · ".join(details) or None),
        }

    def offer_frame(self, frame, jpeg=False):
        self.last_frame = time.monotonic()
        if self.frames.full():
            self.frames.get_nowait()
        self.frames.put_nowait((self.last_frame, frame, jpeg))

    async def ingest(self):
        while True:
            process = None
            try:
                process = await asyncio.create_subprocess_exec(
                    "ffmpeg", "-nostdin", "-loglevel", "error", "-threads", "1",
                    "-rtsp_transport", "tcp", "-i", self.source,
                    "-an", "-vf", f"fps=1/2,scale={WIDTH}:{HEIGHT},format=gray",
                    "-threads", "1", "-f", "rawvideo", "pipe:1",
                    stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL,
                )
                while True:
                    frame = await asyncio.wait_for(process.stdout.readexactly(WIDTH * HEIGHT), timeout=15)
                    self.offer_frame(frame)
            except FileNotFoundError:
                self.status = "Ubuntu chưa có FFmpeg"
                return
            except (TimeoutError, asyncio.IncompleteReadError, OSError):
                self.status = "Chờ video từ MediaMTX"
                self.action = None
                self.state = {}
            finally:
                if process is not None and process.returncode is None:
                    with suppress(ProcessLookupError):
                        process.kill()
                    await process.communicate()
            await asyncio.sleep(2)

    async def analyze(self):
        previous = None
        while True:
            captured_at, frame, jpeg = await self.frames.get()
            if not self.regions:
                self.status = "Đã nhận video · cần hiệu chỉnh vùng OCR"
                continue
            try:
                state = await asyncio.to_thread(recognize, frame, self.regions, jpeg)
            except (ImportError, OSError, ValueError):
                self.status = "Không chạy được OCR trên Ubuntu"
                self.action = None
                continue
            self.state = state
            if state != previous:
                self.action = None
            if time.monotonic() - captured_at > 12:
                continue
            if not {"round", "gold", "hp", "level"} <= state.keys():
                self.status = "Chưa đọc đủ vòng, vàng, máu và cấp"
            elif not self.compatible_patch:
                self.status = "Đã nhận diện · model yêu cầu xác nhận bản 19.1"
            elif state != previous or self.action is None:
                self.status = "Đang phân tích"
                try:
                    action = await asyncio.to_thread(economy_advice, self.model, state)
                except (OSError, ValueError, KeyError, TypeError):
                    self.status = "Ollama chưa trả tư vấn hợp lệ"
                    await asyncio.sleep(3)
                    continue
                if time.monotonic() - captured_at > 20:
                    continue
                if not self.frames.empty() or time.monotonic() - captured_at > 6:
                    # Confirm the next available OCR state before displaying this advice.
                    validated_at, next_frame, next_jpeg = await self.frames.get()
                    if time.monotonic() - validated_at > 6:
                        continue
                    try:
                        next_state = await asyncio.to_thread(recognize, next_frame, self.regions, next_jpeg)
                    except (ImportError, OSError, ValueError):
                        self.status = "Không chạy được OCR trên Ubuntu"
                        continue
                    if next_state != state:
                        self.state = next_state
                        self.status = "Trạng thái trận đã thay đổi"
                        continue
                self.action = action
                self.status = "Đã phân tích"
            previous = state


def load_regions(path):
    if not path:
        return {}
    regions = json.loads(Path(path).read_text())
    if not isinstance(regions, dict) or not regions.keys() <= FIELDS.keys():
        raise ValueError("TFT_ROI_FILE must map round, gold, hp or level to [x,y,width,height].")
    for box in regions.values():
        if not isinstance(box, list) or len(box) != 4 or any(type(value) is not int for value in box):
            raise ValueError("ROI coordinates must be integer pixels.")
        x, y, w, h = box
        if min(x, y) < 0 or min(w, h) < 1 or x + w > WIDTH or y + h > HEIGHT:
            raise ValueError("ROI must be inside 960x540.")
    return regions


def recognize(raw, regions, jpeg=False):
    import cv2
    import numpy as np

    pixels = np.frombuffer(raw, dtype=np.uint8)
    if jpeg:
        from PIL import Image
        with Image.open(io.BytesIO(raw)) as image:
            if image.format != "JPEG" or max(image.size) > 960:
                raise ValueError("Expected JPEG with maximum dimension of 960")
        decoded = cv2.imdecode(pixels, cv2.IMREAD_GRAYSCALE)
        if decoded is None or decoded.shape[1] <= decoded.shape[0]:
            return {}
        frame = cv2.resize(decoded, (WIDTH, HEIGHT), interpolation=cv2.INTER_AREA)
    else:
        frame = pixels.reshape((HEIGHT, WIDTH))
    state = {}
    for name, (x, y, w, h) in regions.items():
        crop = cv2.resize(frame[y:y+h, x:x+w], None, fx=3, fy=3, interpolation=cv2.INTER_CUBIC)
        _, crop = cv2.threshold(crop, 0, 255, cv2.THRESH_BINARY | cv2.THRESH_OTSU)
        ok, png = cv2.imencode(".png", crop)
        if not ok:
            continue
        try:
            result = subprocess.run(
                ["tesseract", "stdin", "stdout", "--psm", "7",
                 "-c", "tessedit_char_whitelist=0123456789-", "tsv"],
                input=png.tobytes(), capture_output=True, timeout=3,
            )
        except subprocess.TimeoutExpired:
            continue
        if result.returncode:
            continue
        words = [row["text"] for row in csv.DictReader(io.StringIO(result.stdout.decode()), delimiter="\t")
                 if row.get("text") and float(row["conf"]) >= 70]
        value = "".join(words)
        if re.fullmatch(FIELDS[name], value) and (name != "hp" or int(value) <= 100):
            state[name] = value
    return state


def economy_advice(model, state):
    prompt = (f"Vòng {state['round']}. Level {state['level']}, vàng {state['gold']}, máu {state['hp']}. "
              'Chọn hướng kinh tế save, level hoặc roll. Trả JSON {"action": "..."}; '
              "chỉ dựa vào các chỉ số đã cung cấp.")
    data = {
        "model": model, "stream": False, "think": False,
        "format": {"type": "object", "properties": {"action": {"enum": list(ACTIONS)}}, "required": ["action"]},
        "options": {"temperature": 0, "num_predict": 64},
        "messages": [
            {"role": "system", "content": "Bạn tư vấn kinh tế TFT Set 19 bằng tiếng Việt. Chỉ trả JSON."},
            {"role": "user", "content": prompt},
        ],
    }
    request = urllib.request.Request(
        "http://127.0.0.1:11434/api/chat", data=json.dumps(data).encode(),
        headers={"Content-Type": "application/json"},
    )
    with HTTP.open(request, timeout=20) as response:
        action = json.loads(json.load(response)["message"]["content"])["action"]
    return ACTIONS[action]
