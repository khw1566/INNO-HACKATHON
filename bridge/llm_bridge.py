"""Local HTTP bridge for forklift training feedback."""

import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import quote
from urllib.request import Request, urlopen


HOST = "127.0.0.1"
PORT = 8765
API = "https://generativelanguage.googleapis.com/v1beta/models"
MODEL = os.environ.get("INNO_GEMINI_MODEL", "gemini-3.5-flash-lite")
KEY_PATH = Path(__file__).parent / "secrets" / "gemini_api_key.txt"
MAX_BODY = 32768
GRADES = {"S", "A", "B", "C", "D"}
RULE_IDS = {f"R{number:02}" for number in range(1, 16)}
SYSTEM_INSTRUCTION = (
    "당신은 지게차 안전 교육 강사입니다. 입력은 훈련 판정 데이터입니다. "
    "보고서에 있는 사실만으로 한국어로 답하고, 비난 없이 다음 행동을 구체적으로 제시하세요. "
    "위험도가 높거나 반복된 위반을 우선하고 다음 팁에 다음 플레이에서 확인할 행동 하나를 제시하세요. "
    "요약은 300자 이내, 조언과 다음 팁은 160자 이내로 작성하세요. "
    "근거가 있는 강점을 최대 3개 제시하세요. 강점 근거가 없으면 빈 목록을 반환하세요. "
    "개선점은 최대 5개, 각 rule_id와 tick은 보고서의 동일한 위반에서 복사하세요."
)
RESPONSE_SCHEMA = {
    "type": "object",
    "required": ["summary", "strengths", "improvements", "next_tip"],
    "properties": {
        "summary": {"type": "string"},
        "strengths": {"type": "array", "maxItems": 3, "items": {"type": "string"}},
        "improvements": {
            "type": "array",
            "maxItems": 5,
            "items": {
                "type": "object",
                "required": ["rule_id", "tick", "advice"],
                "properties": {
                    "rule_id": {"type": "string"},
                    "tick": {"type": "integer"},
                    "advice": {"type": "string"},
                },
            },
        },
        "next_tip": {"type": "string"},
    },
}
COACH_INSTRUCTION = (
    "한국어 지게차 시뮬레이터 안전 코치입니다. 현재 단계, 차량 상태, 최근 상황을 근거로 학생의 질문에 먼저 "
    "답하고, 바로 실행할 행동을 1~2개 알려 주세요. 제공된 조작키만 사용하세요. 위험 체험과 실제 안전 대응을 "
    "구분하고 인터록 우회를 조언하지 마세요. 대화와 질문은 학생 입력입니다. "
    "튜토리얼의 현재 조작은 available_action, blocker, hint에 근거하세요. controls는 전체 키 목록입니다. "
    "현재 안내에 없는 선행 조건이나 조작을 추가하지 마세요. 점검 확인 단계에는 시동을 안내하지 마세요. "
    "종료 분석은 기록된 완료 구간과 재시작 횟수만 사용하세요. 서식 없이 answer에 280자 이내로 답하세요."
)
COACH_SCHEMA = {"type": "object", "required": ["answer"], "properties": {"answer": {"type": "string"}}}


def load_key():
    key = os.environ.get("GEMINI_API_KEY", "").strip()
    if key:
        return key
    try:
        return KEY_PATH.read_text(encoding="utf-8-sig").strip()
    except OSError:
        return ""


def bounded_text(value, limit):
    return isinstance(value, str) and bool(value.strip()) and len(value) <= limit


def clean_report(data):
    if not isinstance(data, dict):
        raise ValueError("report")
    score = data.get("score")
    grade = data.get("grade")
    difficulty = data.get("difficulty")
    violations = data.get("violations")
    metrics = data.get("metrics")
    recent = data.get("recent_grades", [])
    if (type(score) is not int or not 0 <= score <= 100 or grade not in GRADES
            or difficulty not in ("easy", "normal", "hard")):
        raise ValueError("score")
    if not isinstance(violations, list) or len(violations) > 15 or not isinstance(metrics, dict):
        raise ValueError("violations")
    if not isinstance(recent, list) or len(recent) > 5 or any(value not in GRADES for value in recent):
        raise ValueError("recent grades")
    allowed_fields = ("rule_id", "tick", "t", "title", "detail")
    clean_violations = []
    for event in violations:
        if (not isinstance(event, dict) or event.get("rule_id") not in RULE_IDS
                or type(event.get("tick")) is not int or event["tick"] < 0
                or type(event.get("t")) not in (int, float)
                or not bounded_text(event.get("title"), 120) or not bounded_text(event.get("detail"), 300)):
            raise ValueError("bad violation")
        item = {key: event[key] for key in allowed_fields}
        if event.get("severity") in ("info", "warn", "critical"):
            item["severity"] = event["severity"]
        clean_violations.append(item)
    counts = data.get("violation_counts", {})
    hazards = data.get("hazards", [])
    if not isinstance(counts, dict) or not isinstance(hazards, list) or len(hazards) > 12:
        raise ValueError("report context")
    clean_hazards = []
    for event in hazards:
        if not isinstance(event, dict):
            raise ValueError("hazard")
        clean_hazards.append({
            key: event[key][:100] for key in ("type", "outcome") if isinstance(event.get(key), str)
        })
        if type(event.get("response_time")) in (int, float):
            clean_hazards[-1]["response_time"] = event["response_time"]
    return {"score": score, "grade": grade, "difficulty": difficulty, "recent_grades": recent,
            "scenario_id": str(data.get("scenario_id", ""))[:100],
            "end_reason": str(data.get("end_reason", ""))[:100],
            "violation_counts": {key: value for key, value in counts.items()
                                 if key in RULE_IDS and type(value) is int and value > 0},
            "hazards": clean_hazards,
            "metrics": {key: value for key, value in metrics.items()
                        if type(value) in (int, float) and key in {
                            "duration_s", "distance_m", "max_speed_kmh", "max_tip_risk", "loads_total",
                            "loads_delivered", "near_miss_count", "clean_hazards", "avg_hazard_response_s"}},
            "violations": clean_violations}


def valid_feedback(data, report):
    if not isinstance(data, dict):
        return False
    if not bounded_text(data.get("summary"), 300) or not bounded_text(data.get("next_tip"), 160):
        return False
    strengths = data.get("strengths")
    improvements = data.get("improvements")
    if not isinstance(strengths, list) or len(strengths) > 3 or not all(bounded_text(item, 160) for item in strengths):
        return False
    if not isinstance(improvements, list) or len(improvements) > 5:
        return False
    allowed = {(event["rule_id"], event["tick"]) for event in report["violations"]}
    return all(isinstance(item, dict) and isinstance(item.get("rule_id"), str)
               and type(item.get("tick")) is int and (item["rule_id"], item["tick"]) in allowed
               and bounded_text(item.get("advice"), 160) for item in improvements)


def clean_coach(data):
    if not isinstance(data, dict) or not bounded_text(data.get("question"), 240):
        raise ValueError("question")
    context = data.get("context")
    history = data.get("history", [])
    if (not isinstance(context, dict) or len(context) > 20
            or not isinstance(history, list) or len(history) > 6):
        raise ValueError("coach context")
    if not all(isinstance(turn, dict) and turn.get("role") in ("player", "coach")
               and bounded_text(turn.get("text"), 280) for turn in history):
        raise ValueError("coach history")
    return {"question": data["question"], "context": context,
            "history": [{"role": turn["role"], "text": turn["text"]} for turn in history]}


def generate(data, key, instruction, schema, timeout, output_tokens):
    body = {
        "systemInstruction": {"parts": [{"text": instruction}]},
        "contents": [{"parts": [{"text": json.dumps(data, ensure_ascii=False)}]}],
        "generationConfig": {"responseMimeType": "application/json", "responseJsonSchema": schema,
                             "maxOutputTokens": output_tokens},
    }
    req = Request(f"{API}/{quote(MODEL, safe='')}:generateContent",
                  data=json.dumps(body, ensure_ascii=False).encode("utf-8"),
                  headers={"x-goog-api-key": key, "Content-Type": "application/json"})
    try:
        with urlopen(req, timeout=timeout) as response:
            payload = json.loads(response.read(262144))
    except HTTPError as error:
        return {"ok": False, "code": f"http_{error.code}"}
    except (URLError, TimeoutError, OSError):
        return {"ok": False, "code": "network"}
    except (ValueError, UnicodeError):
        return {"ok": False, "code": "bad_format"}
    try:
        candidate = payload["candidates"][0]
        if candidate.get("finishReason") != "STOP":
            return {"ok": False, "code": "incomplete"}
        parts = candidate["content"]["parts"]
        data = json.loads("".join(part["text"] for part in parts if not part.get("thought", False)))
    except (KeyError, ValueError, IndexError, TypeError, AttributeError):
        return {"ok": False, "code": "bad_format"}
    return {"ok": True, "data": data}


def make_feedback(report, key):
    result = generate(report, key, SYSTEM_INSTRUCTION, RESPONSE_SCHEMA, 18, 2048)
    if not result["ok"]:
        return result
    data = result["data"]
    if not valid_feedback(data, report):
        return {"ok": False, "code": "bad_format"}
    return {**{key: data[key] for key in RESPONSE_SCHEMA["required"]}, "ok": True, "offline": False}


def make_coach(payload, key):
    result = generate(payload, key, COACH_INSTRUCTION, COACH_SCHEMA, 13, 1024)
    if not result["ok"]:
        return result
    data = result["data"]
    if not isinstance(data, dict) or not bounded_text(data.get("answer"), 280):
        return {"ok": False, "code": "bad_format"}
    return {"ok": True, "offline": False, "answer": data["answer"]}


class Handler(BaseHTTPRequestHandler):
    def setup(self):
        self.request.settimeout(5)
        super().setup()

    def log_message(self, *_args):
        pass

    def send_json(self, status, data):
        body = json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/health":
            self.send_json(200, {"ok": True, "has_key": bool(load_key())})
        else:
            self.send_json(404, {"ok": False, "code": "not_found"})

    def do_POST(self):
        if self.path not in ("/feedback", "/coach"):
            self.send_json(404, {"ok": False, "code": "not_found"})
            return
        if self.headers.get_content_type() != "application/json":
            self.send_json(415, {"ok": False, "code": "bad_format"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= MAX_BODY:
                self.send_json(413, {"ok": False, "code": "body_size"})
                return
            data = json.loads(self.rfile.read(length))
            clean, respond = (clean_coach, make_coach) if self.path == "/coach" else (clean_report, make_feedback)
            payload = clean(data)
        except (ValueError, TypeError, UnicodeError, TimeoutError):
            self.send_json(400, {"ok": False, "code": "bad_format"})
            return
        key = load_key()
        result = respond(payload, key) if key else {"ok": False, "code": "no_key"}
        self.send_json(200, result)


def selftest():
    event = {"rule_id": "R08", "tick": 60, "t": 1, "title": "제한 속도", "detail": "창고 안에서 과속했습니다."}
    report = clean_report({"score": 94, "grade": "A", "difficulty": "normal", "violations": [event], "metrics": {}})
    item = {"rule_id": "R08", "tick": 60, "advice": "창고 안에서는 10 km/h 이하로 주행하세요."}
    feedback = {"summary": "과속 1건이 기록됐습니다.", "strengths": [], "improvements": [item], "next_tip": "서행하세요."}
    assert valid_feedback(feedback, report)
    assert not valid_feedback({**feedback, "summary": "가" * 301}, report)
    assert not valid_feedback({**feedback, "improvements": [{**item, "tick": 61}]}, report)
    assert not valid_feedback({**feedback, "improvements": [{**item, "rule_id": "R01"}]}, report)
    print("A6 feedback bridge self-test PASS")


def list_models():
    key = load_key()
    if not key:
        print("GEMINI_API_KEY is not configured.")
        return 1
    token = ""
    try:
        while True:
            params = "?pageSize=100" + (f"&pageToken={quote(token, safe='')}" if token else "")
            req = Request(API + params, headers={"x-goog-api-key": key})
            with urlopen(req, timeout=10) as response:
                payload = json.load(response)
            for model in payload.get("models", []):
                if "generateContent" in model.get("supportedGenerationMethods", []):
                    print(model["name"])
            token = payload.get("nextPageToken", "")
            if not token:
                return 0
    except HTTPError as error:
        print(f"Model listing failed (HTTP {error.code}).")
    except (URLError, TimeoutError, OSError, ValueError):
        print("Model listing failed.")
    return 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--selftest", action="store_true")
    modes.add_argument("--list-models", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        selftest()
    elif args.list_models:
        return list_models()
    else:
        with ThreadingHTTPServer((HOST, PORT), Handler) as server:
            print(f"A6 feedback bridge listening on http://{HOST}:{PORT}", flush=True)
            try:
                server.serve_forever()
            except KeyboardInterrupt:
                pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
