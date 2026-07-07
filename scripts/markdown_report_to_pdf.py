from __future__ import annotations

import argparse
import html
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path


def find_chrome() -> str | None:
    env_path = os.environ.get("CHROME_PATH")
    if env_path and Path(env_path).exists():
        return env_path

    names = ["chrome", "chrome.exe", "msedge", "msedge.exe"]
    for name in names:
        found = shutil.which(name)
        if found:
            return found

    candidates = [
        Path(os.environ.get("PROGRAMFILES", "")) / "Google/Chrome/Application/chrome.exe",
        Path(os.environ.get("PROGRAMFILES(X86)", "")) / "Google/Chrome/Application/chrome.exe",
        Path(os.environ.get("LOCALAPPDATA", "")) / "Google/Chrome/Application/chrome.exe",
        Path(os.environ.get("PROGRAMFILES", "")) / "Microsoft/Edge/Application/msedge.exe",
        Path(os.environ.get("PROGRAMFILES(X86)", "")) / "Microsoft/Edge/Application/msedge.exe",
        Path(os.environ.get("LOCALAPPDATA", "")) / "Microsoft/Edge/Application/msedge.exe",
    ]
    for candidate in candidates:
        if candidate.exists():
            return str(candidate)
    return None


def inline_markdown(text: str) -> str:
    escaped = html.escape(text)
    escaped = re.sub(r"`([^`]+)`", r"<code>\1</code>", escaped)
    escaped = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", escaped)
    escaped = re.sub(r"\[([^\]]+)\]\((https?://[^)\s]+)\)", r'<a href="\2">\1</a>', escaped)
    return escaped


def split_table_row(line: str) -> list[str]:
    stripped = line.strip().strip("|")
    return [cell.strip() for cell in stripped.split("|")]


def is_table_separator(line: str) -> bool:
    stripped = line.strip()
    if not stripped.startswith("|") or not stripped.endswith("|"):
        return False
    cells = split_table_row(stripped)
    return bool(cells) and all(re.fullmatch(r":?-{3,}:?", cell.strip()) for cell in cells)


def render_table(lines: list[str], start: int) -> tuple[str, int]:
    headers = split_table_row(lines[start])
    rows: list[list[str]] = []
    idx = start + 2
    while idx < len(lines):
        line = lines[idx]
        if not line.strip().startswith("|") or not line.strip().endswith("|"):
            break
        rows.append(split_table_row(line))
        idx += 1

    out = ["<table>", "<thead><tr>"]
    for header in headers:
        out.append(f"<th>{inline_markdown(header)}</th>")
    out.append("</tr></thead>")
    if rows:
        out.append("<tbody>")
        for row in rows:
            out.append("<tr>")
            for cell in row:
                out.append(f"<td>{inline_markdown(cell)}</td>")
            out.append("</tr>")
        out.append("</tbody>")
    out.append("</table>")
    return "\n".join(out), idx


def render_markdown(md: str) -> str:
    lines = md.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    html_parts: list[str] = []
    paragraph: list[str] = []
    in_code = False
    code_lines: list[str] = []
    list_type: str | None = None

    def flush_paragraph() -> None:
        nonlocal paragraph
        if paragraph:
            text = " ".join(part.strip() for part in paragraph if part.strip())
            if text:
                html_parts.append(f"<p>{inline_markdown(text)}</p>")
            paragraph = []

    def close_list() -> None:
        nonlocal list_type
        if list_type:
            html_parts.append(f"</{list_type}>")
            list_type = None

    idx = 0
    while idx < len(lines):
        line = lines[idx]
        stripped = line.strip()

        if stripped.startswith("```"):
            if in_code:
                html_parts.append("<pre><code>" + html.escape("\n".join(code_lines)) + "</code></pre>")
                code_lines = []
                in_code = False
            else:
                flush_paragraph()
                close_list()
                in_code = True
            idx += 1
            continue

        if in_code:
            code_lines.append(line)
            idx += 1
            continue

        if not stripped:
            flush_paragraph()
            close_list()
            idx += 1
            continue

        if idx + 1 < len(lines) and stripped.startswith("|") and is_table_separator(lines[idx + 1]):
            flush_paragraph()
            close_list()
            table_html, idx = render_table(lines, idx)
            html_parts.append(table_html)
            continue

        heading = re.match(r"^(#{1,6})\s+(.+)$", stripped)
        if heading:
            flush_paragraph()
            close_list()
            level = min(len(heading.group(1)), 4)
            html_parts.append(f"<h{level}>{inline_markdown(heading.group(2))}</h{level}>")
            idx += 1
            continue

        if stripped.startswith(">"):
            flush_paragraph()
            close_list()
            html_parts.append(f"<blockquote>{inline_markdown(stripped.lstrip('>').strip())}</blockquote>")
            idx += 1
            continue

        bullet = re.match(r"^[-*+]\s+(.+)$", stripped)
        number = re.match(r"^\d+[.)]\s+(.+)$", stripped)
        if bullet or number:
            flush_paragraph()
            desired = "ul" if bullet else "ol"
            if list_type != desired:
                close_list()
                html_parts.append(f"<{desired}>")
                list_type = desired
            item = (bullet or number).group(1)
            html_parts.append(f"<li>{inline_markdown(item)}</li>")
            idx += 1
            continue

        close_list()
        paragraph.append(line)
        idx += 1

    if in_code:
        html_parts.append("<pre><code>" + html.escape("\n".join(code_lines)) + "</code></pre>")
    flush_paragraph()
    close_list()
    return "\n".join(html_parts)


def build_html(markdown_text: str, title: str) -> str:
    body = render_markdown(markdown_text)
    return f"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<title>{html.escape(title)}</title>
<style>
@page {{
  size: Letter;
  margin: 0.65in 0.58in;
}}
body {{
  color: #111827;
  font-family: "Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", Arial, sans-serif;
  font-size: 12px;
  line-height: 1.48;
}}
h1, h2, h3, h4 {{
  color: #0f172a;
  break-after: avoid;
  margin: 1.0em 0 0.45em;
}}
h1 {{
  border-bottom: 1px solid #cbd5e1;
  font-size: 22px;
  padding-bottom: 8px;
}}
h2 {{ font-size: 17px; }}
h3 {{ font-size: 14px; }}
h4 {{ font-size: 12.5px; }}
p {{ margin: 0.42em 0; }}
a {{ color: #1d4ed8; text-decoration: none; }}
code {{
  background: #f1f5f9;
  border-radius: 3px;
  color: #0f172a;
  font-family: Consolas, "Microsoft YaHei", monospace;
  font-size: 0.92em;
  padding: 1px 4px;
}}
pre {{
  background: #f8fafc;
  border: 1px solid #e2e8f0;
  border-radius: 6px;
  overflow-wrap: anywhere;
  padding: 10px;
  white-space: pre-wrap;
}}
pre code {{
  background: transparent;
  padding: 0;
}}
blockquote {{
  border-left: 3px solid #94a3b8;
  color: #334155;
  margin: 0.8em 0;
  padding-left: 10px;
}}
table {{
  border-collapse: collapse;
  font-size: 10.5px;
  margin: 0.75em 0;
  page-break-inside: auto;
  width: 100%;
}}
tr {{ break-inside: avoid; }}
th, td {{
  border: 1px solid #cbd5e1;
  padding: 4px 5px;
  text-align: left;
  vertical-align: top;
  word-break: break-word;
}}
th {{
  background: #f1f5f9;
  font-weight: 700;
}}
ul, ol {{ margin: 0.4em 0 0.7em 1.35em; padding: 0; }}
li {{ margin: 0.22em 0; }}
</style>
</head>
<body>
{body}
</body>
</html>
"""


def file_uri(path: Path) -> str:
    return path.resolve().as_uri()


def wait_for_pdf(path: Path, timeout_seconds: float = 180.0) -> bool:
    """Wait for Chrome to finish materializing the PDF on Windows."""
    deadline = time.monotonic() + timeout_seconds
    last_size = -1
    stable_seen = 0
    while time.monotonic() < deadline:
        if path.exists():
            size = path.stat().st_size
            if size > 0:
                try:
                    with path.open("rb") as fh:
                        head = fh.read(8)
                        fh.seek(max(0, size - 2048))
                        tail = fh.read()
                    looks_complete = head.startswith(b"%PDF") and b"%%EOF" in tail
                except OSError:
                    looks_complete = False
                if looks_complete and size == last_size:
                    stable_seen += 1
                    if stable_seen >= 2:
                        return True
                else:
                    stable_seen = 0
                    last_size = size
        time.sleep(0.25)
    if not path.exists():
        return False
    try:
        size = path.stat().st_size
        with path.open("rb") as fh:
            head = fh.read(8)
            fh.seek(max(0, size - 2048))
            tail = fh.read()
        return size > 0 and head.startswith(b"%PDF") and b"%%EOF" in tail
    except OSError:
        return False


def export_pdf(input_path: Path, output_path: Path, title: str, keep_html: bool) -> Path | None:
    chrome = find_chrome()
    if not chrome:
        raise RuntimeError(
            "Chrome or Edge was not found. Install Chrome/Edge or set CHROME_PATH to enable PDF export."
        )

    markdown_text = input_path.read_text(encoding="utf-8", errors="replace")
    html_text = build_html(markdown_text, title=title)
    output_path.parent.mkdir(parents=True, exist_ok=True)

    html_path: Path
    temp_dir: tempfile.TemporaryDirectory[str] | None = None
    if keep_html:
        html_path = output_path.with_suffix(".html")
    else:
        temp_dir = tempfile.TemporaryDirectory(prefix="tradingagents_pdf_")
        html_path = Path(temp_dir.name) / (output_path.stem + ".html")
    html_path.write_text(html_text, encoding="utf-8")

    user_data_dir = tempfile.mkdtemp(prefix="tradingagents_chrome_profile_")
    cmd = [
        chrome,
        "--headless=new",
        "--disable-gpu",
        "--no-first-run",
        "--no-default-browser-check",
        f"--user-data-dir={user_data_dir}",
        f"--print-to-pdf={str(output_path.resolve())}",
        "--print-to-pdf-no-header",
        file_uri(html_path),
    ]
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=120)
        if proc.returncode != 0:
            raise RuntimeError(f"Chrome PDF export failed ({proc.returncode}): {proc.stderr or proc.stdout}")
        if not wait_for_pdf(output_path):
            raise RuntimeError(f"Chrome reported success but PDF was not created: {output_path}")
        return html_path if keep_html else None
    finally:
        shutil.rmtree(user_data_dir, ignore_errors=True)
        if temp_dir is not None:
            temp_dir.cleanup()


def main() -> int:
    parser = argparse.ArgumentParser(description="Export a TradingAgents Markdown report to PDF.")
    parser.add_argument("--input", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--title", default="TradingAgents Complete Report")
    parser.add_argument("--keep-html", action="store_true")
    args = parser.parse_args()

    input_path = Path(args.input).resolve()
    output_path = Path(args.output).resolve()
    html_path = export_pdf(input_path, output_path, title=args.title, keep_html=args.keep_html)
    result = {
        "input": str(input_path),
        "output": str(output_path),
        "bytes": output_path.stat().st_size,
        "html": str(html_path) if html_path else None,
    }
    print(result)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
