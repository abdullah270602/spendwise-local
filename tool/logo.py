"""Fetches a company's icon into assets/brands. See "Company logos" in AGENTS.md.

    python tool/logo.py hbo_max com.wbd.stream          # Google Play app id
    python tool/logo.py engine https://example.com/icon.png   # an image, or a site

Needs Pillow. Development only: the app itself never goes online.
"""
import html, io, re, sys, urllib.request
from pathlib import Path

from PIL import Image

SIZE = 144


def get(url):
    request = urllib.request.Request(
        url, headers={'User-Agent': 'Mozilla/5.0', 'Accept-Language': 'en'})
    with urllib.request.urlopen(request, timeout=15) as reply:
        return reply.read()


def fetch(source):
    if not source.startswith('http'):
        page = get(f'https://play.google.com/store/apps/details?hl=en&id={source}').decode('utf-8', 'replace')
        # The title is printed so that somebody checks it is the right company.
        print(html.unescape(re.search(r'og:title" content="([^"]+)', page)[1]))
        return get(re.search(r'og:image" content="([^"]+)', page)[1].split('=')[0] + '=s192')
    data = get(source)
    if data.lstrip()[:1] == b'<':
        data = get(f'https://www.google.com/s2/favicons?sz=256&domain_url={source}')
    return data


name, source = sys.argv[1:]
assert re.fullmatch('[a-z0-9_]+', name), 'lower case, digits and _ only'
icon = Image.open(io.BytesIO(fetch(source))).convert('RGBA')
print('fetched', icon.size)
if min(icon.size) < 96:
    sys.exit('Too small to be sharp. Find a larger one.')
side = max(icon.size)
square = Image.new('RGBA', (side, side), 'white')
square.alpha_composite(icon, ((side - icon.width) // 2, (side - icon.height) // 2))
out = Path(__file__).parent.parent / 'assets' / 'brands' / f'{name}.webp'
square.convert('RGB').resize((SIZE, SIZE), Image.LANCZOS).save(out, quality=85, method=6)
print(out, out.stat().st_size, 'bytes')
