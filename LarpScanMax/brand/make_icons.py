"""Builds LarpScanMax's brand images from brand/source-art.png.

    python make_icons.py        (run from anywhere; needs Pillow)

Writes:
  brand/larpscanmax-master.png  full scene, clean transparent background, trimmed and squared
  brand/larpscanmax-face.png    256 px rounded tile of the flame mascot's face
  icon.png                      512 px full scene, embedded in the exe (top-left picture)
  icon.ico                      16-256 px; 16-64 use the face tile (the full scene is
                                unreadable that small), 128-256 use the full scene
"""
import os
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.dirname(HERE)
FACE_BOX = (440, 640, 960, 1160)       # square around the mascot's eyes, in source pixels
TILE_BG = (30, 18, 28, 255)            # dark plum behind the face tile


def master():
    a = Image.open(os.path.join(HERE, 'source-art.png')).convert('RGBA')
    al = a.getchannel('A').point(lambda v: 0 if v < 10 else (255 if v > 240 else v))
    a.putalpha(al)
    a = a.crop(al.getbbox())
    side = max(a.size) + 24
    sq = Image.new('RGBA', (side, side), (0, 0, 0, 0))
    sq.paste(a, ((side - a.width) // 2, (side - a.height) // 2))
    return sq


def face_tile(src, size):
    im = src.crop(FACE_BOX)
    rgb = Image.new('RGBA', im.size, TILE_BG)
    rgb.alpha_composite(im)
    rgb = rgb.convert('RGB')
    if size <= 64:                      # soften the halftone dots so they don't turn to noise
        rgb = rgb.filter(ImageFilter.GaussianBlur(4))
        rgb = ImageEnhance.Contrast(rgb).enhance(1.5)
    t = rgb.resize((size, size), Image.LANCZOS)
    if size <= 64:
        t = t.filter(ImageFilter.UnsharpMask(1, 80, 1))
    m = Image.new('L', (size * 4, size * 4), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, size * 4 - 1, size * 4 - 1), radius=size * 4 // 6, fill=255)
    t = t.convert('RGBA')
    t.putalpha(m.resize((size, size), Image.LANCZOS))
    return t


def main():
    raw = Image.open(os.path.join(HERE, 'source-art.png')).convert('RGBA')
    m = master()
    m.save(os.path.join(HERE, 'larpscanmax-master.png'), optimize=True)
    face_tile(raw, 256).save(os.path.join(HERE, 'larpscanmax-face.png'), optimize=True)
    m.resize((512, 512), Image.LANCZOS).save(os.path.join(APP, 'icon.png'), optimize=True)

    frames = [face_tile(raw, s) for s in (16, 24, 32, 48, 64)]
    frames += [m.resize((s, s), Image.LANCZOS) for s in (128, 256)]
    big = frames[-1]
    big.save(os.path.join(APP, 'icon.ico'), format='ICO', append_images=frames[:-1],
             sizes=[f.size for f in frames])


if __name__ == '__main__':
    main()
