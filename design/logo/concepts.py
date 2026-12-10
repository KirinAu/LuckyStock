"""LuckyStock logo concepts, in the Lucky Data language: one stroke weight, pure black/white,
crossings resolved with real transparent gaps (SVG mask), never painted white."""
import math, pathlib, subprocess
OUT = pathlib.Path(__file__).resolve().parent
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
RING, LINE, GAP = 9, 13, 5

def capsule(x, y, w, h):
    r = h / 2
    return (f"M{x+r} {y}H{x+w-r}A{r} {r} 0 0 1 {x+w-r} {y+h}H{x+r}A{r} {r} 0 0 1 {x+r} {y}Z")

def mask_a(mid, tilt=0):
    """Island capsule + rising tick: in front of the bottom edge, behind the top edge."""
    rot = f'transform="rotate({tilt} 100 100)"'
    cap = capsule(15, 68, 170, 64)
    tick = "M36 172L84 108L108 124L150 30"
    return (f'<mask id="{mid}" maskUnits="userSpaceOnUse" x="0" y="0" width="200" height="200"><g {rot}>'
            f'<path d="{cap}" fill="none" stroke="#fff" stroke-width="{RING}"/>'
            f'<path d="{tick}" fill="none" stroke="#000" stroke-width="{LINE+2*GAP}" stroke-linejoin="miter" stroke-miterlimit="10"/>'
            f'<path d="{tick}" fill="none" stroke="#fff" stroke-width="{LINE}" stroke-linejoin="miter" stroke-miterlimit="10"/>'
            f'<path d="M121 68H145" stroke="#000" stroke-width="{RING+2*GAP}"/>'
            f'<path d="M110 68H152" stroke="#fff" stroke-width="{RING}"/>'
            f'</g></mask>')

def mask_b(mid):
    """Three rising bars (the menu-bar ticker) threaded through the island; the tallest breaks out on top."""
    cap = capsule(14, 76, 172, 56)
    bars = [(62, 112, 150), (100, 92, 160), (138, 40, 170)]   # x, top, bottom
    w = 18
    s = f'<mask id="{mid}" maskUnits="userSpaceOnUse" x="0" y="0" width="200" height="200">'
    s += f'<path d="{cap}" fill="none" stroke="#fff" stroke-width="{RING}"/>'
    for x, t, b in bars:
        s += f'<rect x="{x-w/2-GAP}" y="{t-GAP}" width="{w+2*GAP}" height="{b-t+2*GAP}" fill="#000"/>'
        s += f'<rect x="{x-w/2}" y="{t}" width="{w}" height="{b-t}" fill="#fff"/>'
    # ring passes in front of the tallest bar at the top edge
    s += f'<path d="M{138-w/2-GAP-1} 76H{138+w/2+GAP+1}" stroke="#000" stroke-width="{RING+2*GAP}"/>'
    s += f'<path d="M{138-w/2-12} 76H{138+w/2+12}" stroke="#fff" stroke-width="{RING}"/>'
    s += '</mask>'
    return s

_n = [0]
def uid(p):
    _n[0] += 1
    return f"{p}{_n[0]}"

def mark(maskfn, color, size, **kw):
    m = uid("m")
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200" width="{size}" height="{size}">'
            f'<defs>{maskfn(m, **kw)}</defs><rect width="200" height="200" fill="{color}" mask="url(#{m})"/></svg>')

def icon(maskfn, size, **kw):
    i = uid("i")
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="{size}" height="{size}">'
            f'<defs>{maskfn(i, **kw)}</defs><rect width="1024" height="1024" rx="230" fill="#0A0A0A"/>'
            f'<svg x="164" y="164" width="696" height="696" viewBox="0 0 200 200"><rect width="200" height="200" fill="#fff" mask="url(#{i})"/></svg></svg>')

def mask_c(mid):
    """Island + one bold rising slash: in front of the bottom edge, tucked behind the top edge."""
    cap = capsule(16, 74, 168, 52)
    k = 80 / math.tan(math.radians(64)); w = 28
    xt, xb = 112 + k, 112 - k
    slash = f"M{xb-w/2:.2f} 180L{xt-w/2:.2f} 20H{xt+w/2:.2f}L{xb+w/2:.2f} 180Z"
    # where the slash meets the top edge (y=74)
    xc = 112 + (100 - 74) / math.tan(math.radians(64))
    return (f'<mask id="{mid}" maskUnits="userSpaceOnUse" x="0" y="0" width="200" height="200">'
            f'<path d="{cap}" fill="none" stroke="#fff" stroke-width="{RING}"/>'
            f'<path d="{slash}" fill="#fff" stroke="#000" stroke-width="{2*GAP}" stroke-linejoin="miter"/>'
            f'<path d="M{xc-24:.2f} 74H{xc+24:.2f}" stroke="#000" stroke-width="{RING+2*GAP}"/>'
            f'<path d="M{xc-34:.2f} 74H{xc+34:.2f}" stroke="#fff" stroke-width="{RING}"/>'
            f'</mask>')

def mask_d(mid):
    """Island + one candlestick: body in front of the bottom edge, wick passes behind the top edge."""
    cap = capsule(16, 72, 168, 56)
    x, bw, ww = 126, 34, 9
    s = f'<mask id="{mid}" maskUnits="userSpaceOnUse" x="0" y="0" width="200" height="200">'
    s += f'<path d="{cap}" fill="none" stroke="#fff" stroke-width="{RING}"/>'
    # wick + body, both cut a gap into the ring
    s += f'<rect x="{x-ww/2-GAP}" y="{26-GAP}" width="{ww+2*GAP}" height="{176-26+2*GAP}" fill="#000"/>'
    s += f'<rect x="{x-bw/2-GAP}" y="{94-GAP}" width="{bw+2*GAP}" height="{60+2*GAP}" fill="#000"/>'
    s += f'<rect x="{x-ww/2}" y="26" width="{ww}" height="150" fill="#fff"/>'
    s += f'<rect x="{x-bw/2}" y="94" width="{bw}" height="60" fill="#fff"/>'
    # the top edge goes back over the wick
    s += f'<path d="M{x-ww/2-GAP-2} 72H{x+ww/2+GAP+2}" stroke="#000" stroke-width="{RING+2*GAP}"/>'
    s += f'<path d="M{x-24} 72H{x+24}" stroke="#fff" stroke-width="{RING}"/>'
    return s + '</mask>'

def mask_e(mid):
    """Island + bold up-tick (one kink): in front at the bottom, behind at the top."""
    cap = capsule(16, 74, 168, 52)
    L = 20
    tick = "M30 170L86 112L110 132L162 34"
    # top-edge crossing of the last segment
    x0, y0, x1, y1 = 110, 132, 162, 34
    xc = x0 + (y0 - 74) / (y0 - y1) * (x1 - x0)
    return (f'<mask id="{mid}" maskUnits="userSpaceOnUse" x="0" y="0" width="200" height="200">'
            f'<path d="{cap}" fill="none" stroke="#fff" stroke-width="{RING}"/>'
            f'<path d="{tick}" fill="none" stroke="#000" stroke-width="{L+2*GAP}" stroke-linejoin="miter" stroke-miterlimit="10"/>'
            f'<path d="{tick}" fill="none" stroke="#fff" stroke-width="{L}" stroke-linejoin="miter" stroke-miterlimit="10"/>'
            f'<path d="M{xc-20:.2f} 74H{xc+20:.2f}" stroke="#000" stroke-width="{RING+2*GAP}"/>'
            f'<path d="M{xc-30:.2f} 74H{min(xc+30,168):.2f}" stroke="#fff" stroke-width="{RING}"/>'
            f'</mask>')

concepts = [("C · 岛与上扬斜线", mask_c, {}), ("D · 岛与 K 线", mask_d, {}), ("E · 岛与上涨折线", mask_e, {})]
cells = ""
for name, fn, kw in concepts:
    cells += (f'<div class="c"><div class="row">{icon(fn, 220, **kw)}'
              f'<div class="w">{mark(fn, "#0A0A0A", 150, **kw)}</div>'
              f'<div class="sm">{icon(fn, 64, **kw)}{icon(fn, 32, **kw)}{icon(fn, 16, **kw)}</div></div>'
              f'<div class="n">{name}</div></div>')
html = f"""<!doctype html><html><head><meta charset="utf-8"><style>
body{{margin:0;background:#1a1a1c;font-family:-apple-system,'PingFang SC';color:#ddd}}
.g{{display:flex;flex-direction:column;gap:28px;padding:36px}}
.row{{display:flex;align-items:center;gap:28px}} .w{{background:#fff;border-radius:16px;padding:35px}}
.sm{{display:flex;align-items:flex-end;gap:14px}} .n{{margin-top:10px;font-size:15px;letter-spacing:.08em;opacity:.8}}
svg{{display:block}}</style></head><body><div class="g">{cells}</div></body></html>"""
(OUT / "_concepts.html").write_text(html, encoding="utf-8")
subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
                "--window-size=760,900", f"--screenshot={OUT/'concepts.png'}", (OUT / "_concepts.html").as_uri()],
               check=True, capture_output=True)
print("ok")
