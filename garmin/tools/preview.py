#!/usr/bin/env python3
"""Turns source/Looks.mc into JavaScript and draws it on <canvas>, so the watch screens can be seen without the simulator.
usage: preview.py <Looks.mc> <scenes.js> <out.html> [width]"""
import re
import sys

src = open(sys.argv[1]).read()
scenes = open(sys.argv[2]).read()
W = int(sys.argv[4]) if len(sys.argv) > 4 else 416

src = re.sub(r'^import .*$', '', src, flags=re.M)
src = re.sub(r'^\(:\w+\)\s*$', '', src, flags=re.M)
m = re.search(r'module Looks \{', src)
body = src[m.end():src.rstrip().rfind('}')]
body = body.replace('dc has :setAntiAlias', 'true')
body = re.sub(r'\.length\(\)', '.length', body)
body = re.sub(r'\.size\(\)', '.length', body)
body = re.sub(r'\.add\(', '.push(', body)
body = re.sub(r'\bconst\b', 'var', body)
names = re.findall(r'^\s*function (\w+)\(', body, flags=re.M) + re.findall(r'^    var (\w+) =', body, flags=re.M)
exports = ', '.join(sorted(set(names)))

# Font box height and ascent in px, measured in the simulator with Graphics.getFontHeight / getFontAscent.
METRICS = {416: [[34, 27], [43, 34], [50, 39], [58, 46], [67, 53], [95, 75], [117, 93], [140, 110], [162, 128]]}
metrics = [[round(h * W / 416), round(a * W / 416)] for h, a in METRICS[416]] + [[26, 17], [23, 15], [19, 12]]  # + the two quote fonts
import base64, os
TTF = base64.b64encode(open(os.path.expanduser('~/Library/Application Support/Garmin/ConnectIQ/Fonts/DejaVuSans_Cd_SemiBold_WGL4.ttf'), 'rb').read()).decode()

html = r'''<!doctype html><html><head><meta charset="utf-8">
<link href="https://fonts.googleapis.com/css2?family=Roboto:wght@400&display=swap" rel="stylesheet">
<style>
@font-face{font-family:QuoteFont;src:url(data:font/ttf;base64,__TTF__)}
.grid{display:flex;flex-wrap:wrap;gap:18px 14px;justify-content:center}
figure{margin:0;text-align:center;font:12px var(--font-sans,system-ui);color:var(--muted-foreground,#888)}
canvas{width:__CSS__px;height:__CSS__px;border-radius:50%;display:block;margin:0 auto 6px;box-shadow:0 0 0 3px #222,0 0 0 4px #444}
h3{font:600 13px var(--font-sans,system-ui);color:var(--foreground,#ddd);margin:18px 0 10px;text-align:center}
</style></head><body><div id="root"></div><script>
Number.prototype.toNumber = function () { return Math.trunc(this); };
Number.prototype.toFloat = function () { return +this; };
Number.prototype.format = function (f) { var n = /%0(\d)d/.exec(f); return n ? String(Math.trunc(this)).padStart(+n[1], '0') : String(this); };
String.prototype.equals = function (o) { return this == o; };
var Rez = { Fonts: { Quote22: 9, Quote19: 10, Quote16: 11 } }, WatchUi = { loadResource: function (x) { return x; } };
String.prototype.toUpper = function () { return this.toUpperCase(); };
var Lang = { format: function (f, a) { return f.replace(/\$(\d)\$/g, function (_, i) { return a[i - 1]; }); } };
var Prayer = { NAMES: ["Fajr", "Dhuhr", "Asr", "Maghrib", "Isha"] };
var METRICS = __METRICS__;
function css(c) { return '#' + (c & 0xFFFFFF).toString(16).padStart(6, '0'); }
function fontOf(f) { if (f >= 9) { return [22, 19, 16][f - 9] + 'px QuoteFont'; } return Math.round(METRICS[f][0] / 1.172) + 'px Roboto, Helvetica, Arial, sans-serif'; }
var meas = document.createElement('canvas').getContext('2d');
function textW(t, f) { meas.font = fontOf(f); return Math.max.apply(null, String(t).split('\n').map(function (l) { return meas.measureText(l).width; })); }
var Graphics = {
    FONT_XTINY: 0, FONT_TINY: 1, FONT_SMALL: 2, FONT_MEDIUM: 3, FONT_LARGE: 4, FONT_NUMBER_MILD: 5, FONT_NUMBER_MEDIUM: 6, FONT_NUMBER_HOT: 7, FONT_NUMBER_THAI_HOT: 8,
    TEXT_JUSTIFY_RIGHT: 0, TEXT_JUSTIFY_CENTER: 1, TEXT_JUSTIFY_LEFT: 2, TEXT_JUSTIFY_VCENTER: 4,
    COLOR_TRANSPARENT: -1, COLOR_WHITE: 0xFFFFFF, COLOR_BLACK: 0, ARC_COUNTER_CLOCKWISE: 0, ARC_CLOCKWISE: 1,
    getFontHeight: function (f) { return METRICS[f][0]; },
    fitTextToArea: function (text, f, w, h, trunc) {
        var words = text.split(' '), lines = [], cur = '';
        for (var i = 0; i < words.length; i++) {
            var t = cur ? cur + ' ' + words[i] : words[i];
            if (textW(t, f) <= w || !cur) { cur = t; } else { lines.push(cur); cur = words[i]; }
        }
        lines.push(cur);
        var max = Math.floor(h / METRICS[f][0]);
        for (var j = 0; j < lines.length; j++) { if (textW(lines[j], f) > w) { if (!trunc) { return null; } } }
        if (lines.length > max) {
            if (!trunc || max < 1) { return trunc ? '...' : null; }
            lines = lines.slice(0, max); lines[max - 1] = lines[max - 1].replace(/.{3}$/, '...');
        }
        return lines.join('\n');
    }
};
function Dc(cv) {
    var g = cv.getContext('2d'), fg = '#fff', bg = '#000';
    this.getWidth = function () { return cv.width; };
    this.getHeight = function () { return cv.height; };
    this.setAntiAlias = function () {};
    this.setColor = function (a, b) { fg = css(a); if (b !== -1) { bg = css(b); } g.fillStyle = fg; g.strokeStyle = fg; };
    this.clear = function () { g.save(); g.fillStyle = bg; g.fillRect(0, 0, cv.width, cv.height); g.restore(); };
    this.setPenWidth = function (w) { g.lineWidth = w; };
    this.drawCircle = function (x, y, r) { g.beginPath(); g.arc(x, y, r, 0, 7); g.stroke(); };
    this.fillCircle = function (x, y, r) { g.beginPath(); g.arc(x, y, r, 0, 7); g.fill(); };
    this.drawArc = function (x, y, r, dir, a0, a1) { g.beginPath(); g.arc(x, y, r, -a0 * Math.PI / 180, -a1 * Math.PI / 180, dir === 0); g.stroke(); };
    this.drawLine = function (x0, y0, x1, y1) { g.beginPath(); g.moveTo(x0, y0); g.lineTo(x1, y1); g.stroke(); };
    this.fillRectangle = function (x, y, w, h) { g.fillRect(x, y, w, h); };
    this.drawRectangle = function (x, y, w, h) { g.strokeRect(x, y, w, h); };
    this.fillRoundedRectangle = function (x, y, w, h, r) { g.beginPath(); g.roundRect(x, y, w, h, r); g.fill(); };
    this.drawRoundedRectangle = function (x, y, w, h, r) { g.beginPath(); g.roundRect(x, y, w, h, r); g.stroke(); };
    this.fillEllipse = function (x, y, a, b) { g.beginPath(); g.ellipse(x, y, a, b, 0, 0, 7); g.fill(); };
    this.fillPolygon = function (p) { g.beginPath(); g.moveTo(p[0][0], p[0][1]); for (var i = 1; i < p.length; i++) { g.lineTo(p[i][0], p[i][1]); } g.closePath(); g.fill(); };
    this.getTextWidthInPixels = function (t, f) { return textW(t, f); };
    this.getTextDimensions = function (t, f) { return [textW(t, f), String(t).split('\n').length * METRICS[f][0]]; };
    this.drawText = function (x, y, f, t, just) {
        var lines = String(t).split('\n'), h = METRICS[f][0];
        g.font = fontOf(f); g.textBaseline = 'alphabetic';
        g.textAlign = (just & 3) === 1 ? 'center' : (just & 3) === 2 ? 'left' : 'right';
        if (just & 4) { y -= lines.length * h / 2; }
        for (var i = 0; i < lines.length; i++) { g.fillText(lines[i], x, y + i * h + METRICS[f][1]); }
    };
}
var Looks = (function () {
__BODY__
    return { __EXPORTS__ };
})();
var root = document.getElementById('root'), grid = null;
function section(title) { var h = document.createElement('h3'); h.textContent = title; root.appendChild(h); grid = document.createElement('div'); grid.className = 'grid'; root.appendChild(grid); }
function scene(label, fn) {
    var fig = document.createElement('figure'), cv = document.createElement('canvas');
    cv.width = cv.height = __W__;
    fig.appendChild(cv); fig.appendChild(document.createTextNode(label)); grid.appendChild(fig);
    try { fn(new Dc(cv)); } catch (e) { console.error(label, e); fig.appendChild(document.createTextNode(' ERROR ' + e)); }
}
function run() {
__SCENES__
}
(document.fonts && document.fonts.load ? Promise.all([document.fonts.load('20px Roboto'), document.fonts.load('20px QuoteFont')]).then(run, run) : run());
</script></body></html>'''
html = (html.replace('__BODY__', body).replace('__EXPORTS__', ', '.join(n + ': ' + n for n in sorted(set(names))))
        .replace('__METRICS__', str(metrics)).replace('__W__', str(W)).replace('__CSS__', sys.argv[5] if len(sys.argv) > 5 else '208')
        .replace('__SCENES__', scenes).replace('__TTF__', TTF))
open(sys.argv[3], 'w').write(html)
print('wrote', sys.argv[3], len(html), 'bytes; exports:', exports)
