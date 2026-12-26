import json
import os
import unittest
from types import SimpleNamespace
from unittest.mock import patch

from worker import (
    DiagnosticsAnalysis,
    DiagnosticsRequest,
    ReportAnalysis,
    ReportRequest,
    WorkerConfigurationError,
    analyze_report,
    analyze_diagnostics,
)


VALID_REPORT = {
    "range": "thisMonth",
    "metrics": {
        "salesTotalMinor": 500000,
        "salesPaidMinor": 300000,
        "purchasesTotalMinor": 200000,
        "purchasesPaidMinor": 150000,
        "salesCount": 5,
        "purchasesCount": 2,
        "openInvoicesCount": 3,
        "overdueCount": 1,
        "monthly": [
            {"year": 2026, "month": 12, "salesMinor": 500000, "purchasesMinor": 200000}
        ],
        "lowStockCount": 2,
        "activeProjects": 1,
        "openMaintenance": 0,
    },
}


class FakeModels:
    def __init__(self, response):
        self.response = response
        self.request = None

    def generate_content(self, **kwargs):
        self.request = kwargs
        return self.response


class GeminiWorkerTests(unittest.TestCase):
    def test_generates_structured_arabic_diagnostic_analysis(self):
        payload = {"issues": [{"component": "server_connection", "code": "server_http_error",
                               "severity": "error", "httpStatus": 503}]}
        analysis = DiagnosticsAnalysis(summary="تعذر الاتصال بالخادم؛ السبب غير مؤكد.", actions=[
            {"step": "تحقق من حالة الخدمة وسجلاتها دون مشاركة أسرار.", "priority": "high"}
        ])
        models = FakeModels(SimpleNamespace(parsed=analysis, text=analysis.model_dump_json()))
        output = analyze_diagnostics(payload, client=SimpleNamespace(models=models))
        self.assertEqual(output["summary"], analysis.summary)
        self.assertEqual(len(output["actions"]), 1)
        self.assertEqual(models.request["model"], "gemini-helium")
        self.assertEqual(models.request["config"].response_mime_type, "application/json")
        self.assertIs(models.request["config"].response_schema, DiagnosticsAnalysis)
        self.assertIn("غير مؤكد", models.request["config"].system_instruction)
        self.assertIn("إصلاحات تلقائية", models.request["config"].system_instruction)
        self.assertIn('"httpStatus":503', models.request["contents"])

    def test_diagnostics_reject_unknown_free_text_and_invalid_identifiers(self):
        valid = {"issues": [{"component": "database", "code": "local_db_unavailable", "severity": "warning"}]}
        for mutation in (
            lambda item: item.update({"rawError": "secret"}),
            lambda item: item.update({"url": "https://private.example"}),
            lambda item: item.update({"secret": "credential"}),
            lambda item: item.update({"component": "other"}),
        ):
            payload = json.loads(json.dumps(valid))
            mutation(payload["issues"][0])
            with self.assertRaises(ValueError):
                DiagnosticsRequest.model_validate(payload)
        with self.assertRaises(ValueError):
            DiagnosticsRequest.model_validate({"issues": []})
        with self.assertRaises(ValueError):
            DiagnosticsRequest.model_validate({"issues": valid["issues"], "extra": "text"})

    def test_rejects_personal_or_unrecognized_fields(self):
        payload = json.loads(json.dumps(VALID_REPORT))
        payload["metrics"]["customerName"] = "يجب ألا يُرسل"
        with self.assertRaises(ValueError):
            ReportRequest.model_validate(payload)

    def test_rejects_invalid_range_and_unbounded_months(self):
        payload = json.loads(json.dumps(VALID_REPORT))
        payload["range"] = "custom"
        with self.assertRaises(ValueError):
            ReportRequest.model_validate(payload)
        payload = json.loads(json.dumps(VALID_REPORT))
        payload["metrics"]["monthly"] = [
            {"year": 2026, "month": 1, "salesMinor": 0, "purchasesMinor": 0}
        ] * 25
        with self.assertRaises(ValueError):
            ReportRequest.model_validate(payload)

    def test_generates_structured_arabic_analysis_from_aggregates_only(self):
        result = ReportAnalysis(
            summary="المبيعات أعلى من المشتريات في الفترة.",
            insights=[
                {
                    "title": "متابعة التحصيل",
                    "evidence": "المستحقات أعلى من المقبوضات وفق المؤشرات.",
                    "recommendation": "راجع الفواتير المفتوحة والمتأخرة.",
                    "priority": "medium",
                }
            ],
        )
        models = FakeModels(SimpleNamespace(parsed=result, text=result.model_dump_json()))
        client = SimpleNamespace(models=models)
        output = analyze_report(VALID_REPORT, client=client)

        self.assertEqual(output["summary"], "المبيعات أعلى من المشتريات في الفترة.")
        self.assertEqual(len(output["insights"]), 1)
        request_text = models.request["contents"]
        self.assertIn('"salesTotalMinor":500000', request_text)
        self.assertNotIn("partyName", request_text)
        self.assertEqual(models.request["model"], "gemini-helium")
        self.assertEqual(
            models.request["config"].response_mime_type,
            "application/json",
        )
        self.assertIs(models.request["config"].response_schema, ReportAnalysis)

    def test_requires_server_credential_when_no_client_injected(self):
        with patch.dict(os.environ, {"GOOGLE_API_KEY": ""}):
            with self.assertRaises(WorkerConfigurationError):
                analyze_report(VALID_REPORT)

    def test_rejects_malformed_model_output(self):
        models = FakeModels(SimpleNamespace(parsed=None, text="not-json"))
        with self.assertRaises(ValueError):
            analyze_report(VALID_REPORT, client=SimpleNamespace(models=models))


if __name__ == "__main__":
    unittest.main()
