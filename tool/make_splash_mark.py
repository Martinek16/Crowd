"""Redraw the Crowd mark cleanly and write every splash size.

The shipped PNG was traced art: the three figures were separated by WHITE
strokes, not by transparency, so the mark only ever looked right on a white
canvas -- on the cream/sand one it showed light seams and ragged edges. Here the
seams are holes in the alpha channel, so the background shows through whatever
it is, and every shape is a circle or a dome drawn at 4x and downsampled.
"""
from PIL import Image, ImageDraw
import os

S = 1024          # master size
SS = 4            # supersample factor
BASE = 740.0      # shared baseline of the three bodies
GAP = 15.0        # width of the transparent seam between figures

SAGE = (0x65, 0x87, 0x61, 255)
TERRA = (0xAC, 0x50, 0x45, 255)
AMBER = (0xC9, 0x8A, 0x45, 255)

# (head centre x, head centre y, head radius, body left, body right, body top, fill)
# Back to front: the amber figure is furthest away, the sage one is nearest.
FIGURES = [
    (724.0, 384.0, 90.0, 600.0, 900.0, 484.0, AMBER),
    (512.0, 330.0, 102.0, 337.0, 687.0, 446.0, TERRA),
    (300.0, 392.0, 88.0, 130.0, 472.0, 486.0, SAGE),
]


def draw_figure(draw, fig, grow, fill):
    """One figure -- a head disc over a dome -- optionally dilated by `grow`."""
    hx, hy, r, bl, br, bt, _ = fig
    draw.ellipse(
        [(hx - r - grow) * SS, (hy - r - grow) * SS,
         (hx + r + grow) * SS, (hy + r + grow) * SS],
        fill=fill,
    )
    # The dome is a half-circle over a rectangle rather than a rounded rectangle:
    # at radius == half the width Pillow's rounded_rectangle degenerates, and
    # half the width is exactly the shape wanted -- shoulders, not corners.
    left, right = (bl - grow) * SS, (br + grow) * SS
    top, bottom = (bt - grow) * SS, (BASE + grow) * SS
    rr = (right - left) / 2
    draw.ellipse([left, top, right, top + 2 * rr], fill=fill)
    draw.rectangle([left, top + rr, right, bottom], fill=fill)


def render():
    canvas = Image.new('RGBA', (S * SS, S * SS), (0, 0, 0, 0))
    for fig in FIGURES:
        # Punch the seam first: everything already on the canvas loses a GAP-wide
        # band around this figure, and the figure is then drawn into the hole.
        hole = Image.new('L', canvas.size, 0)
        draw_figure(ImageDraw.Draw(hole), fig, GAP, 255)
        canvas.paste((0, 0, 0, 0), (0, 0), hole)

        layer = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
        draw_figure(ImageDraw.Draw(layer), fig, 0.0, fig[-1])
        canvas = Image.alpha_composite(canvas, layer)

    # A dome wider than it is tall has its shoulder circle reaching past the
    # baseline, so the three bodies are cut off on it rather than each being
    # trimmed as it is drawn -- one cut, and all three end on the same line.
    ImageDraw.Draw(canvas).rectangle(
        [0, BASE * SS, canvas.size[0], canvas.size[1]], fill=(0, 0, 0, 0),
    )
    # Centre the artwork on its own ink rather than on the coordinates it was
    # drawn in: the three figures are not symmetrical, and a splash icon is
    # centred by the OS, so the file has to be centred on what is visible.
    return centred(canvas.crop(canvas.getbbox()), 0.78)


def centred(art, fraction):
    """`art` scaled to `fraction` of a transparent SxS square, centred in it."""
    side = S * fraction
    scale = min(side / art.width, side / art.height)
    art = art.resize(
        (max(1, round(art.width * scale)), max(1, round(art.height * scale))),
        Image.LANCZOS,
    )
    out = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    out.paste(art, ((S - art.width) // 2, (S - art.height) // 2), art)
    return out


def write(img, path, size):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.resize((size, size), Image.LANCZOS).save(path)


root = r'C:\Crowd\crowd'
master = render()
write(master, os.path.join(root, 'assets/icons/crowd_mark_1024.png'), S)

# Android 12+ masks the splash icon into a circle and shows only its inner two
# thirds, so that variant is the same mark inset rather than the same file.
a12 = centred(master.crop(master.getbbox()), 0.48)

dpi = {'mdpi': 256, 'hdpi': 384, 'xhdpi': 512, 'xxhdpi': 768, 'xxxhdpi': 1024}
res = os.path.join(root, 'android/app/src/main/res')
for name, px in dpi.items():
    write(master, os.path.join(res, f'drawable-{name}/splash.png'), px)
    write(a12, os.path.join(res, f'drawable-{name}/android12splash.png'), px)
    write(a12, os.path.join(res, f'drawable-night-{name}/android12splash.png'), px)

ios = os.path.join(root, 'ios/Runner/Assets.xcassets/LaunchImage.imageset')
write(master, os.path.join(ios, 'LaunchImage.png'), 256)
write(master, os.path.join(ios, 'LaunchImage@2x.png'), 512)
write(master, os.path.join(ios, 'LaunchImage@3x.png'), 768)
print('ok')
