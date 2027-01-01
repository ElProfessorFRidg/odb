"""Dessine l'icône : la petite batterie 12 V au-dessus de la grosse, orange sur noir."""
import sys
from PIL import Image, ImageDraw

E = 4  # suréchantillonnage, pour des bords nets
COTE = 1024 * E
img = Image.new("RGB", (COTE, COTE), "#0D0A08")
d = ImageDraw.Draw(img)


def batterie(x, y, l, h, r, trait, plein, couleur, borne):
    b = [v * E for v in (x, y, x + l, y + h)]
    d.rounded_rectangle(b, r * E, outline=couleur, width=trait * E)
    m = trait + 21
    d.rounded_rectangle([b[0] + m * E, b[1] + m * E, b[0] + (m + (l - 2 * m) * plein) * E, b[3] - m * E],
                        max(r - m, 13) * E, fill=couleur)
    d.rounded_rectangle([b[2] + 13 * E, (y + h / 2 - borne / 2) * E, b[2] + 47 * E, (y + h / 2 + borne / 2) * E],
                        13 * E, fill=couleur)


batterie(178, 233, 340, 178, 55, 34, 1.0, "#FFFFFF", 72)
batterie(178, 487, 610, 304, 89, 34, 0.72, "#FF7D1F", 123)
img.resize((1024, 1024), Image.LANCZOS).save(sys.argv[1], optimize=True)
