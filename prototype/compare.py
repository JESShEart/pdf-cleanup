"""Render before/after side by side and estimate ink coverage (mean darkness)."""
import sys
import pypdfium2 as pdfium
from PIL import Image, ImageDraw


def render(path, scale=1.5):
    page = pdfium.PdfDocument(path)[0]
    return page.render(scale=scale).to_pil().convert("RGB")


def ink(img):
    """Approximate ink use: average of (1 - brightness) over all channels (CMY-ish)."""
    px = img.getdata()
    return sum((765 - r - g - b) for r, g, b in px) / (765 * len(px))


a, b = render(sys.argv[1]), render(sys.argv[2])
ia, ib = ink(a), ink(b)
pad = 30
out = Image.new("RGB", (a.width + b.width + pad * 3, a.height + 70), "white")
out.paste(a, (pad, 60)); out.paste(b, (a.width + pad * 2, 60))
d = ImageDraw.Draw(out)
d.text((pad, 20), f"BEFORE  - ink coverage {ia:.1%}", fill="black")
d.text((a.width + pad * 2, 20), f"AFTER  - ink coverage {ib:.1%}  ({1 - ib / ia:.0%} less)", fill="black")
d.rectangle((pad - 1, 59, pad + a.width, 60 + a.height), outline="gray")
d.rectangle((a.width + pad * 2 - 1, 59, a.width * 2 + pad * 2, 60 + b.height), outline="gray")
out.save(sys.argv[3])
print(f"ink before {ia:.2%}  after {ib:.2%}  saving {1 - ib / ia:.0%}")
