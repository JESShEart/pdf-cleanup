"""Generate a realistic, ink-heavy sample invoice for testing the cleaner."""
import io
from PIL import Image, ImageDraw
from reportlab.lib.pagesizes import letter
from reportlab.lib.utils import ImageReader
from reportlab.lib import colors
from reportlab.pdfgen import canvas

W, H = letter


def logo():
    im = Image.new("RGB", (240, 240), "white")
    d = ImageDraw.Draw(im)
    d.ellipse((10, 10, 230, 230), fill=(20, 90, 170))
    d.rectangle((70, 70, 170, 170), fill=(250, 180, 30))
    buf = io.BytesIO(); im.save(buf, "PNG"); buf.seek(0)
    return ImageReader(buf)


def main(path="sample_invoice.pdf"):
    c = canvas.Canvas(path, pagesize=letter)

    # Full-page tinted background
    c.setFillColor(colors.HexColor("#F3F7FC")); c.rect(0, 0, W, H, fill=1, stroke=0)

    # Gradient header band (shading) + logo image
    c.saveState(); p = c.beginPath(); p.rect(0, H - 110, W, 110); c.clipPath(p, stroke=0)
    c.linearGradient(0, H - 110, W, H, (colors.HexColor("#0B3D91"), colors.HexColor("#1E88E5")))
    c.restoreState()
    c.drawImage(logo(), 40, H - 95, 80, 80)
    # small inline image (BI ... ID ... EI) - some generators embed icons this way
    from PIL import Image as _I
    c.drawInlineImage(_I.new("RGB", (8, 8), (200, 30, 30)), 540, H - 150, 20, 20)

    # White text on the dark header (becomes invisible if we only drop backgrounds)
    c.setFillColor(colors.white); c.setFont("Helvetica-Bold", 26)
    c.drawString(140, H - 60, "ACME Utilities Co.")
    c.setFont("Helvetica", 11); c.drawString(140, H - 80, "123 Main St, Springfield  |  (555) 010-2000")

    # Colored "INVOICE" title and info box with fill
    c.setFillColor(colors.HexColor("#1E88E5")); c.setFont("Helvetica-Bold", 22)
    c.drawString(40, H - 150, "INVOICE")
    c.setFillColor(colors.HexColor("#E3EEFA")); c.setStrokeColor(colors.HexColor("#1E88E5"))
    c.roundRect(360, H - 215, 210, 80, 8, fill=1, stroke=1)
    c.setFillColor(colors.HexColor("#333333")); c.setFont("Helvetica", 10)
    for i, (k, v) in enumerate([("Invoice #", "INV-20481"), ("Date", "2026-11-28"),
                                ("Due", "2026-12-28"), ("Account", "ACCT-55-0192")]):
        c.drawString(372, H - 152 - i * 16, k); c.drawRightString(560, H - 152 - i * 16, v)

    c.setFont("Helvetica", 10); c.setFillColor(colors.black)
    for i, t in enumerate(["Bill to:", "Jane Doe", "42 Elm Street", "Shelbyville, ST 00000"]):
        c.drawString(40, H - 180 - i * 14, t)

    # Table: dark header row, zebra-striped rows, thin grid lines
    x0, cols = 40, [40, 290, 360, 450, 572]
    top, rh = H - 270, 22
    rows = [("Electricity - base charge", "1", "$18.00", "$18.00"),
            ("Electricity usage (642 kWh)", "642", "$0.142", "$91.16"),
            ("Water usage (4,100 gal)", "4100", "$0.006", "$24.60"),
            ("Sewer service", "1", "$31.25", "$31.25"),
            ("Late fee (prior period)", "1", "$5.00", "$5.00"),
            ("Paperless discount", "1", "-$2.00", "-$2.00")]
    c.setFillColor(colors.HexColor("#0B3D91")); c.rect(x0, top - rh, cols[-1] - x0, rh, fill=1, stroke=0)
    c.setFillColor(colors.white); c.setFont("Helvetica-Bold", 10)
    for j, h in enumerate(["Description", "Qty", "Rate", "Amount"]):
        c.drawString(cols[j] + 6, top - 15, h)
    c.setFont("Helvetica", 10)
    for i, r in enumerate(rows):
        y = top - rh * (i + 2)
        if i % 2 == 0:
            c.setFillColor(colors.HexColor("#DCE8F7")); c.rect(x0, y, cols[-1] - x0, rh, fill=1, stroke=0)
        c.setFillColor(colors.HexColor("#C62828") if r[3].startswith("-") or "Late" in r[0]
                       else colors.HexColor("#222222"))
        for j, v in enumerate(r):
            c.drawString(cols[j] + 6, y + 7, v)
    bottom = top - rh * (len(rows) + 1)
    c.setStrokeColor(colors.HexColor("#90A4AE")); c.setLineWidth(0.75)
    for k in range(len(rows) + 2):
        c.line(x0, top - rh * k, cols[-1], top - rh * k)
    for x in cols:
        c.line(x, top, x, bottom)

    # Total in a colored callout
    c.setFillColor(colors.HexColor("#FFB300")); c.rect(360, bottom - 50, 212, 36, fill=1, stroke=0)
    c.setFillColor(colors.black); c.setFont("Helvetica-Bold", 14)
    c.drawString(372, bottom - 37, "TOTAL DUE"); c.drawRightString(560, bottom - 37, "$168.01")

    # "PAID" stamp drawn inside a Form XObject (tests nested content)
    c.beginForm("paidstamp")
    c.setFillColor(colors.HexColor("#E8F5E9")); c.setStrokeColor(colors.HexColor("#2E7D32")); c.setLineWidth(3)
    c.roundRect(0, 0, 150, 50, 6, fill=1, stroke=1)
    c.setFillColor(colors.HexColor("#2E7D32")); c.setFont("Helvetica-Bold", 28); c.drawCentredString(75, 15, "PAID")
    c.endForm()
    c.saveState(); c.translate(60, bottom - 60); c.doForm("paidstamp"); c.restoreState()

    # Faint watermark image + footer bar
    c.saveState(); c.setFillAlpha(0.08); c.drawImage(logo(), 180, 120, 250, 250); c.restoreState()
    c.setFillColor(colors.HexColor("#0B3D91")); c.rect(0, 0, W, 40, fill=1, stroke=0)
    c.setFillColor(colors.white); c.setFont("Helvetica", 9)
    c.drawCentredString(W / 2, 16, "Thank you for your business  -  pay online at example.com/pay")

    c.showPage(); c.save()


if __name__ == "__main__":
    main()
