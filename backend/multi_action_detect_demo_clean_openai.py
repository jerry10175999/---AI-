import os
import time
import threading
from collections import deque
from datetime import datetime
from pathlib import Path

import cv2
import requests
from dotenv import load_dotenv
from flask import Flask, Response, send_from_directory
from ultralytics import YOLO

try:
    from openai_verifier import (
        OPENAI_FALLBACK_MODEL,
        OPENAI_MODEL,
        analyze_fall_image,
    )
    OPENAI_AVAILABLE = True
except ImportError as error:
    analyze_fall_image = None
    OPENAI_MODEL = None
    OPENAI_FALLBACK_MODEL = None
    OPENAI_AVAILABLE = False
    OPENAI_IMPORT_ERROR = str(error)


# =========================================================
# Firebase：可選
# =========================================================

try:
    import firebase_admin
    from firebase_admin import credentials, firestore, messaging

    FIREBASE_AVAILABLE = True

except ImportError:
    firebase_admin = None
    credentials = None
    firestore = None
    messaging = None
    FIREBASE_AVAILABLE = False


# =========================================================
# 1. 專案路徑
# =========================================================

ROOT = Path(__file__).resolve().parent

MODEL_PATH = (
    ROOT
    / "models"
    / "yolo26_action_v7_lowlight"
    / "best.pt"
)

CAPTURE_DIR = ROOT / "captures"
CAPTURE_DIR.mkdir(parents=True, exist_ok=True)

load_dotenv(ROOT / ".env")


# =========================================================
# 2. Flask
# =========================================================

app = Flask(__name__)


# =========================================================
# 3. 類別
# =========================================================

DISPLAY_NAMES = {
    "standing": "STANDING",
    "sit_squat": "SIT / SQUAT",
    "falling": "FALLING",
}

BOX_COLORS = {
    "standing": (0, 255, 0),
    "sit_squat": (0, 255, 255),
    "falling": (0, 0, 255),
}


# =========================================================
# 4. YOLO 設定
# =========================================================

CONF_THRESHOLD = 0.22

YOLO_IMAGE_SIZE = 640

FALL_CONF_MIN = 0.35


# =========================================================
# 5. Falling 幾何判斷（V7.1）
# =========================================================
#
# 重要：FALL_HORIZONTAL_RATIO 不再是一票否決條件。
# 腳朝鏡頭 / 頭朝鏡頭倒下時，透視會讓 bounding box 看起來偏直，
# 因此此比例只保留給 Debug 面板參考。
#
# =========================================================

FALL_HORIZONTAL_RATIO = 0.85


# =========================================================
# 6. Ground Zone（V7.1）
# =========================================================
#
# 跌倒候選主要依據：
# 1. YOLO 類別為 falling
# 2. confidence >= FALL_CONF_MIN
# 3. 人體框「中心」或「底部」已接近地面
#
# 使用 OR 可以處理：
# - 側倒 / 橫躺
# - 正面倒下
# - 背面倒下
# - 腳朝鏡頭 / 頭朝鏡頭
#
# Stage 1 + Stage 2 仍保留做時序防誤報。
#
# =========================================================

GROUND_CENTER_Y_MIN = 0.70
GROUND_BOTTOM_Y_MIN = 0.82


# =========================================================
# 7. 重複框
# =========================================================

YOLO_NMS_IOU = 0.40

DUPLICATE_IOU_THRESHOLD = 0.55

MAX_DETECTIONS = 20


# =========================================================
# 8. 第一階段
# =========================================================

FALL_WINDOW_SIZE = 12

FALL_REQUIRED = 8


# =========================================================
# 9. 第二階段
# =========================================================

SUSPECT_CONFIRM_SECONDS = 1.8

CONFIRM_WINDOW_SIZE = 8

CONFIRM_REQUIRED = 6


# =========================================================
# 10. 疑似跌倒取消
# =========================================================

SUSPECT_CANCEL_NONFALL_FRAMES = 3


# =========================================================
# 11. FALL CONFIRMED 解除邏輯
# =========================================================
#
# 不再只靠 standing 6/10
#
# 如果已經 FALL CONFIRMED：
#
# 連續 6 次沒有有效 falling candidate
# 且畫面目前有 standing 或 sit_squat
#
# 就解除警報
#
# =========================================================

ALERT_CLEAR_NONFALL_FRAMES = 6


# =========================================================
# 12. 暖機
# =========================================================

WARMUP_SECONDS = 3.0


# =========================================================
# 13. 通知冷卻
# =========================================================

FALL_EVENT_COOLDOWN = 10.0


# =========================================================
# 14. 攝影機
# =========================================================

CAMERA_INDEX = 1

CAMERA_WIDTH = 1280

CAMERA_HEIGHT = 720

CAMERA_FPS = 30

JPEG_QUALITY = 80

INFERENCE_INTERVAL = 1


# =========================================================
# 16. Firebase
# =========================================================

FIREBASE_CREDENTIALS = os.getenv(
    "FIREBASE_CREDENTIALS"
)

FIRESTORE_COLLECTION = os.getenv(
    "FIRESTORE_COLLECTION",
    "detection_events"
)

# C 端 Flutter 會透過這個網址讀取 A 筆電上的跌倒截圖。
# 如果 A 的 Wi-Fi IP 之後改變，只要改 .env 的 PUBLIC_BASE_URL 即可。
PUBLIC_BASE_URL = os.getenv(
    "PUBLIC_BASE_URL",
    "http://192.168.0.112:5000"
).rstrip("/")


# =========================================================
# 16.1 FCM 背景推播
# =========================================================
#
# 先用 C 端 Flutter 目前取得的 FCM Registration Token 做原型測試。
# 請把 Token 放在 A 端 .env：
#
# FCM_DEVICE_TOKEN=你的完整Token
#
# 不要把 Token 直接寫死在 Python 程式裡。
#

FCM_DEVICE_TOKEN = os.getenv(
    "FCM_DEVICE_TOKEN",
    ""
).strip()


# =========================================================
# 16.2 LINE Messaging API
# =========================================================

LINE_CHANNEL_ACCESS_TOKEN = os.getenv(
    "LINE_CHANNEL_ACCESS_TOKEN",
    ""
).strip()

LINE_USER_ID = os.getenv(
    "LINE_USER_ID",
    ""
).strip()

LINE_ALERT_LOCATION = ""

LINE_MONITOR_URL = os.getenv(
    "LINE_MONITOR_URL",
    PUBLIC_BASE_URL
).strip().rstrip("/")


# =========================================================
# 17. 全域狀態
# =========================================================

model = None

firestore_db = None


fall_history = deque(
    maxlen=FALL_WINDOW_SIZE
)

confirm_history = deque(
    maxlen=CONFIRM_WINDOW_SIZE
)


alert_active = False

suspected_fall = False

suspect_start_time = 0.0

suspect_nonfall_streak = 0


# FALL CONFIRMED 後
# 連續沒有 falling 的次數
alert_nonfall_streak = 0


last_fall_event_time = 0.0

system_start_time = time.time()


camera_lock = threading.Lock()

# =========================================================
# 攝影機 / YOLO 監控開關
# False = 預設不開攝影機
# True  = 啟動攝影機與 YOLO
# =========================================================

monitoring_enabled = False

# =========================================================
# DEMO 顯示模式
# True  = 評審展示版：隱藏 Ground Zone / Debug 黑框，只保留人物框與 FALL CONFIRMED
# False = 開發除錯版：顯示 Ground Zone / Debug 黑框 / SUSPECTED FALL
# =========================================================
DEMO_CLEAN_VIEW = True



current_status = "INITIALIZING"

current_confidence = 0.0

current_fall_count = 0

current_confirm_count = 0

current_fall_confidence = 0.0

current_fall_ratio = 0.0

current_center_y_ratio = 0.0

# V7.1 Debug：即使 falling 沒通過候選條件，也保留原始資訊
current_raw_fall_confidence = 0.0

current_raw_fall_ratio = 0.0

current_raw_center_y_ratio = 0.0

current_raw_bottom_y_ratio = 0.0

current_ground_ok = False

current_candidate_ok = False

current_reject_reason = "NO_FALLING"

current_alert_clear_count = 0


# =========================================================
# 18. 載入模型
# =========================================================

def load_model():

    global model

    print()
    print("=" * 75)
    print("YOLO26 V7 - LOWLIGHT VERSION")
    print("=" * 75)

    print(f"[模型] {MODEL_PATH}")

    if not MODEL_PATH.is_file():

        raise FileNotFoundError(
            f"找不到模型：{MODEL_PATH}"
        )

    print("[模型載入中]")

    model = YOLO(
        str(MODEL_PATH)
    )

    print("[模型載入成功]")

    print(
        f"[類別] {model.names}"
    )

    print("=" * 75)
    print()


# =========================================================
# 19. Firebase 初始化
# =========================================================

def initialize_firebase():

    global firestore_db

    if not FIREBASE_AVAILABLE:

        print(
            "[Firebase 未啟用] "
            "沒有 firebase-admin"
        )

        return


    if not FIREBASE_CREDENTIALS:

        print(
            "[Firebase 未啟用] "
            ".env 沒有 FIREBASE_CREDENTIALS"
        )

        return


    firebase_path = Path(
        FIREBASE_CREDENTIALS
    )


    if not firebase_path.is_absolute():

        firebase_path = (
            ROOT
            /
            firebase_path
        )


    if not firebase_path.is_file():

        print(
            "[Firebase 未啟用] "
            f"找不到金鑰：{firebase_path}"
        )

        return


    try:

        if not firebase_admin._apps:

            credential = (
                credentials.Certificate(
                    str(firebase_path)
                )
            )

            firebase_admin.initialize_app(
                credential
            )


        firestore_db = (
            firestore.client()
        )


        print(
            "[Firebase 初始化成功]"
        )


    except Exception as error:

        firestore_db = None

        print(
            "[Firebase 初始化失敗] "
            f"{error}"
        )


# =========================================================
# 20. 跌倒截圖公開網址
# =========================================================

def build_snapshot_url(snapshot_path):
    """
    把 A 筆電本機 captures 裡的圖片路徑，
    轉成 C 端 Flutter 可以讀取的 HTTP 網址。
    """

    if snapshot_path is None:
        return None

    try:
        snapshot_path = Path(snapshot_path)

        if not snapshot_path.is_file():
            return None

        return (
            f"{PUBLIC_BASE_URL}/captures/"
            f"{snapshot_path.name}"
        )

    except Exception as error:
        print(
            "[Snapshot URL 建立失敗] "
            f"{error}"
        )
        return None


# =========================================================
# 21. Firebase 事件
# =========================================================

def create_firebase_event(
    confidence,
    snapshot_path=None,
):

    if firestore_db is None:

        return None

    snapshot_url = build_snapshot_url(
        snapshot_path
    )


    event_data = {

        "action":
            "falling",

        "confidence":
            round(
                float(confidence),
                4
            ),

        "detected_at":
            firestore.SERVER_TIMESTAMP,

        "notification_sent":
            False,

        "notification_error":
            None,

        "source":
            "windows_camera",

        "model":
            "YOLO26_V7",

        "status":
            "FALL_CONFIRMED",

        "ground_zone":
            True,

        # OpenAI 在原始通知送出後於背景分析，完成後更新這些欄位。
        "openai_status":
            "pending" if OPENAI_AVAILABLE else "unavailable",

        "openai_description":
            None,

        "openai_summary":
            None,

        "openai_confidence":
            None,

        "openai_error":
            None if OPENAI_AVAILABLE else globals().get(
                "OPENAI_IMPORT_ERROR",
                "openai_verifier unavailable",
            ),

        # Flutter App 讀這個網址顯示跌倒截圖
        "snapshot_url":
            snapshot_url,

        # 本機路徑保留給 A 端除錯使用
        "snapshot_path":
            str(snapshot_path)
            if snapshot_path
            else None,
    }


    try:

        _, document_reference = (

            firestore_db

            .collection(
                FIRESTORE_COLLECTION
            )

            .add(
                event_data
            )
        )


        print(
            "[Firebase 已建立事件] "
            f"{document_reference.id}"
        )


        return document_reference


    except Exception as error:

        print(
            "[Firebase 寫入失敗] "
            f"{error}"
        )

        return None


# =========================================================
# 22. Firebase 更新
# =========================================================

def update_firebase_notification(
    document_reference,
    notification_sent,
    notification_error=None,
):

    if document_reference is None:

        return


    try:

        document_reference.update({

            "notification_sent":
                notification_sent,

            "notification_error":
                notification_error,

            "notification_updated_at":
                firestore.SERVER_TIMESTAMP,
        })


    except Exception as error:

        print(
            "[Firebase 更新失敗] "
            f"{error}"
        )


# =========================================================
# 22.1 FCM 背景推播
# =========================================================

def send_fcm_notification(
    confidence,
    snapshot_path=None,
):
    """
    使用 Firebase Admin SDK 發送 Android 跌倒通知。

    通知內容：
    - 標題：🚨 偵測到跌倒
    - 顯示跌倒現場截圖
    - 不顯示信心度
    """

    if not FIREBASE_AVAILABLE:
        print(
            "[FCM 未發送] "
            "firebase-admin 不可用"
        )
        return False, "firebase-admin unavailable"

    if not firebase_admin._apps:
        print(
            "[FCM 未發送] "
            "Firebase 尚未初始化"
        )
        return False, "firebase not initialized"

    if not FCM_DEVICE_TOKEN:
        print(
            "[FCM 未發送] "
            ".env 沒有 FCM_DEVICE_TOKEN"
        )
        return False, "FCM_DEVICE_TOKEN missing"

    detected_time = (
        datetime.now()
        .strftime(
            "%Y-%m-%d %H:%M:%S"
        )
    )

    # 建立外網可讀取的跌倒圖片網址
    snapshot_url = build_snapshot_url(
        snapshot_path
    )

    print(
        f"[FCM Snapshot URL] "
        f"{snapshot_url}"
    )

    # -----------------------------------------------------
    # 通知文字
    # 不顯示信心度
    # -----------------------------------------------------

    notification_body = (
        "系統偵測到跌倒事件，"
        "請立即查看現場畫面並前往確認。"
    )

    # -----------------------------------------------------
    # App 內部仍保留完整事件資料
    # confidence 可以留著給警報紀錄頁使用
    # 只是通知欄不顯示
    # -----------------------------------------------------

    data_payload = {
        "type": "fall_alert",
        "status": "FALL_CONFIRMED",
        "action": "falling",
        "confidence": f"{float(confidence):.4f}",
        "detected_at": detected_time,
        "snapshot_url": snapshot_url or "",
    }

    try:

        message = messaging.Message(

            # -------------------------------------------------
            # 一般 FCM Notification
            # -------------------------------------------------
            notification=messaging.Notification(
                title="🚨 偵測到跌倒",
                body=notification_body,

                # FCM 通知圖片
                image=(
                    snapshot_url
                    if snapshot_url
                    else None
                ),
            ),

            data=data_payload,

            # -------------------------------------------------
            # Android 專用設定
            # -------------------------------------------------
            android=messaging.AndroidConfig(
                priority="high",

                notification=messaging.AndroidNotification(

                    title="🚨 偵測到跌倒",

                    body=notification_body,

                    # Big Picture 圖片
                    image=(
                        snapshot_url
                        if snapshot_url
                        else None
                    ),

                    # 鎖定畫面允許顯示內容
                    visibility="public",

                    # 使用手機預設通知聲
                    default_sound=True,

                    # 使用手機預設震動
                    default_vibrate_timings=True,
                ),
            ),

            token=FCM_DEVICE_TOKEN,
        )

        response = messaging.send(
            message
        )

        print(
            "[FCM 已發送圖片跌倒通知]"
        )

        print(
            f"[FCM Message ID] {response}"
        )

        return True, None

    except Exception as error:

        print(
            "[FCM 發送失敗] "
            f"{error}"
        )

        return False, str(error)


# =========================================================
# 22.2 LINE Messaging API
# =========================================================


def send_line_notification(
    confidence,
    snapshot_path=None,
):
    """發送 LINE Flex 跌倒警報，卡片內直接顯示跌倒截圖。"""

    if not LINE_CHANNEL_ACCESS_TOKEN:
        print("[LINE 未發送] .env 沒有 LINE_CHANNEL_ACCESS_TOKEN")
        return False, "LINE_CHANNEL_ACCESS_TOKEN missing"

    detected_time = datetime.now().strftime("%Y-%m-%d %H:%M:%S")

    # 跌倒截圖公開網址
    snapshot_url = build_snapshot_url(snapshot_path)

    # ---------------------------------------------------------
    # Flex Bubble
    # ---------------------------------------------------------

    bubble_contents = {
        "type": "bubble",
        "size": "mega",

        # -----------------------------------------------------
        # Header
        # -----------------------------------------------------
        "header": {
            "type": "box",
            "layout": "vertical",
            "backgroundColor": "#FF3B30",
            "paddingAll": "20px",
            "contents": [
                {
                    "type": "text",
                    "text": "🚨 操場緊急安全通報",
                    "color": "#FFFFFF",
                    "weight": "bold",
                    "size": "xl",
                    "wrap": True,
                }
            ],
        },

        # -----------------------------------------------------
        # Body
        # -----------------------------------------------------
        "body": {
            "type": "box",
            "layout": "vertical",
            "spacing": "md",
            "paddingAll": "20px",
            "contents": [
                {
                    "type": "text",
                    "text": "狀態：FALL CONFIRMED",
                    "weight": "bold",
                    "size": "lg",
                    "color": "#FF3B30",
                    "wrap": True,
                },               
                {
                    "type": "text",
                    "text": f"⚠ 信心度：{confidence * 100:.1f}%",
                    "size": "md",
                    "wrap": True,
                },
                {
                    "type": "text",
                    "text": f"🕒 時間：{detected_time}",
                    "size": "md",
                    "wrap": True,
                },
                {
                    "type": "separator",
                    "margin": "lg",
                },
                {
                    "type": "text",
                    "text": (
                        "📢 系統已確認持續跌倒事件。"
                        "請立即查看上方跌倒截圖並前往現場確認。"
                    ),
                    "size": "md",
                    "wrap": True,
                    "margin": "lg",
                },
            ],
        },

        # -----------------------------------------------------
        # Footer
        # 只保留 119
        # -----------------------------------------------------
        "footer": {
            "type": "box",
            "layout": "vertical",
            "paddingAll": "16px",
            "contents": [
                {
                    "type": "button",
                    "style": "primary",
                    "height": "sm",
                    "color": "#FF3B30",
                    "action": {
                        "type": "uri",
                        "label": "🚨 撥打 119",
                        "uri": "tel:119",
                    },
                }
            ],
        },
    }

    # ---------------------------------------------------------
    # 如果有公開的跌倒截圖網址
    # 就直接把圖片放進 Flex 卡片
    # ---------------------------------------------------------

    if snapshot_url:

        bubble_contents["hero"] = {
            "type": "image",
            "url": snapshot_url,
            "size": "full",
            "aspectRatio": "20:13",
            "aspectMode": "cover",
        }

    # ---------------------------------------------------------
    # Flex Message
    # ---------------------------------------------------------

    flex_message = {
        "type": "flex",
        "altText": (
            f"🚨 校園跌倒警報 "
            f"{confidence * 100:.1f}%"
        ),
        "contents": bubble_contents,
    }

    payload = {
        "messages": [
            flex_message
        ],
    }

    headers = {
        "Authorization":
            f"Bearer {LINE_CHANNEL_ACCESS_TOKEN}",

        "Content-Type":
            "application/json",
    }

    # ---------------------------------------------------------
    # 發送 LINE
    # ---------------------------------------------------------

    try:

        response = requests.post(
            "https://api.line.me/v2/bot/message/broadcast",
            headers=headers,
            json=payload,
            timeout=15,
        )

        response.raise_for_status()

        print(
            "[LINE Broadcast 已發送 "
            "跌倒截圖 + Flex 警報給所有好友]"
        )

        if snapshot_url:

            print(
                f"[LINE Snapshot URL] "
                f"{snapshot_url}"
            )

        else:

            print(
                "[LINE 注意] "
                "本次沒有可使用的 snapshot_url"
            )

        return True, None

    except requests.RequestException as error:

        error_text = str(error)

        if getattr(
            error,
            "response",
            None
        ) is not None:

            try:

                error_text = (
                    f"{error}; "
                    f"{error.response.text}"
                )

            except Exception:
                pass

        print(
            f"[LINE 發送失敗] "
            f"{error_text}"
        )

        return False, error_text

    except Exception as error:

        print(
            f"[LINE 處理失敗] "
            f"{error}"
        )

        return False, str(error)


# =========================================================
# 22.3 LINE OpenAI 分析結果
# =========================================================

def send_line_openai_analysis(openai_result, snapshot_path=None):
    """OpenAI 成功分析後，補送含截圖與 119 按鈕的 Flex 卡片。"""

    if not LINE_CHANNEL_ACCESS_TOKEN:
        print("[LINE OpenAI 未發送] 缺少 LINE_CHANNEL_ACCESS_TOKEN")
        return False, "LINE_CHANNEL_ACCESS_TOKEN missing"

    if not openai_result.get("success"):
        return False, "OpenAI analysis unavailable"

    snapshot_url = build_snapshot_url(snapshot_path)

    body_contents = [
        {
            "type": "text",
            "text": f"人物姿勢：{openai_result['posture']}",
            "size": "md",
            "wrap": True,
        },
        {
            "type": "text",
            "text": f"地面關係：{openai_result['ground_relation']}",
            "size": "md",
            "wrap": True,
        },
        {
            "type": "text",
            "text": f"疑似倒地：{openai_result['fall_support']}",
            "size": "md",
            "weight": "bold",
            "color": "#FF3B30",
            "wrap": True,
        },
        {
            "type": "text",
            "text": (
                "AI 參考信心度："
                f"{openai_result['confidence']}%"
            ),
            "size": "md",
            "wrap": True,
        },
        {
            "type": "text",
            "text": f"判斷依據：{openai_result['confidence_reason']}",
            "size": "sm",
            "color": "#555555",
            "wrap": True,
        },
        {
            "type": "text",
            "text": f"畫面限制：{openai_result['limitations']}",
            "size": "sm",
            "color": "#555555",
            "wrap": True,
        },
        {
            "type": "separator",
            "margin": "lg",
        },
        {
            "type": "text",
            "text": f"事件摘要：{openai_result['summary']}",
            "size": "md",
            "wrap": True,
            "margin": "lg",
        },
        {
            "type": "text",
            "text": (
                "⚠ 單張影像分析僅供現場確認參考，"
                "不能證明實際跌倒過程或人員健康狀況。"
            ),
            "size": "xs",
            "color": "#888888",
            "wrap": True,
            "margin": "lg",
        },
    ]

    bubble_contents = {
        "type": "bubble",
        "size": "mega",
        "header": {
            "type": "box",
            "layout": "vertical",
            "backgroundColor": "#2563EB",
            "paddingAll": "20px",
            "contents": [
                {
                    "type": "text",
                    "text": "🤖 AI 影像分析結果",
                    "color": "#FFFFFF",
                    "weight": "bold",
                    "size": "xl",
                    "wrap": True,
                }
            ],
        },
        "body": {
            "type": "box",
            "layout": "vertical",
            "spacing": "md",
            "paddingAll": "20px",
            "contents": body_contents,
        },
        "footer": {
            "type": "box",
            "layout": "vertical",
            "paddingAll": "16px",
            "contents": [
                {
                    "type": "button",
                    "style": "primary",
                    "height": "sm",
                    "color": "#FF3B30",
                    "action": {
                        "type": "uri",
                        "label": "🚨 撥打 119",
                        "uri": "tel:119",
                    },
                }
            ],
        },
    }

    if snapshot_url:
        bubble_contents["hero"] = {
            "type": "image",
            "url": snapshot_url,
            "size": "full",
            "aspectRatio": "20:13",
            "aspectMode": "cover",
        }

    flex_message = {
        "type": "flex",
        "altText": (
            "🤖 AI 影像分析："
            f"{openai_result['fall_support']}，"
            f"參考信心度 {openai_result['confidence']}%"
        ),
        "contents": bubble_contents,
    }

    payload = {
        "messages": [
            flex_message
        ],
    }

    headers = {
        "Authorization": f"Bearer {LINE_CHANNEL_ACCESS_TOKEN}",
        "Content-Type": "application/json",
    }

    try:
        response = requests.post(
            "https://api.line.me/v2/bot/message/broadcast",
            headers=headers,
            json=payload,
            timeout=15,
        )
        response.raise_for_status()
        print(
            "[LINE Broadcast 已發送 OpenAI 截圖 + "
            "Flex 分析結果給所有好友]"
        )
        return True, None

    except requests.RequestException as error:
        error_text = str(error)
        if getattr(error, "response", None) is not None:
            try:
                error_text = f"{error}; {error.response.text}"
            except Exception:
                pass
        print(f"[LINE OpenAI 發送失敗] {error_text}")
        return False, error_text

    except Exception as error:
        print(f"[LINE OpenAI 處理失敗] {error}")
        return False, str(error)


# =========================================================
# 23. 截圖
# =========================================================

def save_fall_snapshot(frame):

    try:

        timestamp = (
            datetime.now()
            .strftime(
                "%Y%m%d_%H%M%S_%f"
            )
        )

        file_path = (
            CAPTURE_DIR
            /
            f"fall_{timestamp}.jpg"
        )

        # -------------------------------------------------
        # 將跌倒截圖縮成 LINE / 手機適合的 1024 x 576
        # -------------------------------------------------
        line_snapshot = cv2.resize(
            frame,
            (1024, 576),
            interpolation=cv2.INTER_AREA
        )

        success = cv2.imwrite(
            str(file_path),
            line_snapshot,
            [cv2.IMWRITE_JPEG_QUALITY, 85]
        )

        if success:

            print(
                "[跌倒截圖已儲存]"
            )

            print(
                file_path
            )

            return file_path

    except Exception as error:

        print(
            "[跌倒截圖失敗] "
            f"{error}"
        )

    return None


# =========================================================
# 25. 跌倒事件 Thread
# =========================================================

def process_confirmed_fall(
    confidence,
    snapshot_path,
):
    document_reference = create_firebase_event(
        confidence,
        snapshot_path,
    )

    # LINE 跌倒警報優先發送，不等待 OpenAI 或 FCM。
    line_sent, line_error = send_line_notification(
        confidence,
        snapshot_path,
    )

    # App 的 FCM 警報也先送出，不等待 AI 圖片分析。
    fcm_sent, fcm_error = send_fcm_notification(
        confidence,
        snapshot_path,
    )

    # OpenAI 緊接在 LINE 警報後執行並補送分析結果。
    openai_result = None
    openai_line_sent = False
    openai_line_error = None

    if OPENAI_AVAILABLE:
        print("[OpenAI] 開始分析跌倒截圖")
        openai_result = analyze_fall_image(snapshot_path)

        if openai_result["success"]:
            print("[OpenAI 分析成功]")
            print(openai_result["description"])
            (
                openai_line_sent,
                openai_line_error,
            ) = send_line_openai_analysis(
                openai_result,
                snapshot_path,
            )
        else:
            print(f"[OpenAI 分析失敗] {openai_result['error']}")
            openai_line_error = "OpenAI analysis failed"
    else:
        openai_line_error = globals().get(
            "OPENAI_IMPORT_ERROR",
            "openai_verifier unavailable",
        )
        print(f"[OpenAI 未啟用] {openai_line_error}")

    if document_reference is not None:
        update_data = {
            "notification_sent": bool(line_sent or fcm_sent),
            "notification_error": (
                None
                if (line_sent or fcm_sent)
                else f"line={line_error}; fcm={fcm_error}"
            ),
            "line_sent": bool(line_sent),
            "line_error": line_error,
            "fcm_sent": bool(fcm_sent),
            "fcm_error": fcm_error,
            "openai_line_sent": bool(openai_line_sent),
            "openai_line_error": openai_line_error,
            "notification_updated_at": firestore.SERVER_TIMESTAMP,
        }

        if openai_result is not None:
            update_data.update({
                "openai_status": (
                    "completed" if openai_result["success"] else "failed"
                ),
                "openai_model": openai_result["model"],
                "openai_description": openai_result["description"],
                "openai_summary": openai_result["summary"],
                "openai_fall_support": openai_result["fall_support"],
                "openai_confidence": openai_result["confidence"],
                "openai_confidence_reason": openai_result["confidence_reason"],
                "openai_posture": openai_result["posture"],
                "openai_ground_relation": openai_result["ground_relation"],
                "openai_limitations": openai_result["limitations"],
                "openai_attempts": openai_result["attempts"],
                "openai_elapsed_seconds": openai_result["elapsed_seconds"],
                "openai_error": openai_result["error"],
                "openai_updated_at": firestore.SERVER_TIMESTAMP,
            })
        else:
            update_data.update({
                "openai_status": "unavailable",
                "openai_error": openai_line_error,
            })

        try:
            document_reference.update(update_data)
            print("[Firebase 已更新通知與 OpenAI 結果]")
        except Exception as error:
            print(f"[Firebase 更新事件結果失敗] {error}")


def start_fall_event_thread(
    confidence,
    snapshot_path,
):

    thread = threading.Thread(

        target=process_confirmed_fall,

        args=(
            confidence,
            snapshot_path,
        ),

        daemon=True,
    )


    thread.start()


# =========================================================
# 25. IoU
# =========================================================

def calculate_iou(
    box_a,
    box_b,
):

    ax1, ay1, ax2, ay2 = box_a

    bx1, by1, bx2, by2 = box_b


    inter_x1 = max(
        ax1,
        bx1
    )

    inter_y1 = max(
        ay1,
        by1
    )

    inter_x2 = min(
        ax2,
        bx2
    )

    inter_y2 = min(
        ay2,
        by2
    )


    inter_width = max(
        0,
        inter_x2 - inter_x1
    )

    inter_height = max(
        0,
        inter_y2 - inter_y1
    )


    intersection = (
        inter_width
        *
        inter_height
    )


    area_a = (
        max(
            0,
            ax2 - ax1
        )
        *
        max(
            0,
            ay2 - ay1
        )
    )


    area_b = (
        max(
            0,
            bx2 - bx1
        )
        *
        max(
            0,
            by2 - by1
        )
    )


    union = (
        area_a
        +
        area_b
        -
        intersection
    )


    if union <= 0:

        return 0.0


    return (
        intersection
        /
        union
    )


# =========================================================
# 26. 重複框
# =========================================================

def remove_duplicate_boxes(
    detections
):

    if not detections:

        return []


    sorted_detections = sorted(

        detections,

        key=lambda item:
            item["confidence"],

        reverse=True,
    )


    kept = []


    for detection in sorted_detections:

        duplicate = False


        for kept_detection in kept:

            iou = calculate_iou(

                detection[
                    "coordinates"
                ],

                kept_detection[
                    "coordinates"
                ],
            )


            if (
                iou
                >=
                DUPLICATE_IOU_THRESHOLD
            ):

                duplicate = True

                break


        if not duplicate:

            kept.append(
                detection
            )


    return kept


# =========================================================
# 27. 畫框
# =========================================================

def draw_detection(
    frame,
    class_name,
    confidence,
    coordinates,
):

    x1, y1, x2, y2 = (
        coordinates
    )


    color = BOX_COLORS.get(

        class_name,

        (255, 255, 255)
    )


    display_name = (
        DISPLAY_NAMES.get(

            class_name,

            class_name.upper()
        )
    )


    label = (

        f"{display_name} "

        f"{confidence:.2f}"
    )


    cv2.rectangle(

        frame,

        (x1, y1),

        (x2, y2),

        color,

        2,
    )


    cv2.putText(

        frame,

        label,

        (
            x1,

            max(
                y1 - 10,
                25
            )
        ),

        cv2.FONT_HERSHEY_SIMPLEX,

        0.65,

        color,

        2,

        cv2.LINE_AA,
    )


# =========================================================
# 28. YOLO
# =========================================================

def detect_actions(frame):

    detections = []


    results = model.predict(

        source=frame,

        conf=CONF_THRESHOLD,

        imgsz=YOLO_IMAGE_SIZE,

        agnostic_nms=True,

        iou=YOLO_NMS_IOU,

        max_det=MAX_DETECTIONS,

        verbose=False,
    )


    result = results[0]


    if result.boxes is None:

        return []


    for box in result.boxes:

        class_id = int(
            box.cls[0].item()
        )


        confidence = float(
            box.conf[0].item()
        )


        class_name = str(
            model.names[
                class_id
            ]
        ).lower().strip()


        if class_name not in (
            "standing",
            "sit_squat",
            "falling",
        ):

            continue


        coords = (

            box.xyxy[0]

            .cpu()

            .numpy()

            .astype(int)

            .tolist()
        )


        detections.append({

            "class_id":
                class_id,

            "class_name":
                class_name,

            "confidence":
                confidence,

            "coordinates":
                tuple(coords),
        })


    return remove_duplicate_boxes(
        detections
    )


# =========================================================
# 29. 最佳偵測
# =========================================================

def get_best_detection(
    detections
):

    if not detections:

        return (
            "none",
            0.0
        )


    best = max(

        detections,

        key=lambda item:
            item["confidence"]
    )


    return (

        best[
            "class_name"
        ],

        best[
            "confidence"
        ],
    )


# =========================================================
# 30. Falling Candidate
# =========================================================

def get_falling_candidates(
    detections,
    frame_height,
):
    """
    V7.1 跌倒候選判斷。

    核心原則：
    - YOLO 必須判斷為 falling
    - confidence 必須達標
    - 人體框中心或底部必須接近 Ground Zone
    - width / height 只做 Debug，不再一票否決

    回傳：
    - valid: 真正送進 Stage 1 / Stage 2 的候選
    - raw_debug: 信心度最高的 falling 原始幾何資訊
    """

    valid = []
    raw_debug = None

    for detection in detections:

        if detection["class_name"] != "falling":
            continue

        confidence = float(
            detection["confidence"]
        )

        x1, y1, x2, y2 = (
            detection["coordinates"]
        )

        width = max(
            1,
            x2 - x1
        )

        height = max(
            1,
            y2 - y1
        )

        horizontal_ratio = (
            width
            /
            height
        )

        center_y = (
            y1 + y2
        ) / 2.0

        center_y_ratio = (
            center_y
            /
            float(frame_height)
        )

        bottom_y_ratio = (
            y2
            /
            float(frame_height)
        )

        center_ground_ok = (
            center_y_ratio
            >=
            GROUND_CENTER_Y_MIN
        )

        bottom_ground_ok = (
            bottom_y_ratio
            >=
            GROUND_BOTTOM_Y_MIN
        )

        # 中心或框底部只要有一個接近地面即可。
        # 這比強制 width / height 更能處理前後方向倒下的透視。
        ground_ok = (
            center_ground_ok
            or
            bottom_ground_ok
        )

        horizontal_ok = (
            horizontal_ratio
            >=
            FALL_HORIZONTAL_RATIO
        )

        if confidence < FALL_CONF_MIN:
            candidate_ok = False
            reason = "LOW_CONF"

        elif not ground_ok:
            candidate_ok = False
            reason = "NOT_GROUND"

        else:
            candidate_ok = True

            # 比例未達 0.85 仍接受，只標記為透視型跌倒，方便除錯。
            if horizontal_ok:
                reason = "ACCEPTED"
            else:
                reason = "ACCEPTED_PERSPECTIVE"

        debug_info = {
            "confidence": confidence,
            "ratio": horizontal_ratio,
            "center_y_ratio": center_y_ratio,
            "bottom_y_ratio": bottom_y_ratio,
            "ground_ok": ground_ok,
            "horizontal_ok": horizontal_ok,
            "candidate_ok": candidate_ok,
            "reason": reason,
            "coordinates": detection["coordinates"],
        }

        # Debug 面板永遠顯示信心度最高的 falling，
        # 即使它最後沒有進入 Stage 1。
        if (
            raw_debug is None
            or
            confidence > raw_debug["confidence"]
        ):
            raw_debug = debug_info.copy()

        if not candidate_ok:
            continue

        valid.append(
            debug_info.copy()
        )

    return valid, raw_debug


# =========================================================
# 31. 重設 SUSPECTED
# =========================================================

def reset_suspected_fall():

    global suspected_fall

    global suspect_start_time

    global suspect_nonfall_streak

    global current_confirm_count


    suspected_fall = False

    suspect_start_time = 0.0

    suspect_nonfall_streak = 0

    current_confirm_count = 0


    confirm_history.clear()


# =========================================================
# 32. 核心狀態機
# =========================================================

def update_fall_state(
    detections,
    displayed_frame,
):

    global alert_active

    global suspected_fall

    global suspect_start_time

    global suspect_nonfall_streak

    global alert_nonfall_streak

    global last_fall_event_time

    global current_fall_count

    global current_confirm_count

    global current_fall_confidence

    global current_fall_ratio

    global current_center_y_ratio

    global current_raw_fall_confidence

    global current_raw_fall_ratio

    global current_raw_center_y_ratio

    global current_raw_bottom_y_ratio

    global current_ground_ok

    global current_candidate_ok

    global current_reject_reason

    global current_alert_clear_count


    current_time = (
        time.time()
    )


    frame_height = (
        displayed_frame.shape[0]
    )


    # =====================================================
    # 暖機
    # =====================================================

    if (
        current_time
        -
        system_start_time
        <
        WARMUP_SECONDS
    ):

        fall_history.clear()

        reset_suspected_fall()


        current_fall_count = 0

        current_fall_confidence = 0.0

        current_fall_ratio = 0.0

        current_center_y_ratio = 0.0

        current_raw_fall_confidence = 0.0

        current_raw_fall_ratio = 0.0

        current_raw_center_y_ratio = 0.0

        current_raw_bottom_y_ratio = 0.0

        current_ground_ok = False

        current_candidate_ok = False

        current_reject_reason = "WARMUP"

        alert_nonfall_streak = 0

        current_alert_clear_count = 0


        return


    # =====================================================
    # Falling Candidates（V7.1）
    # =====================================================

    (
        falling_candidates,
        raw_fall_debug,
    ) = get_falling_candidates(
        detections,
        frame_height,
    )

    frame_has_falling = (
        len(falling_candidates)
        >
        0
    )

    # -----------------------------------------------------
    # 原始 falling Debug：不管有沒有通過 Candidate 都顯示
    # -----------------------------------------------------
    if raw_fall_debug is not None:

        current_raw_fall_confidence = (
            raw_fall_debug["confidence"]
        )

        current_raw_fall_ratio = (
            raw_fall_debug["ratio"]
        )

        current_raw_center_y_ratio = (
            raw_fall_debug["center_y_ratio"]
        )

        current_raw_bottom_y_ratio = (
            raw_fall_debug["bottom_y_ratio"]
        )

        current_ground_ok = bool(
            raw_fall_debug["ground_ok"]
        )

        current_candidate_ok = bool(
            raw_fall_debug["candidate_ok"]
        )

        current_reject_reason = str(
            raw_fall_debug["reason"]
        )

    else:

        current_raw_fall_confidence = 0.0
        current_raw_fall_ratio = 0.0
        current_raw_center_y_ratio = 0.0
        current_raw_bottom_y_ratio = 0.0
        current_ground_ok = False
        current_candidate_ok = False
        current_reject_reason = "NO_FALLING"

    # -----------------------------------------------------
    # 真正送進 Stage 1 / Stage 2 的有效 Candidate
    # -----------------------------------------------------
    if falling_candidates:

        best_fall = max(
            falling_candidates,
            key=lambda item: item["confidence"]
        )

        current_fall_confidence = (
            best_fall["confidence"]
        )

        current_fall_ratio = (
            best_fall["ratio"]
        )

        current_center_y_ratio = (
            best_fall["center_y_ratio"]
        )

    else:

        current_fall_confidence = 0.0
        current_fall_ratio = 0.0
        current_center_y_ratio = 0.0


    # =====================================================
    # 有沒有正常姿勢
    # =====================================================

    frame_has_standing = any(

        detection[
            "class_name"
        ]
        ==
        "standing"

        and

        detection[
            "confidence"
        ]
        >=
        0.30

        for detection
        in detections
    )


    frame_has_sit_squat = any(

        detection[
            "class_name"
        ]
        ==
        "sit_squat"

        and

        detection[
            "confidence"
        ]
        >=
        0.30

        for detection
        in detections
    )


    frame_has_recovered_pose = (

        frame_has_standing

        or

        frame_has_sit_squat
    )


    # =====================================================
    # Stage 1
    # =====================================================

    if not alert_active:

        fall_history.append(

            1
            if frame_has_falling
            else 0
        )


        current_fall_count = sum(
            fall_history
        )


        first_stage_confirmed = (

            len(
                fall_history
            )
            ==
            FALL_WINDOW_SIZE

            and

            current_fall_count
            >=
            FALL_REQUIRED
        )


        # =================================================
        # Stage 1 → SUSPECTED
        # =================================================

        if (

            first_stage_confirmed

            and

            not suspected_fall
        ):

            suspected_fall = True

            suspect_start_time = (
                current_time
            )

            suspect_nonfall_streak = 0

            confirm_history.clear()


            print()
            print("=" * 75)

            print(
                "⚠ SUSPECTED FALL"
            )

            print(
                f"Stage 1 = "
                f"{current_fall_count}/"
                f"{FALL_WINDOW_SIZE}"
            )

            print(
                f"Confidence = "
                f"{current_fall_confidence:.2f}"
            )

            print(
                f"Ratio = "
                f"{current_fall_ratio:.2f}"
            )

            print(
                f"Center Y = "
                f"{current_center_y_ratio:.2f}"
            )

            print("=" * 75)
            print()


    # =====================================================
    # Stage 2
    # =====================================================

    if (
        suspected_fall
        and
        not alert_active
    ):

        confirm_history.append(

            1
            if frame_has_falling
            else 0
        )


        current_confirm_count = sum(
            confirm_history
        )


        if frame_has_falling:

            suspect_nonfall_streak = 0

        else:

            suspect_nonfall_streak += 1


        suspect_elapsed = (

            current_time
            -
            suspect_start_time
        )


        # =================================================
        # 疑似跌倒恢復
        # =================================================

        if (
            suspect_nonfall_streak
            >=
            SUSPECT_CANCEL_NONFALL_FRAMES
        ):

            print()
            print(
                "[疑似跌倒取消]"
            )

            print(
                "姿勢已恢復，不發通知"
            )

            print()


            reset_suspected_fall()

            fall_history.clear()

            current_fall_count = 0


            return


        # =================================================
        # Stage 2 正式成立
        # =================================================

        enough_time = (

            suspect_elapsed
            >=
            SUSPECT_CONFIRM_SECONDS
        )


        enough_confirm_frames = (

            len(
                confirm_history
            )
            ==
            CONFIRM_WINDOW_SIZE

            and

            current_confirm_count
            >=
            CONFIRM_REQUIRED
        )


        if (
            enough_time
            and
            enough_confirm_frames
        ):

            since_last_event = (

                current_time
                -
                last_fall_event_time
            )


            if (
                since_last_event
                >=
                FALL_EVENT_COOLDOWN
            ):

                alert_active = True

                alert_nonfall_streak = 0

                current_alert_clear_count = 0

                last_fall_event_time = (
                    current_time
                )


                print()
                print("=" * 75)

                print(
                    "!!! FALL CONFIRMED !!!"
                )

                print(
                    f"Confidence = "
                    f"{current_fall_confidence:.2f}"
                )

                print(
                    f"Ratio = "
                    f"{current_fall_ratio:.2f}"
                )

                print(
                    f"Center Y = "
                    f"{current_center_y_ratio:.2f}"
                )

                print("=" * 75)
                print()


                snapshot_path = (
                    save_fall_snapshot(
                        displayed_frame.copy()
                    )
                )


                start_fall_event_thread(

                    current_fall_confidence,

                    snapshot_path,
                )


                reset_suspected_fall()


    # =====================================================
    # FALL CONFIRMED 後解除
    # =====================================================

    if alert_active:


        # -------------------------------------------------
        # 仍有真正 Falling Candidate
        # → 絕對不能解除
        # -------------------------------------------------

        if frame_has_falling:

            alert_nonfall_streak = 0


        # -------------------------------------------------
        # 沒有 falling
        # 且模型看到 standing / sit_squat
        # → 開始累積恢復
        # -------------------------------------------------

        elif frame_has_recovered_pose:

            alert_nonfall_streak += 1


        # -------------------------------------------------
        # 沒偵測到人或狀態不確定
        # 不累積
        # -------------------------------------------------

        else:

            alert_nonfall_streak = 0


        current_alert_clear_count = (
            alert_nonfall_streak
        )


        if (
            alert_nonfall_streak
            >=
            ALERT_CLEAR_NONFALL_FRAMES
        ):

            alert_active = False


            alert_nonfall_streak = 0

            current_alert_clear_count = 0


            fall_history.clear()

            confirm_history.clear()


            current_fall_count = 0

            current_confirm_count = 0

            current_fall_confidence = 0.0

            current_fall_ratio = 0.0

            current_center_y_ratio = 0.0

            current_raw_fall_confidence = 0.0

            current_raw_fall_ratio = 0.0

            current_raw_center_y_ratio = 0.0

            current_raw_bottom_y_ratio = 0.0

            current_ground_ok = False

            current_candidate_ok = False

            current_reject_reason = "ALERT_CLEARED"


            print()
            print("=" * 75)

            print(
                "[跌倒警報解除]"
            )

            print(
                "已持續偵測不到有效 Falling"
            )

            print(
                "目前姿勢為 Standing / Sit-Squat"
            )

            print("=" * 70)
            print()


# =========================================================
# 33. Ground Zone
# =========================================================

def draw_ground_zone(frame):

    height, width = (
        frame.shape[:2]
    )


    ground_y = int(

        height
        *
        GROUND_CENTER_Y_MIN
    )


    cv2.line(

        frame,

        (0, ground_y),

        (width, ground_y),

        (0, 255, 255),

        2,
    )


    cv2.putText(

        frame,

        (
            "GROUND CENTER "
            f"{GROUND_CENTER_Y_MIN:.2f}"
        ),

        (
            max(
                10,
                width - 290
            ),

            max(
                30,
                ground_y - 10
            ),
        ),

        cv2.FONT_HERSHEY_SIMPLEX,

        0.60,

        (0, 255, 255),

        2,

        cv2.LINE_AA,
    )


# =========================================================
# 34. 狀態面板
# =========================================================

def draw_status_panel(
    frame,
    best_class,
    best_confidence,
    fps,
    person_count,
):

    # V7.1：面板加入 Raw Falling / Candidate / Reject Reason，
    # 之後若 Stage 1 沒增加，可以直接看是哪個條件造成。
    cv2.rectangle(
        frame,
        (10, 10),
        (480, 325),
        (0, 0, 0),
        -1,
    )

    ground_text = (
        "YES"
        if current_ground_ok
        else "NO"
    )

    candidate_text = (
        "YES"
        if current_candidate_ok
        else "NO"
    )

    lines = [
        f"YOLO26 V7.1 | FPS: {fps:.1f}",
        f"Current: {best_class} {best_confidence:.2f}",
        f"Persons: {person_count}",
        f"Stage 1: {current_fall_count}/{FALL_WINDOW_SIZE}",
        f"Stage 2: {current_confirm_count}/{CONFIRM_WINDOW_SIZE}",
        f"Raw Fall Conf: {current_raw_fall_confidence:.2f}",
        f"Box Ratio: {current_raw_fall_ratio:.2f}",
        f"Center Y: {current_raw_center_y_ratio:.2f}",
        f"Bottom Y: {current_raw_bottom_y_ratio:.2f}",
        f"Ground OK: {ground_text}",
        f"Candidate: {candidate_text}",
        f"Reason: {current_reject_reason}",
        f"Clear: {current_alert_clear_count}/{ALERT_CLEAR_NONFALL_FRAMES}",
    ]

    y = 28

    for line in lines:

        cv2.putText(
            frame,
            line,
            (20, y),
            cv2.FONT_HERSHEY_SIMPLEX,
            0.46,
            (255, 255, 255),
            1,
            cv2.LINE_AA,
        )

        y += 21

    elapsed = (
        time.time()
        -
        system_start_time
    )

    if elapsed < WARMUP_SECONDS:

        status_text = "STATUS: WARMING UP"
        status_color = (0, 255, 255)

    elif alert_active:

        status_text = "STATUS: FALL CONFIRMED"
        status_color = (0, 0, 255)

    elif suspected_fall:

        status_text = "STATUS: SUSPECTED FALL"
        status_color = (0, 165, 255)

    else:

        status_text = "STATUS: MONITORING"
        status_color = (0, 255, 0)

    cv2.putText(
        frame,
        status_text,
        (20, 313),
        cv2.FONT_HERSHEY_SIMPLEX,
        0.55,
        status_color,
        2,
        cv2.LINE_AA,
    )


# =========================================================
# 35. Alert Banner
# =========================================================

def draw_alert_banner(frame):

    height, width = frame.shape[:2]

    # -----------------------------------------------------
    # FALL CONFIRMED：Demo / Debug 都保留
    # -----------------------------------------------------
    if alert_active:

        banner_top = int(height * 0.58)
        banner_bottom = min(
            height - 1,
            banner_top + 85,
        )

        cv2.rectangle(
            frame,
            (0, banner_top),
            (width, banner_bottom),
            (0, 0, 255),
            -1,
        )

        cv2.putText(
            frame,
            "FALL CONFIRMED",
            (40, banner_top + 58),
            cv2.FONT_HERSHEY_SIMPLEX,
            1.65,
            (255, 255, 255),
            4,
            cv2.LINE_AA,
        )

        return

    # -----------------------------------------------------
    # Demo 模式：其他狀態不疊字
    # -----------------------------------------------------
    if DEMO_CLEAN_VIEW:
        return

    # -----------------------------------------------------
    # Debug 模式才顯示 SUSPECTED FALL
    # -----------------------------------------------------
    if suspected_fall:

        banner_top = int(height * 0.58)
        banner_bottom = min(
            height - 1,
            banner_top + 85,
        )

        cv2.rectangle(
            frame,
            (0, banner_top),
            (width, banner_bottom),
            (0, 165, 255),
            -1,
        )

        cv2.putText(
            frame,
            "SUSPECTED FALL - VERIFYING",
            (30, banner_top + 55),
            cv2.FONT_HERSHEY_SIMPLEX,
            1.20,
            (255, 255, 255),
            3,
            cv2.LINE_AA,
        )


# =========================================================
# 36. Camera / Monitoring Control
# =========================================================

def reset_monitoring_state(status="MONITORING_OFF"):
    """重設一次監控工作階段的跌倒狀態，但不關閉 Flask / Firebase / LINE。"""

    global alert_active
    global suspected_fall
    global suspect_start_time
    global suspect_nonfall_streak
    global alert_nonfall_streak
    global last_fall_event_time

    global current_status
    global current_confidence
    global current_fall_count
    global current_confirm_count
    global current_fall_confidence
    global current_fall_ratio
    global current_center_y_ratio

    global current_raw_fall_confidence
    global current_raw_fall_ratio
    global current_raw_center_y_ratio
    global current_raw_bottom_y_ratio

    global current_ground_ok
    global current_candidate_ok
    global current_reject_reason
    global current_alert_clear_count

    alert_active = False
    suspected_fall = False
    suspect_start_time = 0.0
    suspect_nonfall_streak = 0
    alert_nonfall_streak = 0
    last_fall_event_time = 0.0

    fall_history.clear()
    confirm_history.clear()

    current_status = status
    current_confidence = 0.0
    current_fall_count = 0
    current_confirm_count = 0
    current_fall_confidence = 0.0
    current_fall_ratio = 0.0
    current_center_y_ratio = 0.0

    current_raw_fall_confidence = 0.0
    current_raw_fall_ratio = 0.0
    current_raw_center_y_ratio = 0.0
    current_raw_bottom_y_ratio = 0.0

    current_ground_ok = False
    current_candidate_ok = False
    current_reject_reason = status
    current_alert_clear_count = 0


def generate_frames():

    global current_status
    global current_confidence
    global monitoring_enabled

    # 監控關閉時，不要占用攝影機。
    if not monitoring_enabled:
        current_status = "MONITORING_OFF"
        current_confidence = 0.0
        print("[監控] 攝影機目前為關閉狀態")
        return

    with camera_lock:

        # 等待 camera_lock 的期間，使用者可能已經按了關閉。
        if not monitoring_enabled:
            current_status = "MONITORING_OFF"
            current_confidence = 0.0
            return

        camera = cv2.VideoCapture(
            CAMERA_INDEX,
            cv2.CAP_DSHOW,
        )

        camera.set(
            cv2.CAP_PROP_FRAME_WIDTH,
            CAMERA_WIDTH,
        )

        camera.set(
            cv2.CAP_PROP_FRAME_HEIGHT,
            CAMERA_HEIGHT,
        )

        camera.set(
            cv2.CAP_PROP_FPS,
            CAMERA_FPS,
        )

        camera.set(
            cv2.CAP_PROP_BUFFERSIZE,
            1,
        )

        if not camera.isOpened():

            print("[錯誤] 無法開啟攝影機")
            print(f"CAMERA_INDEX={CAMERA_INDEX}")

            current_status = "CAMERA_ERROR"
            current_confidence = 0.0
            monitoring_enabled = False
            return

        print()
        print("[攝影機已開啟]")
        print(
            f"[解析度] "
            f"{CAMERA_WIDTH}x"
            f"{CAMERA_HEIGHT}"
        )
        print(
            f"[Ground Zone] "
            f"{GROUND_CENTER_Y_MIN}"
        )
        print()

        previous_time = time.time()
        frame_count = 0
        displayed_frame = None

        try:

            while True:

                # 網頁按下「關閉監控」後，在下一個影格釋放鏡頭。
                if not monitoring_enabled:
                    print("[監控] 收到關閉指令")
                    break

                success, frame = camera.read()

                if (
                    not success
                    or
                    frame is None
                ):
                    print("[錯誤] 無法讀取攝影機")
                    break

                frame_count += 1

                should_infer = (
                    frame_count
                    %
                    INFERENCE_INTERVAL
                    ==
                    0
                    or
                    displayed_frame
                    is None
                )

                if should_infer:

                    displayed_frame = frame.copy()

                    try:

                        detections = detect_actions(
                            frame
                        )

                        for detection in detections:

                            draw_detection(
                                displayed_frame,
                                detection["class_name"],
                                detection["confidence"],
                                detection["coordinates"],
                            )

                        update_fall_state(
                            detections,
                            displayed_frame,
                        )

                        (
                            best_class,
                            best_confidence,
                        ) = get_best_detection(
                            detections
                        )

                        current_status = best_class
                        current_confidence = best_confidence

                    except Exception as error:

                        print(
                            "[YOLO 推論失敗] "
                            f"{error}"
                        )

                        detections = []
                        best_class = "error"
                        best_confidence = 0.0

                    now = time.time()

                    elapsed = max(
                        now - previous_time,
                        0.0001,
                    )

                    fps = (
                        INFERENCE_INTERVAL
                        /
                        elapsed
                    )

                    previous_time = now

                    # Demo 模式隱藏 Ground Zone 與左上角 Debug 面板。
                    # 改成 False 時可恢復完整開發資訊。
                    if not DEMO_CLEAN_VIEW:

                        draw_ground_zone(
                            displayed_frame
                        )

                        draw_status_panel(
                            displayed_frame,
                            best_class,
                            best_confidence,
                            fps,
                            len(detections),
                        )

                    # Demo 模式只會顯示 FALL CONFIRMED。
                    draw_alert_banner(
                        displayed_frame
                    )

                if displayed_frame is None:
                    displayed_frame = frame.copy()

                encode_success, buffer = cv2.imencode(
                    ".jpg",
                    displayed_frame,
                    [
                        int(
                            cv2.IMWRITE_JPEG_QUALITY
                        ),
                        JPEG_QUALITY,
                    ],
                )

                if not encode_success:
                    continue

                yield (
                    b"--frame\r\n"
                    b"Content-Type: "
                    b"image/jpeg\r\n\r\n"
                    +
                    buffer.tobytes()
                    +
                    b"\r\n"
                )

        finally:

            camera.release()

            if not monitoring_enabled:
                current_status = "MONITORING_OFF"
                current_confidence = 0.0

            print("[攝影機已關閉]")


# =========================================================
# 37. Flask 首頁
# =========================================================

@app.route("/")
def index():

    monitor_status_text = (
        "啟動"
        if monitoring_enabled
        else "關閉"
    )

    video_src = (
        "/video_feed"
        if monitoring_enabled
        else ""
    )

    return f"""
    <!DOCTYPE html>

    <html lang="zh-Hant">

    <head>
        <meta charset="UTF-8">

        <meta
            name="viewport"
            content="width=device-width, initial-scale=1.0"
        >

        <title>
            Campus Playground Safety System
        </title>
    </head>

    <body style="
        margin:0;
        background:#111;
        color:white;
        font-family:Arial,sans-serif;
        text-align:center;
    ">

        <h2>
            YOLO26 校園跌倒安全監測系統
        </h2>

        <p>
            綠色：Standing　
            黃色：Sit / Squat　
            紅色：Falling
        </p>

        <p>
            Ground Center {GROUND_CENTER_Y_MIN:.2f} ｜
            Ground Bottom {GROUND_BOTTOM_Y_MIN:.2f}
        </p>

        <p>
            YOLO Falling + Ground
            → Stage 1
            → Stage 2
            → FALL CONFIRMED
        </p>

        <p>
            恢復 Standing / Sit-Squat
            且持續沒有 Falling
            → 自動解除警報
        </p>

        <div style="
            margin:20px 0;
        ">

            <button
                id="startButton"
                onclick="startMonitoring()"
                style="
                    background:#22c55e;
                    color:white;
                    border:none;
                    padding:12px 24px;
                    margin-right:10px;
                    border-radius:8px;
                    font-size:18px;
                    cursor:pointer;
                "
            >
                📷 啟動監控
            </button>

            <button
                id="stopButton"
                onclick="stopMonitoring()"
                style="
                    background:#ef4444;
                    color:white;
                    border:none;
                    padding:12px 24px;
                    border-radius:8px;
                    font-size:18px;
                    cursor:pointer;
                "
            >
                ⏹ 關閉監控
            </button>

            <p id="monitorStatus">
                監控狀態：{monitor_status_text}
            </p>

        </div>

        <img
            id="videoFeed"
            src="{video_src}"
            style="
                max-width:96%;
                max-height:82vh;
                border:2px solid #444;
            "
        >

        <script>

        async function startMonitoring() {{

            const statusElement =
                document.getElementById('monitorStatus');

            try {{

                statusElement.innerText =
                    '監控狀態：啟動中...';

                const response = await fetch(
                    '/monitor/start',
                    {{
                        method: 'POST'
                    }}
                );

                if (!response.ok) {{
                    throw new Error(
                        'HTTP ' + response.status
                    );
                }}

                document.getElementById(
                    'videoFeed'
                ).src =
                    '/video_feed?t=' + Date.now();

                statusElement.innerText =
                    '監控狀態：啟動';

            }} catch (error) {{

                statusElement.innerText =
                    '監控狀態：啟動失敗';

                console.error(error);
            }}
        }}


        async function stopMonitoring() {{

            const statusElement =
                document.getElementById('monitorStatus');

            // 先切斷瀏覽器影像請求，讓串流可以立即結束。
            document.getElementById(
                'videoFeed'
            ).src = '';

            statusElement.innerText =
                '監控狀態：關閉中...';

            try {{

                const response = await fetch(
                    '/monitor/stop',
                    {{
                        method: 'POST'
                    }}
                );

                if (!response.ok) {{
                    throw new Error(
                        'HTTP ' + response.status
                    );
                }}

                statusElement.innerText =
                    '監控狀態：關閉';

            }} catch (error) {{

                statusElement.innerText =
                    '監控狀態：關閉失敗';

                console.error(error);
            }}
        }}

        </script>

    </body>

    </html>
    """


# =========================================================
# 38. 跌倒截圖
# =========================================================

@app.route("/captures/<path:filename>")
def serve_capture(filename):

    return send_from_directory(
        str(CAPTURE_DIR),
        filename
    )


# =========================================================
# 39. 監控控制 / Video Feed
# =========================================================

@app.route("/monitor/start", methods=["POST"])
def start_monitoring():

    global monitoring_enabled
    global system_start_time

    # 新的監控工作階段重新暖機，並清除上一輪狀態。
    reset_monitoring_state(
        "STARTING"
    )

    system_start_time = time.time()
    monitoring_enabled = True

    print()
    print("=" * 60)
    print("[監控] 啟動攝影機 + YOLO")
    print("[Flask] 持續運作")
    print("=" * 60)

    return {
        "status": "ok",
        "monitoring": True,
    }


@app.route("/monitor/stop", methods=["POST"])
def stop_monitoring():

    global monitoring_enabled

    monitoring_enabled = False

    print()
    print("=" * 60)
    print("[監控] 正在關閉攝影機 + YOLO")
    print("[Flask] 保持運作")
    print("=" * 60)

    # 如果串流正在使用 camera_lock，等待 generate_frames()
    # 離開迴圈並執行 camera.release()。
    with camera_lock:
        pass

    reset_monitoring_state(
        "MONITORING_OFF"
    )

    print("[監控] 攝影機已停止，Flask 仍在線")

    return {
        "status": "ok",
        "monitoring": False,
    }


@app.route("/monitor/status")
def monitor_status():

    return {
        "status": "ok",
        "monitoring": bool(
            monitoring_enabled
        ),
        "current_class": current_status,
    }


@app.route("/video_feed")
def video_feed():

    return Response(
        generate_frames(),
        mimetype=(
            "multipart/"
            "x-mixed-replace; "
            "boundary=frame"
        ),
    )

@app.route("/app_video")
def app_video():
    return """
    <!doctype html>
    <html>
    <head>
      <meta name="viewport"
            content="width=device-width,
                     initial-scale=1.0,
                     maximum-scale=1.0,
                     user-scalable=no">
      <style>
        html, body {
          margin: 0;
          padding: 0;
          width: 100%;
          height: 100%;
          overflow: hidden;
          background: #000;
        }

        .video-wrap {
          width: 100vw;
          height: 100vh;
          display: flex;
          align-items: center;
          justify-content: center;
          background: #000;
          overflow: hidden;
        }

        .video-wrap img {
          display: block;
          width: 100%;
          height: 100%;
          max-width: 100%;
          max-height: 100%;
          object-fit: contain;
          object-position: center center;
          margin: 0;
          padding: 0;
        }
      </style>
    </head>

    <body>
      <div class="video-wrap">
        <img src="/video_feed" alt="YOLO Live Monitor">
      </div>
    </body>
    </html>
    """


# =========================================================
# 40. Health
# =========================================================

@app.route("/health")
def health():

    return {

        "status":
            "ok",

        "model":
            "YOLO26 V7",

        "model_loaded":
            model is not None,

        "firebase":
            firestore_db is not None,

        "monitoring":
            bool(monitoring_enabled),

        "suspected_fall":
            suspected_fall,

        "alert_active":
            alert_active,

        "current_class":
            current_status,

        "current_confidence":
            current_confidence,

        "stage1":
            current_fall_count,

        "stage2":
            current_confirm_count,

        "fall_confidence":
            current_fall_confidence,

        "box_ratio":
            current_fall_ratio,

        "center_y_ratio":
            current_center_y_ratio,

        "raw_fall_confidence":
            current_raw_fall_confidence,

        "raw_box_ratio":
            current_raw_fall_ratio,

        "raw_center_y_ratio":
            current_raw_center_y_ratio,

        "raw_bottom_y_ratio":
            current_raw_bottom_y_ratio,

        "ground_center_required":
            GROUND_CENTER_Y_MIN,

        "ground_bottom_required":
            GROUND_BOTTOM_Y_MIN,

        "ground_ok":
            current_ground_ok,

        "candidate_ok":
            current_candidate_ok,

        "candidate_reason":
            current_reject_reason,

        "alert_clear":
            current_alert_clear_count,

        "alert_clear_required":
            ALERT_CLEAR_NONFALL_FRAMES,
    }


# =========================================================
# 41. 主程式
# =========================================================

if __name__ == "__main__":

    try:

        load_model()

        initialize_firebase()


        print()
        print("=" * 70)

        print(
            "CAMPUS PLAYGROUND SAFETY SYSTEM"
        )

        print(
            "YOLO26 V7 - LOWLIGHT VERSION"
        )

        print("=" * 70)


        print()
        print(
            "[Ground Zone]"
        )

        print(
            f"Center >= {GROUND_CENTER_Y_MIN:.2f} "
            f"OR Bottom >= {GROUND_BOTTOM_Y_MIN:.2f}"
        )

        print(
            f"[Box Ratio Debug Only] >= {FALL_HORIZONTAL_RATIO:.2f} "
            "(不再一票否決)"
        )


        print()
        print(
            "[Stage 1]"
        )

        print(
            f"{FALL_REQUIRED}/"
            f"{FALL_WINDOW_SIZE}"
        )


        print()
        print(
            "[Stage 2]"
        )

        print(
            f"{CONFIRM_REQUIRED}/"
            f"{CONFIRM_WINDOW_SIZE}"
        )

        print(
            f"{SUSPECT_CONFIRM_SECONDS} 秒"
        )


        print()
        print(
            "[解除條件]"
        )

        print(
            f"無 Falling + "
            f"Standing/Sit-Squat "
            f"{ALERT_CLEAR_NONFALL_FRAMES} 次"
        )


        print()
        print(
            "[FCM]"
        )

        print(
            "已設定裝置 Token"
            if FCM_DEVICE_TOKEN
            else "尚未設定 FCM_DEVICE_TOKEN"
        )


        print()
        print(
            "[LINE]"
        )

        print(
            "已設定 LINE Broadcast（發送給所有官方帳號好友）"
            if LINE_CHANNEL_ACCESS_TOKEN
            else "尚未設定 LINE_CHANNEL_ACCESS_TOKEN"
        )


        print()
        print(
            "[OpenAI]"
        )

        if OPENAI_AVAILABLE:
            print(
                f"主要模型：{OPENAI_MODEL}"
            )
            print(
                f"備援模型：{OPENAI_FALLBACK_MODEL}"
            )
        else:
            print(
                "OpenAI 未啟用："
                f"{globals().get('OPENAI_IMPORT_ERROR', '匯入失敗')}"
            )


        print()
        print(
            "[WEB]"
        )

        print(
            "http://127.0.0.1:5000"
        )

        print(
            PUBLIC_BASE_URL
        )


        print()
        print("=" * 70)
        print()


        app.run(

            host="0.0.0.0",

            port=5000,

            debug=False,

            threaded=True,

            use_reloader=False,
        )


    except FileNotFoundError as error:

        print(
            "[啟動失敗] "
            f"{error}"
        )


    except KeyboardInterrupt:

        print()
        print(
            "[系統已停止]"
        )


    except Exception as error:

        print(
            "[系統發生錯誤] "
            f"{error}"
        )
