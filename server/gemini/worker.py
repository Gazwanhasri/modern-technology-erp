"""Internal-only Gemini analysis worker for aggregate ERP report metrics.

The worker binds to loopback and is called only by the Dart API. It never logs
request bodies, model output, credentials, or financial values.
"""
from __future__ import annotations

import json
import logging
import os
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Literal

from google import genai
from google.genai import types
from pydantic import BaseModel, ConfigDict, Field, ValidationError

LOG = logging.getLogger("erp.gemini_worker")
MAX_BODY_BYTES = 16 * 1024
MAX_SAFE_INTEGER = 9_007_199_254_740_991
MODEL_ID = os.environ.get("GEMINI_MODEL", "gemini-helium")
_PROVIDER_SLOTS = threading.BoundedSemaphore(2)


class _StrictModel(BaseModel):
    model_config = ConfigDict(extra="forbid")


class MonthMetric(_StrictModel):
    year: int = Field(ge=2000, le=2200)
    month: int = Field(ge=1, le=12)
    salesMinor: int = Field(ge=0, le=MAX_SAFE_INTEGER)
    purchasesMinor: int = Field(ge=0, le=MAX_SAFE_INTEGER)


class ReportMetrics(_StrictModel):
    salesTotalMinor: int = Field(ge=0, le=MAX_SAFE_INTEGER)
    salesPaidMinor: int = Field(ge=0, le=MAX_SAFE_INTEGER)
    purchasesTotalMinor: int = Field(ge=0, le=MAX_SAFE_INTEGER)
    purchasesPaidMinor: int = Field(ge=0, le=MAX_SAFE_INTEGER)
    salesCount: int = Field(ge=0, le=MAX_SAFE_INTEGER)
    purchasesCount: int = Field(ge=0, le=MAX_SAFE_INTEGER)
    openInvoicesCount: int = Field(ge=0, le=MAX_SAFE_INTEGER)
    overdueCount: int = Field(ge=0, le=MAX_SAFE_INTEGER)
    monthly: list[MonthMetric] = Field(max_length=24)
    lowStockCount: int = Field(ge=0, le=MAX_SAFE_INTEGER)
    activeProjects: int = Field(ge=0, le=MAX_SAFE_INTEGER)
    openMaintenance: int = Field(ge=0, le=MAX_SAFE_INTEGER)


class ReportRequest(_StrictModel):
    range: Literal["all", "today", "thisWeek", "thisMonth", "lastMonth", "thisYear"]
    metrics: ReportMetrics


class Insight(_StrictModel):
    title: str = Field(min_length=1, max_length=60)
    evidence: str = Field(min_length=1, max_length=160)
    recommendation: str = Field(min_length=1, max_length=180)
    priority: Literal["low", "medium", "high"]


class ReportAnalysis(_StrictModel):
    summary: str = Field(min_length=1, max_length=320)
    insights: list[Insight] = Field(max_length=4)


class DiagnosticIssue(_StrictModel):
    component: Literal["database", "secure_storage", "api_key", "server_config", "server_connection"]
    code: Literal[
        "local_db_unavailable", "secure_storage_unavailable", "api_key_missing",
        "server_config_unsaved", "server_url_invalid", "server_unreachable", "server_http_error",
    ]
    severity: Literal["warning", "error"]
    httpStatus: int = Field(default=None, ge=400, le=599)  # type: ignore[assignment]


class DiagnosticsRequest(_StrictModel):
    issues: list[DiagnosticIssue] = Field(min_length=1, max_length=8)


class DiagnosticAction(_StrictModel):
    step: str = Field(min_length=1, max_length=180)
    priority: Literal["low", "medium", "high"]


class DiagnosticsAnalysis(_StrictModel):
    summary: str = Field(min_length=1, max_length=360)
    actions: list[DiagnosticAction] = Field(min_length=1, max_length=4)


class WorkerConfigurationError(Exception):
    """Raised when a Google API key is not configured on the server."""


class WorkerProviderError(Exception):
    """Raised when Gemini cannot produce a validated analysis."""


def analyze_report(
    payload: dict[str, object],
    *,
    client: object | None = None,
    model: str | None = None,
) -> dict[str, object]:
    """Validate and analyze aggregate metrics; accepts no party or invoice data."""
    report = ReportRequest.model_validate(payload)
    if client is None:
        api_key = os.environ.get("GOOGLE_API_KEY", "").strip()
        if not api_key:
            raise WorkerConfigurationError("Gemini API key is not configured")
        client = genai.Client(enterprise=True, api_key=api_key)

    report_json = json.dumps(
        report.model_dump(mode="json"), ensure_ascii=False, separators=(",", ":")
    )
    system_instruction = (
        "أنت محلل تقارير ERP باللغة العربية. حلل المؤشرات الرقمية المجمعة فقط. "
        "المبالغ أعداد صحيحة بأصغر وحدة نقدية غير محددة؛ لا تخترع رمز عملة أو "
        "تحول الوحدات. لا تستنتج أسماء أو أسبابًا غير موجودة. اربط كل ملاحظة "
        "بدليل من الأرقام المقدمة، واذكر بوضوح عند غياب بيانات مقارنة كافية. "
        "قدم ملخصًا موجزًا حتى 320 حرفًا، وبحد أقصى أربع ملاحظات عملية، "
        "دون تقديم نصيحة ضريبية أو قانونية أو ادعاء أن النتائج مدققة."
    )
    try:
        response = client.models.generate_content(  # type: ignore[attr-defined]
            model=model or MODEL_ID,
            contents=f"بيانات التقرير المجمعة (JSON):\n{report_json}",
            config=types.GenerateContentConfig(
                system_instruction=system_instruction,
                response_mime_type="application/json",
                response_schema=ReportAnalysis,
                max_output_tokens=1024,
                temperature=0.2,
            ),
        )
        parsed = getattr(response, "parsed", None)
        if isinstance(parsed, ReportAnalysis):
            analysis = parsed
        else:
            text = getattr(response, "text", None)
            if not isinstance(text, str) or not text.strip():
                raise WorkerProviderError("Gemini returned no structured content")
            analysis = ReportAnalysis.model_validate_json(text)
        return analysis.model_dump(mode="json")
    except (ValidationError, WorkerProviderError):
        raise
    except Exception as exc:  # Do not expose provider details or request content.
        raise WorkerProviderError(type(exc).__name__) from None


def analyze_diagnostics(
    payload: dict[str, object],
    *,
    client: object | None = None,
    model: str | None = None,
) -> dict[str, object]:
    """Analyze only allowlisted diagnostic identifiers and HTTP status codes."""
    diagnostics = DiagnosticsRequest.model_validate(payload)
    if client is None:
        api_key = os.environ.get("GOOGLE_API_KEY", "").strip()
        if not api_key:
            raise WorkerConfigurationError("Gemini API key is not configured")
        client = genai.Client(enterprise=True, api_key=api_key)
    diagnostic_json = json.dumps(
        diagnostics.model_dump(mode="json", exclude_none=True),
        ensure_ascii=False, separators=(",", ":"),
    )
    system_instruction = (
        "أنت مساعد تشخيص تقني باللغة العربية. استدل فقط من المعرّفات الثابتة وحالة HTTP المقدمة؛ "
        "وضح أن الاستنتاج غير مؤكد عندما لا تكفي المعطيات. اقترح خطوات آمنة غير مدمرة فقط. "
        "لا تطلب أو تكرر أي أسرار أو بيانات عميل أو مالية، ولا تنفذ إصلاحات تلقائية. "
        "أعد ملخصًا من 1 إلى 360 حرفًا و1 إلى 4 خطوات عملية، مع أولوية لكل خطوة."
    )
    try:
        response = client.models.generate_content(  # type: ignore[attr-defined]
            model=model or MODEL_ID,
            contents=f"معرّفات التشخيص الثابتة (JSON):\n{diagnostic_json}",
            config=types.GenerateContentConfig(
                system_instruction=system_instruction,
                response_mime_type="application/json",
                response_schema=DiagnosticsAnalysis,
                max_output_tokens=1024,
                temperature=0.2,
            ),
        )
        parsed = getattr(response, "parsed", None)
        if isinstance(parsed, DiagnosticsAnalysis):
            analysis = parsed
        else:
            text = getattr(response, "text", None)
            if not isinstance(text, str) or not text.strip():
                raise WorkerProviderError("Gemini returned no structured content")
            analysis = DiagnosticsAnalysis.model_validate_json(text)
        return analysis.model_dump(mode="json")
    except (ValidationError, WorkerProviderError):
        raise
    except Exception as exc:
        raise WorkerProviderError(type(exc).__name__) from None


def _send_json(handler: BaseHTTPRequestHandler, status: int, body: dict[str, object]) -> None:
    raw = json.dumps(body, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    handler.send_response(status)
    handler.send_header("Content-Type", "application/json; charset=utf-8")
    handler.send_header("Content-Length", str(len(raw)))
    handler.send_header("Cache-Control", "no-store")
    handler.end_headers()
    handler.wfile.write(raw)


class WorkerHandler(BaseHTTPRequestHandler):
    server_version = "ERP-Gemini-Worker"

    def do_GET(self) -> None:  # noqa: N802 - stdlib handler API
        if self.path == "/health":
            _send_json(self, 200, {"status": "ok"})
        else:
            _send_json(self, 404, {"error": "not_found"})

    def do_POST(self) -> None:  # noqa: N802 - stdlib handler API
        route_config = {
            "/analyze": (ReportRequest, analyze_report, "invalid_report_metrics"),
            "/analyze-diagnostics": (DiagnosticsRequest, analyze_diagnostics, "invalid_diagnostics"),
        }.get(self.path)
        if route_config is None:
            _send_json(self, 404, {"error": "not_found"})
            return
        request_model, analyzer, invalid_error = route_config
        try:
            length = int(self.headers.get("Content-Length", "-1"))
        except ValueError:
            _send_json(self, 400, {"error": "invalid_content_length"})
            return
        if length < 0:
            _send_json(self, 411, {"error": "content_length_required"})
            return
        if length > MAX_BODY_BYTES:
            _send_json(self, 413, {"error": "payload_too_large"})
            return
        try:
            body = json.loads(self.rfile.read(length).decode("utf-8"))
            if not isinstance(body, dict):
                raise ValueError("JSON object required")
            payload = request_model.model_validate(body).model_dump(mode="json", exclude_none=True)
        except (UnicodeDecodeError, json.JSONDecodeError, ValueError, ValidationError):
            _send_json(self, 400, {"error": invalid_error})
            return
        if not _PROVIDER_SLOTS.acquire(blocking=False):
            _send_json(self, 429, {"error": "analysis_busy"})
            return
        try:
            result = analyzer(payload)
            _send_json(self, 200, result)
        except WorkerConfigurationError:
            _send_json(self, 503, {"error": "gemini_not_configured"})
        except WorkerProviderError as exc:
            LOG.warning("Gemini analysis failed (%s)", str(exc))
            _send_json(self, 502, {"error": "gemini_unavailable"})
        finally:
            _PROVIDER_SLOTS.release()

    def log_message(self, fmt: str, *args: object) -> None:
        # Request paths/status are safe; never log headers or body values.
        LOG.info("%s - %s", self.address_string(), fmt % args)


def main() -> None:
    logging.basicConfig(level=os.environ.get("LOG_LEVEL", "WARNING"))
    port = int(os.environ.get("GEMINI_WORKER_PORT", "8765"))
    server = ThreadingHTTPServer(("127.0.0.1", port), WorkerHandler)
    LOG.info("Gemini worker listening on loopback port %d", port)
    server.serve_forever()


if __name__ == "__main__":
    main()
