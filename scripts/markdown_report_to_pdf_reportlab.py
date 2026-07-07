from __future__ import annotations

import argparse
import html
import json
import re
from pathlib import Path

from reportlab.lib import colors
from reportlab.lib.enums import TA_LEFT
from reportlab.lib.pagesizes import letter
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import inch
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.cidfonts import UnicodeCIDFont
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import (
    HRFlowable,
    PageBreak,
    Paragraph,
    Preformatted,
    SimpleDocTemplate,
    Spacer,
    Table,
    TableStyle,
)


def register_base_font() -> str:
    candidates = [
        ("MicrosoftYaHei", Path(r"C:\Windows\Fonts\msyh.ttc"), 0),
        ("SimHei", Path(r"C:\Windows\Fonts\simhei.ttf"), 0),
        ("SimSun", Path(r"C:\Windows\Fonts\simsun.ttc"), 0),
        ("KaiTi", Path(r"C:\Windows\Fonts\simkai.ttf"), 0),
    ]
    for name, path, subfont_index in candidates:
        if not path.exists():
            continue
        try:
            pdfmetrics.registerFont(TTFont(name, str(path), subfontIndex=subfont_index))
            return name
        except Exception:
            continue
    try:
        pdfmetrics.registerFont(UnicodeCIDFont("STSong-Light"))
        return "STSong-Light"
    except Exception:
        return "Helvetica"


def build_styles(base_font: str) -> dict[str, ParagraphStyle]:
    sample = getSampleStyleSheet()
    return {
        "body": ParagraphStyle(
            "BodyCJK",
            parent=sample["BodyText"],
            fontName=base_font,
            fontSize=9.5,
            leading=13.2,
            alignment=TA_LEFT,
            wordWrap="CJK",
            spaceAfter=4,
        ),
        "h1": ParagraphStyle(
            "Heading1CJK",
            parent=sample["Heading1"],
            fontName=base_font,
            fontSize=18,
            leading=23,
            wordWrap="CJK",
            spaceBefore=8,
            spaceAfter=8,
            textColor=colors.HexColor("#111827"),
        ),
        "h2": ParagraphStyle(
            "Heading2CJK",
            parent=sample["Heading2"],
            fontName=base_font,
            fontSize=14,
            leading=18,
            wordWrap="CJK",
            spaceBefore=10,
            spaceAfter=6,
            textColor=colors.HexColor("#111827"),
        ),
        "h3": ParagraphStyle(
            "Heading3CJK",
            parent=sample["Heading3"],
            fontName=base_font,
            fontSize=11.5,
            leading=15,
            wordWrap="CJK",
            spaceBefore=8,
            spaceAfter=4,
            textColor=colors.HexColor("#111827"),
        ),
        "list": ParagraphStyle(
            "ListCJK",
            parent=sample["BodyText"],
            fontName=base_font,
            fontSize=9.5,
            leading=13.2,
            leftIndent=14,
            firstLineIndent=-8,
            wordWrap="CJK",
            spaceAfter=3,
        ),
        "code": ParagraphStyle(
            "Code",
            parent=sample["Code"],
            fontName="Courier",
            fontSize=7.5,
            leading=9,
            backColor=colors.HexColor("#f8fafc"),
            borderColor=colors.HexColor("#e5e7eb"),
            borderWidth=0.5,
            borderPadding=6,
            wordWrap="CJK",
            spaceBefore=4,
            spaceAfter=6,
        ),
        "table_cell": ParagraphStyle(
            "TableCellCJK",
            parent=sample["BodyText"],
            fontName=base_font,
            fontSize=7.2,
            leading=9.2,
            wordWrap="CJK",
        ),
    }


def inline_text(markdown: str) -> str:
    text = markdown.strip()
    text = re.sub(r"!\[([^\]]*)\]\([^)]+\)", r"\1", text)
    text = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", r"\1 (\2)", text)
    text = text.replace("<br>", "\n").replace("<br/>", "\n").replace("<br />", "\n")
    text = re.sub(r"`([^`]+)`", r"\1", text)
    text = re.sub(r"\*\*([^*]+)\*\*", r"\1", text)
    text = re.sub(r"\*([^*]+)\*", r"\1", text)
    text = re.sub(r"__([^_]+)__", r"\1", text)
    text = re.sub(r"_([^_]+)_", r"\1", text)
    return html.escape(text).replace("\n", "<br/>")


def split_table_row(line: str) -> list[str]:
    return [cell.strip() for cell in line.strip().strip("|").split("|")]


def is_table_separator(line: str) -> bool:
    stripped = line.strip()
    if not stripped.startswith("|") or not stripped.endswith("|"):
        return False
    cells = split_table_row(stripped)
    return bool(cells) and all(re.fullmatch(r":?-{3,}:?", cell) for cell in cells)


def add_paragraph(story: list, paragraph: list[str], styles: dict[str, ParagraphStyle]) -> None:
    if not paragraph:
        return
    text = " ".join(part.strip() for part in paragraph if part.strip())
    if text:
        story.append(Paragraph(inline_text(text), styles["body"]))
    paragraph.clear()


def add_table(
    story: list,
    lines: list[str],
    start: int,
    styles: dict[str, ParagraphStyle],
    usable_width: float,
) -> int:
    rows: list[list[str]] = [split_table_row(lines[start])]
    idx = start + 2
    while idx < len(lines):
        line = lines[idx]
        if not line.strip().startswith("|") or not line.strip().endswith("|"):
            break
        rows.append(split_table_row(line))
        idx += 1

    col_count = max(len(row) for row in rows)
    data = []
    for row in rows:
        normalized = row + [""] * (col_count - len(row))
        data.append([Paragraph(inline_text(cell), styles["table_cell"]) for cell in normalized])

    col_width = usable_width / max(1, col_count)
    table = Table(data, colWidths=[col_width] * col_count, repeatRows=1)
    table.setStyle(
        TableStyle(
            [
                ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#f1f5f9")),
                ("TEXTCOLOR", (0, 0), (-1, 0), colors.HexColor("#111827")),
                ("GRID", (0, 0), (-1, -1), 0.35, colors.HexColor("#cbd5e1")),
                ("VALIGN", (0, 0), (-1, -1), "TOP"),
                ("LEFTPADDING", (0, 0), (-1, -1), 4),
                ("RIGHTPADDING", (0, 0), (-1, -1), 4),
                ("TOPPADDING", (0, 0), (-1, -1), 3),
                ("BOTTOMPADDING", (0, 0), (-1, -1), 3),
            ]
        )
    )
    story.append(table)
    story.append(Spacer(1, 6))
    return idx


def markdown_to_story(markdown_text: str, styles: dict[str, ParagraphStyle], usable_width: float) -> list:
    lines = markdown_text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    story: list = []
    paragraph: list[str] = []
    in_code = False
    code_lines: list[str] = []
    idx = 0

    while idx < len(lines):
        line = lines[idx]
        stripped = line.strip()

        if stripped.startswith("```"):
            if in_code:
                if code_lines:
                    story.append(Preformatted("\n".join(code_lines), styles["code"]))
                code_lines = []
                in_code = False
            else:
                add_paragraph(story, paragraph, styles)
                in_code = True
            idx += 1
            continue

        if in_code:
            code_lines.append(line)
            idx += 1
            continue

        if not stripped:
            add_paragraph(story, paragraph, styles)
            story.append(Spacer(1, 3))
            idx += 1
            continue

        if stripped in {"---", "***", "___"}:
            add_paragraph(story, paragraph, styles)
            story.append(HRFlowable(width="100%", thickness=0.5, color=colors.HexColor("#cbd5e1")))
            story.append(Spacer(1, 5))
            idx += 1
            continue

        if stripped == "<!-- pagebreak -->":
            add_paragraph(story, paragraph, styles)
            story.append(PageBreak())
            idx += 1
            continue

        if idx + 1 < len(lines) and stripped.startswith("|") and is_table_separator(lines[idx + 1]):
            add_paragraph(story, paragraph, styles)
            idx = add_table(story, lines, idx, styles, usable_width)
            continue

        heading = re.match(r"^(#{1,6})\s+(.+)$", stripped)
        if heading:
            add_paragraph(story, paragraph, styles)
            level = len(heading.group(1))
            style = styles["h1"] if level == 1 else styles["h2"] if level == 2 else styles["h3"]
            story.append(Paragraph(inline_text(heading.group(2)), style))
            idx += 1
            continue

        bullet = re.match(r"^[-*+]\s+(.+)$", stripped)
        number = re.match(r"^(\d+[.)])\s+(.+)$", stripped)
        quote = re.match(r"^>\s*(.+)$", stripped)
        if bullet:
            add_paragraph(story, paragraph, styles)
            story.append(Paragraph("- " + inline_text(bullet.group(1)), styles["list"]))
            idx += 1
            continue
        if number:
            add_paragraph(story, paragraph, styles)
            story.append(Paragraph(number.group(1) + " " + inline_text(number.group(2)), styles["list"]))
            idx += 1
            continue
        if quote:
            add_paragraph(story, paragraph, styles)
            story.append(Paragraph(inline_text(quote.group(1)), styles["list"]))
            idx += 1
            continue

        paragraph.append(line)
        idx += 1

    if in_code and code_lines:
        story.append(Preformatted("\n".join(code_lines), styles["code"]))
    add_paragraph(story, paragraph, styles)
    return story


def make_page_callback(title: str, base_font: str):
    def draw_page(canvas, doc):
        canvas.saveState()
        canvas.setFont(base_font, 7)
        canvas.setFillColor(colors.HexColor("#111827"))
        canvas.drawString(doc.leftMargin, letter[1] - 0.35 * inch, title[:90])
        canvas.drawRightString(letter[0] - doc.rightMargin, 0.35 * inch, str(canvas.getPageNumber()))
        canvas.restoreState()

    return draw_page


def export_pdf(input_path: Path, output_path: Path, title: str) -> None:
    base_font = register_base_font()
    styles = build_styles(base_font)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    usable_width = letter[0] - 1.16 * inch
    story = markdown_to_story(input_path.read_text(encoding="utf-8", errors="replace"), styles, usable_width)
    if not story:
        story = [Paragraph("No content.", styles["body"])]
    doc = SimpleDocTemplate(
        str(output_path),
        pagesize=letter,
        leftMargin=0.58 * inch,
        rightMargin=0.58 * inch,
        topMargin=0.65 * inch,
        bottomMargin=0.55 * inch,
        title=title,
        author="TradingAgents local wrapper",
    )
    on_page = make_page_callback(title, base_font)
    doc.build(story, onFirstPage=on_page, onLaterPages=on_page)


def main() -> int:
    parser = argparse.ArgumentParser(description="Export a Markdown report to PDF using ReportLab.")
    parser.add_argument("--input", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--title", default="TradingAgents Report")
    args = parser.parse_args()

    input_path = Path(args.input).resolve()
    output_path = Path(args.output).resolve()
    export_pdf(input_path, output_path, args.title)
    result = {
        "input": str(input_path),
        "output": str(output_path),
        "bytes": output_path.stat().st_size,
        "method": "reportlab",
    }
    print(json.dumps(result, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
