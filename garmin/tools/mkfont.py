#!/usr/bin/env python3
"""Builds the small quote fonts (resources/fonts/quoteNN.fnt + .png) from a TTF, in the BMFont format Connect IQ reads.
The watch's own smallest font is too big for a full hadith under the Horizon, Lantern and Star art.
usage: tools/mkfont.py [ttf]   (default: the DejaVu Sans Condensed SemiBold that ships with the Connect IQ SDK)"""
import os
import sys
from PIL import Image, ImageDraw, ImageFont

ttf = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser(
    '~/Library/Application Support/Garmin/ConnectIQ/Fonts/DejaVuSans_Cd_SemiBold_WGL4.ttf')
out = os.path.join(os.path.dirname(__file__), '..', 'resources', 'fonts')
for size in (22, 19, 16):  # 16 is for the smaller 265S screen
    font = ImageFont.truetype(ttf, size)
    ascent, descent = font.getmetrics()
    line = ascent + descent + 3  # a little air between lines
    img = Image.new('L', (256, 256), 0)  # white glyphs on black, like the SDK's sample fonts
    draw = ImageDraw.Draw(img)
    x = y = 0
    rows = []
    for code in range(32, 127):
        ch = chr(code)
        x0, y0, x1, y1 = font.getbbox(ch)
        w, h = x1 - x0, y1 - y0
        if x + w + 1 > 256:
            x, y = 0, y + ascent + descent + 1
        assert y + h < 256, 'atlas too small'
        draw.text((x - x0, y), ch, font=font, fill=255)
        rows.append('char id=%d x=%d y=%d width=%d height=%d xoffset=%d yoffset=%d xadvance=%d page=0 chnl=15'
                    % (code, x, y + y0, w, h, x0, y0, round(font.getlength(ch))))
        x += w + 1
    name = 'quote%d' % size
    img.save(os.path.join(out, name + '.png'))
    with open(os.path.join(out, name + '.fnt'), 'w') as f:
        f.write('info face="quote" size=%d bold=0 italic=0 charset="" unicode=1 stretchH=100 smooth=1 aa=1 padding=0,0,0,0 spacing=1,1 outline=0\n' % size)
        f.write('common lineHeight=%d base=%d scaleW=256 scaleH=256 pages=1 packed=0 alphaChnl=1 redChnl=0 greenChnl=0 blueChnl=0\n' % (line, ascent))
        f.write('page id=0 file="%s.png"\nchars count=%d\n' % (name, len(rows)))
        f.write('\n'.join(rows) + '\n')
    print(name, 'line height', line, 'ascent', ascent)
