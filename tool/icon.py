"""The mark, for the places Flutter does not draw: launcher, splash, web.

Same four discs as SpendWiseMark in lib/widgets/spendwise_components.dart, drawn
flat with a gap between them. Run from the repository root; needs Pillow.
"""
from PIL import Image, ImageDraw

RES = 'android/app/src/main/res'
RADII, TILT = (.5, .4, .33, .3), .34
DARK, KEEP = '#0B1113', '#8CD3E0'
LIGHT, KEEP_LIGHT = '#F1F4F3', '#177A8C'


def rgb(h):
    return [int(h[i:i + 2], 16) for i in (1, 3, 5)]


def shades(ground, keep):
    return ['#%02X%02X%02X' % tuple(
        round(g + (k - g) * (.4 + .2 * i)) for g, k in zip(rgb(ground), rgb(keep)))
        for i in range(4)]


def discs(box, size):
    """(cx, cy, rx, ry) of each disc, the mark centred in a square of [size]."""
    left = .2 - RADII[0] * TILT
    right = .8 + RADII[-1] * TILT
    x0 = size / 2 - box * (left + right) / 2
    return [(x0 + box * (.2 + .2 * i), size / 2, box * r * TILT, box * r)
            for i, r in enumerate(RADII)]


def vector(path, fills, gap, note):
    paths = ''.join(
        f'''    <path
        android:fillColor="{fill}"
        android:strokeColor="{gap}"
        android:strokeWidth="1.6"
        android:pathData="M{x - rx:.2f},{y:.2f} a{rx:.2f},{ry:.2f} 0 1,1 {2 * rx:.2f},0 a{rx:.2f},{ry:.2f} 0 1,1 {-2 * rx:.2f},0 Z" />
''' for fill, (x, y, rx, ry) in zip(fills, discs(58, 108)))
    open(f'{RES}/{path}', 'w', encoding='utf-8', newline='\n').write(
        f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Written by tool/icon.py. {note} -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
{paths}</vector>
''')


def picture(path, size, corner):
    big = size * 4
    image = Image.new('RGBA', (big, big), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((0, 0, big - 1, big - 1), big * corner, fill=DARK)
    for fill, (x, y, rx, ry) in zip(shades(DARK, KEEP), discs(big * .66, big)):
        g = big * .009
        draw.ellipse((x - rx - g, y - ry - g, x + rx + g, y + ry + g), fill=DARK)
        draw.ellipse((x - rx + g, y - ry + g, x + rx - g, y + ry - g), fill=fill)
    image.resize((size, size), Image.LANCZOS).save(path)


vector('drawable/spendwise_icon_foreground.xml', shades(DARK, KEEP), DARK,
       'Literal colours: an icon must not change with the system theme.')
vector('drawable/spendwise_splash_mark.xml',
       [f'@color/spendwise_splash_{n}' for n in ('first', 'second', 'third', 'kept')],
       '@color/spendwise_splash',
       'Answered per theme in values/ and values-night/.')
for density, size in dict(mdpi=48, hdpi=72, xhdpi=96, xxhdpi=144, xxxhdpi=192).items():
    picture(f'{RES}/mipmap-{density}/ic_launcher.png', size, .22)
picture('assets/spendwise-icon-512.png', 512, .22)
picture('site/icon-512.png', 512, .22)
print('dark', shades(DARK, KEEP), 'light', shades(LIGHT, KEEP_LIGHT))
