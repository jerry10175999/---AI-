import base64
import os
import time
from pathlib import Path
from typing import Literal

from dotenv import load_dotenv
from openai import OpenAI
from pydantic import BaseModel, Field


ROOT = Path(__file__).resolve().parent
load_dotenv(ROOT / ".env")

OPENAI_API_KEY = os.getenv("OPENAI_API_KEY", "").strip()
OPENAI_MODEL = os.getenv("OPENAI_MODEL", "gpt-4o-mini").strip()
OPENAI_FALLBACK_MODEL = os.getenv(
    "OPENAI_FALLBACK_MODEL",
    "gpt-4o-mini",
).strip()
OPENAI_TIMEOUT_SECONDS = 30


def _unique_models(*models):
    result = []
    for model in models:
        model = (model or "").strip()
        if model and model not in result:
            result.append(model)
    return tuple(result)


OPENAI_MODELS = _unique_models(
    OPENAI_MODEL,
    OPENAI_FALLBACK_MODEL,
)


class OpenAIFallAnalysis(BaseModel):
    posture: str = Field(description="人物實際可見的姿勢；若無人則明確說明")
    ground_relation: str = Field(description="人物身體與地面的可見關係")
    fall_support: Literal["支持", "不支持", "無法判斷"]
    confidence: int = Field(
        ge=0,
        le=100,
        description="對單張圖片判斷的參考把握程度",
    )
    confidence_reason: str = Field(description="信心度的可見影像依據")
    limitations: str = Field(description="遮擋、距離、光線或清晰度限制")
    summary: str = Field(description="適合安全監控 App 顯示的一至兩句摘要")


PROMPT = """
你是校園操場安全監控系統的影像事件描述助手。
只根據這一張圖片中實際可見的內容，以繁體中文填寫所有欄位。

判斷規則：
1. 描述人物姿勢，以及身體是否大範圍接觸地面。
2. fall_support 只能是「支持」、「不支持」或「無法判斷」。
3. confidence 是對當下圖片判斷的參考把握程度，不是真實跌倒機率。
4. 人物完整、姿勢清楚且光線正常時，confidence 才可以提高。
5. 遮擋、距離過遠、模糊或光線不足時，必須降低 confidence。
6. 圖片中沒有清楚人物時，confidence 不得高於 30。
7. 無法判斷人物與地面的關係時，confidence 不得高於 50。
8. 不得推測受傷、昏迷、休克、死亡、身分、年齡、健康狀況或倒地原因。
9. 單張圖片只能描述當下姿勢，不能證明人物曾經發生跌倒動作。
10. 即使人物位於地面，也只能稱為「疑似倒地」。
11. summary 必須包含可見姿勢、疑似倒地判斷、參考信心度，並提醒人員確認。
""".strip()


def _image_to_data_url(image_path):
    mime_type = {
        ".jpg": "image/jpeg",
        ".jpeg": "image/jpeg",
        ".png": "image/png",
        ".webp": "image/webp",
    }.get(image_path.suffix.lower())

    if mime_type is None:
        raise ValueError(f"不支援的圖片格式：{image_path.suffix}")

    encoded = base64.b64encode(image_path.read_bytes()).decode("ascii")
    return f"data:{mime_type};base64,{encoded}"


def _is_temporary_error(error):
    error_text = str(error).lower()

    # 帳單或額度不足不會因為切換模型立即恢復，因此不重試。
    if "insufficient_quota" in error_text or "billing_hard_limit" in error_text:
        return False

    keywords = (
        "408",
        "409",
        "429",
        "500",
        "502",
        "503",
        "504",
        "rate limit",
        "timeout",
        "timed out",
        "connection",
        "temporarily",
    )
    return any(keyword in error_text for keyword in keywords)


def _failure(error, attempts, elapsed_seconds, model=None, models_tried=None):
    return {
        "success": False,
        "model": model or OPENAI_MODEL,
        "models_tried": list(models_tried or []),
        "attempts": attempts,
        "elapsed_seconds": round(elapsed_seconds, 2),
        "description": None,
        "posture": None,
        "ground_relation": None,
        "fall_support": None,
        "confidence": None,
        "confidence_reason": None,
        "limitations": None,
        "summary": None,
        "error": str(error),
    }


def analyze_fall_image(image_path):
    start_time = time.time()

    if not OPENAI_API_KEY:
        return _failure(
            ".env 找不到 OPENAI_API_KEY",
            0,
            time.time() - start_time,
        )

    image_path = Path(image_path) if image_path else None
    if image_path is None or not image_path.is_file():
        return _failure(
            f"找不到跌倒截圖：{image_path}",
            0,
            time.time() - start_time,
        )

    try:
        image_data_url = _image_to_data_url(image_path)
        client = OpenAI(
            api_key=OPENAI_API_KEY,
            timeout=OPENAI_TIMEOUT_SECONDS,
            max_retries=1,
        )
    except Exception as error:
        return _failure(error, 0, time.time() - start_time)

    last_error = None
    models_tried = []
    total_attempts = len(OPENAI_MODELS)

    for attempt_number, model in enumerate(OPENAI_MODELS, start=1):
        models_tried.append(model)

        if attempt_number > 1:
            print("[OpenAI] 等待 1 秒後切換備援模型")
            time.sleep(1)

        print(
            f"[OpenAI] 第 {attempt_number}/{total_attempts} 次分析，"
            f"模型：{model}"
        )

        try:
            response = client.responses.parse(
                model=model,
                input=[
                    {
                        "role": "user",
                        "content": [
                            {
                                "type": "input_text",
                                "text": PROMPT,
                            },
                            {
                                "type": "input_image",
                                "image_url": image_data_url,
                                "detail": "low",
                            },
                        ],
                    }
                ],
                text_format=OpenAIFallAnalysis,
                max_output_tokens=800,
            )

            analysis = response.output_parsed
            if analysis is None:
                raise ValueError("OpenAI 沒有回傳可解析的分析結果")

            if isinstance(analysis, dict):
                analysis = OpenAIFallAnalysis.model_validate(analysis)

            description = (
                f"人物姿勢：{analysis.posture}\n"
                f"地面關係：{analysis.ground_relation}\n"
                f"疑似倒地：{analysis.fall_support}\n"
                f"影像判斷信心度：{analysis.confidence}%（僅供參考）\n"
                f"信心度依據：{analysis.confidence_reason}\n"
                f"畫面限制：{analysis.limitations}\n"
                f"事件摘要：{analysis.summary}"
            )

            return {
                "success": True,
                "model": model,
                "models_tried": models_tried.copy(),
                "attempts": attempt_number,
                "elapsed_seconds": round(time.time() - start_time, 2),
                "description": description,
                "posture": analysis.posture,
                "ground_relation": analysis.ground_relation,
                "fall_support": analysis.fall_support,
                "confidence": analysis.confidence,
                "confidence_reason": analysis.confidence_reason,
                "limitations": analysis.limitations,
                "summary": analysis.summary,
                "error": None,
            }

        except Exception as error:
            last_error = error
            if _is_temporary_error(error) and attempt_number < total_attempts:
                print(f"[OpenAI 暫時忙碌] 第 {attempt_number} 次失敗")
                continue
            break

    return _failure(
        last_error or "OpenAI 分析失敗",
        len(models_tried),
        time.time() - start_time,
        model=models_tried[-1] if models_tried else OPENAI_MODEL,
        models_tried=models_tried,
    )
