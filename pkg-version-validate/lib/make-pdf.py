#!/usr/bin/env python3
"""
make-pdf.py - draw a tool's report as a PDF, in blue and white.
(The same program in snap-patch-reboot-validate, pkg-version-validate and
kernel-report: their reports look alike.)

    python3 make-pdf.py REPORT.json REPORT.pdf

Uses only what comes with Python itself (no pip, no extra packages), so it
runs on any supported RHEL or Ubuntu machine. Works with Python 3.6 and newer.

REPORT.json says WHAT to draw (it is written by templates/report-pdf.json.j2);
this script only decides HOW it looks. The file is:

    {
      "title":    "Package Version Report"   (the report's name),
      "subtitle": "2026-12-15 15:00  -  DRY RUN",
      "footer":   "text at the bottom left of every page",
      "blocks":   [ ...one entry per thing on the page, top to bottom... ]
    }

Each block has a "type":
    {"type": "bar",    "text": "..."}
        blue bar, white text (a section)
    {"type": "subbar", "text": "..."}
        pale blue bar, blue text (a sub-section)
    {"type": "pairs",  "rows": [["Label", CELL], ...]}
        labels on the left, values on the right
    {"type": "table",  "columns": ["A", "B"], "rows": [[CELL, CELL], ...]}
        optional "widths": [0.3, 0.7] - each column's share of the page
        width, so tables one under another line up (else: from content)
    {"type": "label",  "text": "...", "tone": "good"}
        a heading inside a sub-section (e.g. one per package group): bold
        words on a pale band with a coloured edge; tone good (green), bad
        (red), warn (amber), or none (blue words, a thin blue line under)
    {"type": "text",   "text": "...", "color": "..."}
        a paragraph (color is optional)
    {"type": "bullets","items": ["...", ...], "color": "..."}
    {"type": "mono",   "lines": ["...", ...]}
        fixed-width lines (lists, df output)
    {"type": "newpage"}                                start a new page

A CELL is either plain text, or {"text": "...", "color": "good", "bold": true}
for a coloured word (colors: brand, good, warn, bad, grey, ink).
"""

import os
import json
import sys
import zlib

# ------------------------------------------------------------------ look -----
# Page: US Letter (8.5 x 11 inches).
# PDF measures in points: 72 points = 1 inch.
PAGE_WIDTH = 612
PAGE_HEIGHT = 792
REAL_MARGIN = 43  # 0.6 inch on every side


# Each host should fit on ONE page. When a section is too long, it is drawn
# again, smaller: the layout is done on a bigger "virtual" page (sizes below
# divided by the scale) and the PDF shrinks that page to fit the real one.
# set_scale(k) sets the layout sizes for scale k (1 = normal size).
def set_scale(k):
    global MARGIN, CONTENT_WIDTH, BOTTOM, TOP
    MARGIN = REAL_MARGIN / k  # left margin
    CONTENT_WIDTH = (PAGE_WIDTH - 2 * REAL_MARGIN) / k  # usable width
    BOTTOM = (REAL_MARGIN + 22) / k  # lowest text line (room for the footer)
    TOP = (PAGE_HEIGHT - REAL_MARGIN) / k  # highest text line


set_scale(1)
SCALES = [
    1.0,
    0.93,
    0.86,
    0.8,
    0.74,
    0.68,
    0.62,
    0.58,
]  # tried in this order; smaller than 0.58 is too hard to read
FLOW_BELOW = 0.8  # pkg-version-validate: smaller than this, flow over pages instead

# Colours as red, green, blue from 0 to 1.
COLORS = {
    "brand": (0.059, 0.298, 0.600),  # the blue
    "light": (
        0.910,
        0.941,
        0.980,
    ),  # pale blue (sub-section bars, table stripes)
    "white": (1.0, 1.0, 1.0),
    "ink": (0.120, 0.140, 0.170),  # normal text
    "muted": (0.420, 0.450, 0.500),  # footer, small notes
    "line": (0.800, 0.840, 0.890),  # thin table lines
    "good": (0.090, 0.500, 0.220),  # SUCCESS / ok
    "warn": (0.780, 0.480, 0.000),  # WARNING
    "bad": (0.800, 0.130, 0.180),  # FAILED
    "grey": (0.450, 0.450, 0.500),  # STOPPED / not run
    # pale bands behind a "label" (good / bad / warn)
    "good_light": (0.914, 0.965, 0.933),
    "bad_light": (0.988, 0.922, 0.925),
    "warn_light": (0.992, 0.953, 0.886),
}

# The three fonts every PDF reader has built in (nothing has to be embedded).
FONT_NAMES = {
    "regular": "Helvetica",
    "bold": "Helvetica-Bold",
    "mono": "Courier",
}
FONT_KEYS = {
    "regular": "F1",
    "bold": "F2",
    "mono": "F3",
}  # names used inside the PDF

# How wide each character is, in 1/1000 of the font size, for the printable
# ASCII characters 32 (space) to 126 (~). These are Adobe's published sizes;
# they are needed to know where to wrap lines. Courier is always 600.
HELVETICA_WIDTHS = [
    278,
    278,
    355,
    556,
    556,
    889,
    667,
    191,
    333,
    333,
    389,
    584,
    278,
    333,
    278,
    278,
    556,
    556,
    556,
    556,
    556,
    556,
    556,
    556,
    556,
    556,
    278,
    278,
    584,
    584,
    584,
    556,
    1015,
    667,
    667,
    722,
    722,
    667,
    611,
    778,
    722,
    278,
    500,
    667,
    556,
    833,
    722,
    778,
    667,
    778,
    722,
    667,
    611,
    722,
    667,
    944,
    667,
    667,
    611,
    278,
    278,
    278,
    469,
    556,
    333,
    556,
    556,
    500,
    556,
    556,
    278,
    556,
    556,
    222,
    222,
    500,
    222,
    833,
    556,
    556,
    556,
    556,
    333,
    500,
    278,
    556,
    500,
    722,
    500,
    500,
    500,
    334,
    260,
    334,
    584,
]
HELVETICA_BOLD_WIDTHS = [
    278,
    333,
    474,
    556,
    556,
    889,
    722,
    238,
    333,
    333,
    389,
    584,
    278,
    333,
    278,
    278,
    556,
    556,
    556,
    556,
    556,
    556,
    556,
    556,
    556,
    556,
    333,
    333,
    584,
    584,
    584,
    611,
    975,
    722,
    722,
    722,
    722,
    667,
    611,
    778,
    722,
    278,
    556,
    722,
    611,
    833,
    722,
    778,
    667,
    778,
    722,
    667,
    611,
    722,
    667,
    944,
    667,
    667,
    611,
    333,
    278,
    333,
    584,
    556,
    333,
    556,
    611,
    556,
    611,
    556,
    333,
    611,
    611,
    278,
    278,
    556,
    278,
    889,
    611,
    611,
    611,
    611,
    389,
    556,
    333,
    611,
    556,
    778,
    556,
    556,
    500,
    389,
    280,
    389,
    584,
]


# ------------------------------------------------------------- measuring -----
def text_width(text, font, size):
    """Width of text in points, when printed in this font and size."""
    if font == "mono":
        return len(text) * 0.6 * size
    widths = HELVETICA_BOLD_WIDTHS if font == "bold" else HELVETICA_WIDTHS
    total = 0
    for ch in text:
        code = ord(ch)
        total += (
            widths[code - 32] if 32 <= code <= 126 else 556
        )  # other characters: average width
    return total * size / 1000.0


def wrap(text, font, size, width):
    """Split text into lines that each fit in the given width.

    Breaks at spaces; a word longer than a whole line is cut.
    """
    lines = []
    for paragraph in str(text).split("\n"):
        line = ""
        for word in paragraph.split(" "):
            candidate = word if not line else line + " " + word
            if text_width(candidate, font, size) <= width:
                line = candidate
                continue
            if line:
                lines.append(line)
            # The word alone is too long: cut it into pieces that fit.
            while text_width(word, font, size) > width and len(word) > 1:
                cut = len(word)
                while cut > 1 and text_width(word[:cut], font, size) > width:
                    cut -= 1
                lines.append(word[:cut])
                word = word[cut:]
            line = word
        lines.append(line)
    return lines


def pdf_string(text):
    """Text as a PDF string.

    ( ) and \\ get a backslash in front; characters the built-in fonts
    cannot show become '?'.
    """
    raw = str(text).encode("cp1252", "replace").decode("latin-1")
    return (
        "("
        + raw.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
        + ")"
    )


def cell_parts(cell):
    """A table cell as (text, colour, bold?): plain text or a dict."""
    if isinstance(cell, dict):
        return (
            str(cell.get("text", "")),
            cell.get("color", "ink"),
            bool(cell.get("bold", False)),
        )
    return ("" if cell is None else str(cell)), "ink", False


# -------------------------------------------------------------- drawing ---
class Document:
    """Collects the drawing commands for each page, then writes the PDF."""

    def __init__(self, title, subtitle, footer):
        self.title = title
        self.subtitle = subtitle
        self.footer = footer
        self.pages = []  # one list of PDF drawing commands per page
        self.scales = []  # the scale each page was drawn at
        self.k = 1.0  # scale for new pages
        self.y = (
            0  # current height on the page (PDF counts up from the bottom)
        )

    # -- pages --
    def new_page(self):
        """Start a new page; the first page gets the big title bar."""
        self.pages.append([])
        self.scales.append(self.k)
        self.y = TOP
        if len(self.pages) == 1:
            self.rect(MARGIN, self.y - 46, CONTENT_WIDTH, 46, "brand")
            self.write(
                MARGIN + 12, self.y - 24, self.title, "bold", 18, "white"
            )
            self.write(
                MARGIN + 12,
                self.y - 38,
                self.subtitle,
                "regular",
                9.5,
                "white",
            )
            self.y -= 60

    def need(self, height):
        """Start a new page unless there is at least this much room left."""
        if self.y - height < BOTTOM:
            self.new_page()

    # -- basic shapes (all positions in points from the bottom-left corner) --
    def rect(self, x, y, width, height, color):
        """A filled rectangle."""
        r, g, b = COLORS[color]
        self.pages[-1].append(
            "%.3f %.3f %.3f rg %.2f %.2f %.2f %.2f re f"
            % (r, g, b, x, y, width, height)
        )

    def hline(self, x, y, width, color="line"):
        """A thin horizontal line."""
        r, g, b = COLORS[color]
        self.pages[-1].append(
            "%.3f %.3f %.3f RG 0.5 w %.2f %.2f m %.2f %.2f l S"
            % (r, g, b, x, y, x + width, y)
        )

    def write(self, x, y, text, font, size, color="ink"):
        """One line of text, its baseline at y."""
        r, g, b = COLORS.get(color, COLORS["ink"])
        self.pages[-1].append(
            "BT %.3f %.3f %.3f rg /%s %.1f Tf %.2f %.2f Td %s Tj ET"
            % (r, g, b, FONT_KEYS[font], size, x, y, pdf_string(text))
        )

    # -- blocks --
    def bar(self, text):
        """Blue full-width bar with white bold text: a section heading."""
        self.need(60)
        self.y -= 4
        self.rect(MARGIN, self.y - 18, CONTENT_WIDTH, 18, "brand")
        self.write(MARGIN + 8, self.y - 13, text, "bold", 11, "white")
        self.y -= 24

    def subbar(self, text):
        """Pale blue bar with blue bold text: a sub-section heading."""
        self.need(45)
        self.y -= 2
        self.rect(MARGIN, self.y - 14, CONTENT_WIDTH, 14, "light")
        self.write(MARGIN + 6, self.y - 10, text, "bold", 8.5, "brand")
        self.y -= 18

    def label(self, text, tone=None, size=8.5):
        """A heading inside a sub-section. With a tone (good, bad, warn):
        bold words in that colour on a pale band with a coloured left edge;
        without: bold blue words, a thin blue line under them."""
        self.need(size + 40)  # keep it with at least the first lines under it
        self.y -= 4
        if tone in ("good", "bad", "warn"):
            height = size + 7
            self.rect(MARGIN, self.y - height, CONTENT_WIDTH, height, tone + "_light")
            self.rect(MARGIN, self.y - height, 3, height, tone)
            self.write(MARGIN + 8, self.y - size - 2.5, text, "bold", size, tone)
            self.y -= height + 3
            return
        self.write(MARGIN, self.y - size, text, "bold", size, "brand")
        self.y -= size + 3
        self.hline(MARGIN, self.y, CONTENT_WIDTH, "brand")
        self.y -= 4

    def text(self, text, color="ink", size=8):
        """A wrapped paragraph."""
        for line in wrap(text, "regular", size, CONTENT_WIDTH):
            self.need(size + 3)
            self.write(MARGIN, self.y - size, line, "regular", size, color)
            self.y -= size + 3
        self.y -= 3

    def bullets(self, items, color="ink", size=8):
        """A list, one bullet per item, wrapped."""
        for item in items:
            lines = wrap(item, "regular", size, CONTENT_WIDTH - 12)
            for number, line in enumerate(lines):
                self.need(size + 3)
                if number == 0:
                    self.write(
                        MARGIN + 2, self.y - size, "-", "bold", size, color
                    )
                self.write(
                    MARGIN + 12, self.y - size, line, "regular", size, color
                )
                self.y -= size + 3
        self.y -= 3

    def mono(self, lines, size=7):
        """Fixed-width lines (lists such as df output); long lines are cut."""
        fits = int(CONTENT_WIDTH / (0.6 * size))  # characters per line
        for line in lines:
            self.need(size + 2)
            self.write(
                MARGIN, self.y - size, str(line)[:fits], "mono", size, "ink"
            )
            self.y -= size + 2
        self.y -= 4

    def pairs(self, rows, size=8):
        """Label / value lines: label in blue bold, value wrapped beside it."""
        # label column: as wide as the widest label (at least 110 points),
        # plus a gap
        label_width = (
            max(
                [text_width(str(label), "bold", size) for label, _ in rows]
                + [110]
            )
            + 18
        )
        for label, value in rows:
            text, color, bold = cell_parts(value)
            lines = wrap(
                text,
                "bold" if bold else "regular",
                size,
                CONTENT_WIDTH - label_width - 6,
            )
            self.need(len(lines) * (size + 3) + 4)
            self.y -= 2  # a little air above each row
            self.write(
                MARGIN + 6, self.y - size, str(label), "bold", size, "brand"
            )
            for line in lines:
                self.write(
                    MARGIN + label_width,
                    self.y - size,
                    line,
                    "bold" if bold else "regular",
                    size,
                    color,
                )
                self.y -= size + 3
            self.y -= 1
            self.hline(
                MARGIN, self.y, CONTENT_WIDTH, "light"
            )  # light line under the row
        self.y -= 6

    def table(self, columns, rows, size=7, shares=None):
        """A table: blue header row with white text, pale blue stripes on every
        other row. Column widths follow the content (or shares: each column's
        part of the page width); long cells wrap."""
        pad = 4  # space inside each cell, left and right
        count = len(columns)
        # Natural width of each column = its widest cell (capped, so one
        # column cannot take it all).
        natural = []
        longest_word = []
        for c in range(count):
            widest = text_width(str(columns[c]), "bold", size)
            word = text_width(str(columns[c]), "bold", size)
            for row in rows:
                text, _, bold = cell_parts(row[c] if c < len(row) else "")
                font = "bold" if bold else "regular"
                for line in str(text).split("\n"):  # its widest line
                    widest = max(widest, text_width(line, font, size))
                    for piece in line.split():
                        word = max(word, text_width(piece, font, size))
            natural.append(min(widest, CONTENT_WIDTH * 0.55) + 2 * pad)
            longest_word.append(min(word, CONTENT_WIDTH * 0.3) + 2 * pad)
        # Fit the columns to the page. Too narrow: all stretch. Too wide:
        # shrink in proportion, but never below a column's longest word (so
        # words do not break); the room comes from the columns that wrap.
        widths = [w * CONTENT_WIDTH / sum(natural) for w in natural]
        if shares and len(shares) == count and sum(shares) > 0:
            widths = [s * CONTENT_WIDTH / sum(shares) for s in shares]
        elif sum(natural) > CONTENT_WIDTH:
            fixed = set()
            for _ in range(count):
                low = [c for c in range(count)
                       if c not in fixed and widths[c] < longest_word[c]]
                if not low:
                    break
                fixed.update(low)
                room = CONTENT_WIDTH - sum(longest_word[c] for c in fixed)
                rest = sum(natural[c] for c in range(count) if c not in fixed)
                if room <= 0 or rest <= 0:
                    widths = [w * CONTENT_WIDTH / sum(natural) for w in natural]
                    break
                widths = [longest_word[c] if c in fixed
                          else natural[c] * room / rest for c in range(count)]
        line_height = size + 2.5

        # A header too long for its column wraps onto more lines.
        heads = [wrap(str(columns[c]), "bold", size, widths[c] - 2 * pad)
                 for c in range(count)]
        head_height = max(len(lines) for lines in heads) * line_height + 4

        def header():
            self.need(head_height + 2)
            self.rect(
                MARGIN,
                self.y - head_height,
                CONTENT_WIDTH,
                head_height,
                "brand",
            )
            x = MARGIN
            for c in range(count):
                for i, line in enumerate(heads[c]):
                    self.write(
                        x + pad,
                        self.y - size - 2 - i * line_height,
                        line,
                        "bold",
                        size,
                        "white",
                    )
                x += widths[c]
            self.y -= head_height

        header()
        for number, row in enumerate(rows):
            # Wrap every cell of this row; the row is as tall as its
            # tallest cell.
            cells = []
            for c in range(count):
                text, color, bold = cell_parts(row[c] if c < len(row) else "")
                font = "bold" if bold else "regular"
                cells.append(
                    (wrap(text, font, size, widths[c] - 2 * pad), color, font)
                )
            height = max(len(lines) for lines, _, _ in cells) * line_height + 3
            if self.y - height < BOTTOM:  # no room: new page, header again
                self.new_page()
                header()
            if number % 2 == 1:
                self.rect(
                    MARGIN, self.y - height, CONTENT_WIDTH, height, "light"
                )
            x = MARGIN
            for c in range(count):
                lines, color, font = cells[c]
                for i, line in enumerate(lines):
                    self.write(
                        x + pad,
                        self.y - size - 1.5 - i * line_height,
                        line,
                        font,
                        size,
                        color,
                    )
                x += widths[c]
            self.y -= height
        self.hline(MARGIN, self.y, CONTENT_WIDTH, "brand")
        self.y -= 8

    # -- the file --
    def save(self, path):
        """Write the PDF: catalog, page list, fonts, then every page."""
        objects = []  # each entry: the bytes of one PDF object

        def add(body):
            objects.append(
                body if isinstance(body, bytes) else body.encode("latin-1")
            )
            return len(objects)  # PDF objects are numbered from 1

        catalog = add("")  # filled in below, once the page list exists
        page_list = add("")
        fonts = {}
        for kind, name in FONT_NAMES.items():
            fonts[kind] = add(
                "<< /Type /Font /Subtype /Type1 /BaseFont /%s"
                " /Encoding /WinAnsiEncoding >>"
                % name
            )
        font_resources = " ".join(
            "/%s %d 0 R" % (FONT_KEYS[k], n) for k, n in fonts.items()
        )

        page_numbers = []
        total = len(self.pages)
        for number, (commands, k) in enumerate(
            zip(self.pages, self.scales), start=1
        ):
            # q ... Q: drawing in between is scaled by k
            # ("cm" = change the coordinate system)
            commands = ["q %.4f 0 0 %.4f 0 0 cm" % (k, k)] + commands + ["Q"]
            # Footer on every page: report name on the left, page number
            # on the right.
            r, g, b = COLORS["muted"]
            right = "page %d of %d" % (number, total)
            commands = commands + [
                "BT %.3f %.3f %.3f rg /F1 7 Tf %.2f %.2f Td %s Tj ET"
                % (r, g, b, REAL_MARGIN, REAL_MARGIN, pdf_string(self.footer)),
                "BT %.3f %.3f %.3f rg /F1 7 Tf %.2f %.2f Td %s Tj ET"
                % (
                    r,
                    g,
                    b,
                    PAGE_WIDTH - REAL_MARGIN - text_width(right, "regular", 7),
                    REAL_MARGIN,
                    pdf_string(right),
                ),
            ]
            data = zlib.compress(
                "\n".join(commands).encode("latin-1")
            )  # compressed drawing commands
            stream = add(
                b"<< /Length %d /Filter /FlateDecode >>\nstream\n" % len(data)
                + data
                + b"\nendstream"
            )
            page_numbers.append(
                add(
                    "<< /Type /Page /Parent %d 0 R /MediaBox [0 0 %d %d] "
                    "/Resources << /Font << %s >> >> /Contents %d 0 R >>"
                    % (
                        page_list,
                        PAGE_WIDTH,
                        PAGE_HEIGHT,
                        font_resources,
                        stream,
                    )
                )
            )
        objects[catalog - 1] = (
            "<< /Type /Catalog /Pages %d 0 R >>" % page_list
        ).encode("latin-1")
        objects[page_list - 1] = (
            "<< /Type /Pages /Kids [%s] /Count %d >>"
            % (" ".join("%d 0 R" % n for n in page_numbers), total)
        ).encode("latin-1")

        # The file: header, the objects, then the index of where each
        # object starts.
        out = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
        offsets = []
        for number, body in enumerate(objects, start=1):
            offsets.append(len(out))
            out += b"%d 0 obj\n" % number + body + b"\nendobj\n"
        index_at = len(out)
        out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
        for offset in offsets:
            out += b"%010d 00000 n \n" % offset
        out += (
            b"trailer\n<< /Size %d /Root %d 0 R >>\nstartxref\n%d\n%%%%EOF\n"
            % (len(objects) + 1, catalog, index_at)
        )
        # Readable by you and your group only, like the .txt and .html reports.
        with open(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o640), "wb") as f:
            f.write(out)
        os.chmod(path, 0o640)


# ----------------------------------------------------------------- main ---
def main():
    if len(sys.argv) != 3:
        sys.exit("usage: make-pdf.py REPORT.json REPORT.pdf")
    with open(sys.argv[1], encoding="utf-8") as f:
        report = json.load(f)

    doc = Document(
        report.get("title", "Report"),
        report.get("subtitle", ""),
        report.get("footer", ""),
    )

    # Split the blocks into sections: a "newpage" block starts the next one
    # (the first section is the run summary, then one section per host).
    sections = [[]]
    for block in report.get("blocks", []):
        if block.get("type") == "newpage":
            sections.append([])
        else:
            sections[-1].append(block)

    # Draw each section on a new page; if it runs onto a second page, throw
    # that attempt away and draw it again a little smaller. A section too
    # long to fit on one page even at FLOW_BELOW (e.g. a server with 100
    # packages) is drawn at normal size instead, over as many pages as it
    # needs: easier to read than a tiny page.
    for section in sections:
        for k in SCALES + [None]:
            mark = len(doc.pages)
            flow = k is None or k < FLOW_BELOW
            doc.k = 1.0 if flow else k
            set_scale(doc.k)
            doc.new_page()
            draw(doc, section)
            if flow or len(doc.pages) == mark + 1:
                break  # fits on one page, or flows over several at normal size
            del doc.pages[mark:]
            del doc.scales[mark:]
    doc.save(sys.argv[2])


INDENT = (
    14  # how far data under a light-blue sub-header is moved right (points)
)


def draw(doc, blocks):
    """Draw a list of blocks, top to bottom.

    Headers (bar, subbar) start at the normal left edge; everything else is
    indented one step, so values line up from section to section.
    """
    global MARGIN, CONTENT_WIDTH
    left, width = MARGIN, CONTENT_WIDTH  # the normal left edge and width
    for block in blocks:
        kind = block.get("type")
        if kind in ("bar", "subbar", "newpage"):
            MARGIN, CONTENT_WIDTH = left, width
        else:
            MARGIN, CONTENT_WIDTH = left + INDENT, width - INDENT
        draw_block(doc, block, kind)
    MARGIN, CONTENT_WIDTH = left, width


def draw_block(doc, block, kind):
    """Draw one block."""
    if kind == "bar":
        doc.bar(block.get("text", ""))
    elif kind == "subbar":
        doc.subbar(block.get("text", ""))
    elif kind == "pairs":
        doc.pairs(block.get("rows", []))
    elif kind == "table":
        if block.get("rows"):
            doc.table(block.get("columns", []), block["rows"],
                      shares=block.get("widths"))
    elif kind == "label":
        doc.label(block.get("text", ""), block.get("tone"))
    elif kind == "text":
        doc.text(block.get("text", ""), block.get("color", "ink"))
    elif kind == "bullets":
        doc.bullets(block.get("items", []), block.get("color", "ink"))
    elif kind == "mono":
        doc.mono(block.get("lines", []))
    elif kind == "newpage":
        doc.new_page()


if __name__ == "__main__":
    main()
