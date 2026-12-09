"""mitmproxy addon: 全フローを JSONL で記録する。

使い方: mitmdump -s tools/mitm_jsonl.py --set jsonl_path=capture.jsonl
ぷにぷに以外のホストも含めて記録する（フィルタは後段の解析で行う）。
リクエスト/レスポンスのボディはサイズ上限つきで base64 保持する。
"""

import base64
import json
import time

from mitmproxy import ctx, http

MAX_BODY = 256 * 1024  # 256KB まで保持、それ以上は切り詰めフラグのみ


class JsonlLogger:
    def load(self, loader):
        loader.add_option("jsonl_path", str, "capture.jsonl", "JSONL output path")

    def _write(self, record):
        with open(ctx.options.jsonl_path, "a", encoding="utf-8") as f:
            f.write(json.dumps(record, ensure_ascii=False) + "\n")

    def _body(self, msg):
        raw = msg.raw_content or b""
        truncated = len(raw) > MAX_BODY
        return {
            "len": len(raw),
            "truncated": truncated,
            "b64": base64.b64encode(raw[:MAX_BODY]).decode("ascii"),
            "content_type": msg.headers.get("content-type", ""),
        }

    def response(self, flow: http.HTTPFlow):
        rec = {
            "ts": time.time(),
            "method": flow.request.method,
            "scheme": flow.request.scheme,
            "host": flow.request.host,
            "port": flow.request.port,
            "path": flow.request.path,
            "url": flow.request.pretty_url,
            "req_headers": dict(flow.request.headers),
            "req_body": self._body(flow.request),
        }
        if flow.response is not None:
            rec["status"] = flow.response.status_code
            rec["resp_headers"] = dict(flow.response.headers)
            rec["resp_body"] = self._body(flow.response)
        if flow.error is not None:
            rec["error"] = str(flow.error)
        self._write(rec)

    def error(self, flow: http.HTTPFlow):
        self._write({
            "ts": time.time(),
            "method": flow.request.method,
            "host": flow.request.host,
            "path": flow.request.path,
            "url": flow.request.pretty_url,
            "error": str(flow.error) if flow.error else "unknown",
        })


addons = [JsonlLogger()]
