"""Lettering: street-name blades (names from the map) and shop fascias (invented, generic). White on transparent, tinted in the shaders."""
import sys, json
from PIL import Image, ImageDraw, ImageFont
OUT, TEX = sys.argv[1:3]; I = "/usr/share/fonts/opentype/inter/"; F = "/usr/share/fonts/truetype/"
def fit(d, text, font, w, h, big):
    while big > 6:
        f = ImageFont.truetype(font, big); b = d.textbbox((0, 0), text, font=f)
        if b[2]-b[0] <= w and b[3]-b[1] <= h: return f, b
        big -= 1
    return f, b
def sheet(names, cw, ch, cols, rows, fonts, path, mx, my, big):
    K = 2; im = Image.new("L", (cw*cols*K, ch*rows*K)); d = ImageDraw.Draw(im)
    for i, n in enumerate(names[:cols*rows]):
        x, y = (i % cols)*cw*K, (i//cols)*ch*K; f, b = fit(d, n, fonts[i % len(fonts)], (cw-2*mx)*K, (ch-2*my)*K, big*K); d.text((x+(cw*K-b[2]-b[0])/2, y+(ch*K-b[3]-b[1])/2), n, font=f, fill=255)
    im.resize((cw*cols, ch*rows), Image.LANCZOS).save(path, optimize=True)
sheet(json.load(open(f"{OUT}/streetnames.json")), 128, 32, 16, 64, [I+"Inter-SemiBold.otf"], f"{TEX}/signs_street.png", 5, 6, 24)
SHOPS = """CORNER DELI & GROCERY|PIZZA BY THE SLICE|Nail Studio|BAGELS & COFFEE|PHARMACY|Flowers|WINE & SPIRITS|HARDWARE|Dry Cleaners|BARBER SHOP|Noodle House|TACOS|Espresso Bar|BAKERY|Books|SUSHI|OPTICAL|SHOE REPAIR|The Green Table|DINER|GYM 24 HOURS|Ice Cream|FRESH JUICE|LAUNDROMAT|Pet Supplies|ELECTRONICS|JEWELRY|TAILOR|Tea Room|BURGERS|FARMERS MARKET|Records|HALAL GRILL|Vintage|PRINT & COPY|TOYS|Dumplings|CHEESE SHOP|BIKE REPAIR|MATTRESS|Gallery|SALADS|STEAK HOUSE|Curry Kitchen|LOCKSMITH|COSMETICS|Trattoria|FISH MARKET|PARTY GOODS|Denim|SPORTS BAR|Art Supplies|CHICKEN|THRIFT STORE|Yoga|CANDY|PHO|Framing|BANK|Ramen|LUGGAGE|CAFE|Linens|CONVENIENCE""".split("|")
import os
fonts = [f for f in (I+"Inter-Bold.otf", I+"InterDisplay-Black.otf", I+"InterDisplay-Italic.otf", F+"freefont/FreeSerifBold.ttf", I+"Inter-ExtraBold.otf") if os.path.exists(f)]
sheet(SHOPS, 512, 64, 4, 16, fonts, f"{TEX}/signs_shop.png", 10, 8, 48); print("signs", len(SHOPS))
