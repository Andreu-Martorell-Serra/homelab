"""Dibuixos en blanc i negre del moix i els seus objectes per a l'OLED."""

import math

from pm_auto.libs.utils import get_font

FONT_PATH = get_font('UbuntuSans-Regular.ttf')


class Pen:
    """Petit transformador de coordenades locals (amb mirall horitzontal)."""

    def __init__(self, oled, x, y, facing=1):
        self.oled = oled
        self.d = oled.draw
        self.x = x
        self.y = y
        self.facing = facing

    def _pt(self, x, y):
        return (int(round(self.x + self.facing * x)),
                int(round(self.y + y)))

    def _box(self, x1, y1, x2, y2):
        ax, ay = self._pt(x1, y1)
        bx, by = self._pt(x2, y2)
        return (min(ax, bx), min(ay, by), max(ax, bx), max(ay, by))

    def rect(self, x1, y1, x2, y2, fill=1, outline=None, width=1):
        self.d.rectangle(self._box(x1, y1, x2, y2), fill=fill,
                         outline=outline, width=width)

    def rrect(self, x1, y1, x2, y2, radius=1, fill=1, outline=None, width=1):
        box = self._box(x1, y1, x2, y2)
        max_r = max(0, min(box[2] - box[0], box[3] - box[1]) // 2)
        self.d.rounded_rectangle(box, radius=min(radius, max_r), fill=fill,
                                 outline=outline, width=width)

    def ell(self, x1, y1, x2, y2, fill=1, outline=None, width=1):
        self.d.ellipse(self._box(x1, y1, x2, y2), fill=fill,
                       outline=outline, width=width)

    def poly(self, points, fill=1, outline=None):
        self.d.polygon([self._pt(x, y) for x, y in points], fill=fill,
                       outline=outline)

    def line(self, points, fill=1, width=1):
        self.d.line([self._pt(x, y) for x, y in points], fill=fill,
                    width=width)


# ---------------------------------------------------------------------------
# Utilitats absolutes
# ---------------------------------------------------------------------------

def draw_label(oled, text):
    oled.draw_text(text, 2, 0, size=11, font_path=FONT_PATH)


def draw_ground(oled, y=62):
    d = oled.draw
    for x in range(2, 128, 9):
        d.line((x, y, x + 4, y), fill=1, width=1)


def draw_heart(d, cx, cy):
    rows = (' ## ## ', '#######', '#######', ' ##### ', '  ###  ', '   #   ')
    for j, row in enumerate(rows):
        for i, ch in enumerate(row):
            if ch == '#':
                d.rectangle((cx + i, cy + j, cx + i, cy + j), fill=1)


def draw_note(d, cx, cy):
    d.ellipse((cx - 2, cy - 1, cx + 1, cy + 2), fill=1)
    d.line((cx + 1, cy, cx + 1, cy - 7), fill=1, width=1)
    d.line((cx + 1, cy - 7, cx + 5, cy - 5), fill=1, width=1)


def draw_sparkle(d, cx, cy, size=1):
    d.line((cx - size, cy, cx + size, cy), fill=1, width=1)
    d.line((cx, cy - size, cx, cy + size), fill=1, width=1)


def draw_paper(d, x, y, w=9, h=7):
    d.rectangle((x, y, x + w, y + h), fill=1)
    d.line((x + 2, y + 2, x + w - 2, y + 2), fill=0)
    d.line((x + 2, y + 4, x + w - 2, y + 4), fill=0)


def draw_parcel(d, x, y, w=9, h=8):
    d.rectangle((x, y, x + w, y + h), fill=1)
    d.line((x + w // 2, y + 1, x + w // 2, y + h - 1), fill=0)
    d.line((x + 1, y + h // 2, x + w - 1, y + h // 2), fill=0)


def draw_wave_column(d, x, y_bottom, y_top, phase=0.0):
    pts = []
    for y in range(int(y_bottom), int(y_top) - 1, -2):
        pts.append((x + round(2.0 * math.sin(y * 0.55 + phase)), y))
    if len(pts) >= 2:
        d.line(pts, fill=1, width=1)


def draw_dotted_rect(d, x1, y1, x2, y2, step=3):
    for x in range(x1, x2 + 1, step):
        d.rectangle((x, y1, x, y1), fill=1)
        d.rectangle((x, y2, x, y2), fill=1)
    for y in range(y1, y2 + 1, step):
        d.rectangle((x1, y, x1, y), fill=1)
        d.rectangle((x2, y, x2, y), fill=1)


# ---------------------------------------------------------------------------
# El moix
# ---------------------------------------------------------------------------

def draw_cat_head(p, cx, cy, blink=False, mood='normal', ears=0.0,
                  mouth_open=0.0, tongue=0):
    """Cap del moix amb ulls, orelles, nas, boca i bigotis."""
    p.ell(cx - 9, cy - 8, cx + 9, cy + 8, fill=1)

    # Orelles (ear=1 les fa caure cap a fora)
    tip_y = cy - 15 + ears * 4
    tip_l = cx - 8 - ears * 2
    tip_r = cx + 8 + ears * 2
    p.poly([(cx - 8, cy - 4), (tip_l, tip_y), (cx - 1, cy - 8)], fill=1)
    p.poly([(cx + 8, cy - 4), (tip_r, tip_y), (cx + 1, cy - 8)], fill=1)
    p.poly([(cx - 6, cy - 6), (tip_l + 1, tip_y + 4), (cx - 3, cy - 8)], fill=0)
    p.poly([(cx + 6, cy - 6), (tip_r - 1, tip_y + 4), (cx + 3, cy - 8)], fill=0)

    # Ulls
    if mood == 'happy':
        p.line([(cx - 6, cy), (cx - 4, cy - 2), (cx - 2, cy)], fill=0, width=1)
        p.line([(cx + 2, cy), (cx + 4, cy - 2), (cx + 6, cy)], fill=0, width=1)
    elif blink or mood == 'sad':
        p.line([(cx - 6, cy), (cx - 3, cy)], fill=0, width=1)
        p.line([(cx + 3, cy), (cx + 6, cy)], fill=0, width=1)
        if mood == 'sad':
            p.line([(cx - 7, cy - 3), (cx - 2, cy - 5)], fill=0, width=1)
            p.line([(cx + 7, cy - 3), (cx + 2, cy - 5)], fill=0, width=1)
    elif mood == 'worried':
        p.ell(cx - 6, cy - 3, cx - 3, cy + 3, fill=0)
        p.ell(cx + 3, cy - 3, cx + 6, cy + 3, fill=0)
    else:
        p.ell(cx - 6, cy - 2, cx - 3, cy + 2, fill=0)
        p.ell(cx + 3, cy - 2, cx + 6, cy + 2, fill=0)

    # Nas
    p.poly([(cx - 1, cy + 3), (cx + 1, cy + 3), (cx, cy + 5)], fill=0)

    # Boca
    if mood == 'happy':
        p.ell(cx - 2, cy + 5, cx + 2, cy + 9, fill=0)
    elif mood == 'sad':
        p.line([(cx - 2, cy + 8), (cx, cy + 6), (cx + 2, cy + 8)],
               fill=0, width=1)
    elif mouth_open > 0:
        h = max(2, int(round(4 * mouth_open)))
        p.ell(cx - 2, cy + 5, cx + 2, cy + 5 + h, fill=0)
    else:
        p.line([(cx - 2, cy + 6), (cx, cy + 7), (cx + 2, cy + 6)],
               fill=0, width=1)

    if tongue > 0:
        p.rrect(cx - 1, cy + 5, cx + 1, cy + 8 + tongue, radius=1, fill=0)

    # Bigotis
    p.line([(cx - 8, cy + 4), (cx - 15, cy + 3)], fill=1, width=1)
    p.line([(cx - 8, cy + 6), (cx - 15, cy + 6)], fill=1, width=1)
    p.line([(cx + 8, cy + 4), (cx + 15, cy + 3)], fill=1, width=1)
    p.line([(cx + 8, cy + 6), (cx + 15, cy + 6)], fill=1, width=1)


def draw_sitting(oled, x, ground=60, blink=False, mood='normal', ears=0.0,
                 head_dx=0, head_dy=0, tail=0.0, mouth_open=0.0, tongue=0):
    p = Pen(oled, x, ground)
    if mood == 'sad':
        p.line([(-10, -7), (-17, -4), (-21, -3 - tail), (-24, -1)],
               fill=1, width=2)
    else:
        p.line([(-10, -8), (-18, -5), (-21, -10 + tail), (-18, -15 + tail)],
               fill=1, width=2)

    p.ell(-13, -25, 13, -1, fill=1)
    p.line([(0, -11), (0, -3)], fill=0, width=1)
    p.line([(-5, -3), (-3, -4), (-1, -3)], fill=0, width=1)
    p.line([(1, -3), (3, -4), (5, -3)], fill=0, width=1)

    hp = Pen(oled, x + head_dx, ground + head_dy)
    draw_cat_head(hp, 0, -30, blink=blink, mood=mood, ears=ears,
                  mouth_open=mouth_open, tongue=tongue)


def draw_walk_cat(oled, x, ground=60, phase=0, facing=1, blink=False,
                  mood='normal', carrying=None, backpack=False, carry_dy=0):
    p = Pen(oled, x, ground, facing)
    sway = (0, -2, 0, 2)[phase % 4]
    p.line([(-15, -15), (-22, -19 + sway), (-25, -27 + sway)],
           fill=1, width=2)

    a, b, lift = ((2, 0, 0), (0, 2, 1), (-2, 2, 0), (0, -2, 1))[phase % 4]
    # Potes del darrere
    p.rrect(-7 - a, -8, -4 - a, -1, radius=1, fill=1)
    p.rrect(-12 + b, -8, -9 + b, -1 + lift, radius=1, fill=1)

    p.ell(-16, -24, 8, -8, fill=1)

    # Potes del davant
    p.rrect(0 + a, -9, 3 + a, -1, radius=1, fill=1)
    p.rrect(4 - b, -9, 7 - b, -1 + lift, radius=1, fill=1)

    if backpack:
        box = p._box(-12, -31, -2, -22)
        draw_parcel(oled.draw, box[0], box[1],
                    box[2] - box[0], box[3] - box[1])

    draw_cat_head(p, 12, -21, blink=blink, mood=mood)

    if carrying == 'paper':
        box = p._box(20, -25 + carry_dy, 29, -17 + carry_dy)
        draw_paper(oled.draw, box[0], box[1],
                   box[2] - box[0], box[3] - box[1])
    elif carrying == 'parcel':
        box = p._box(20, -26 + carry_dy, 30, -17 + carry_dy)
        draw_parcel(oled.draw, box[0], box[1],
                    box[2] - box[0], box[3] - box[1])


def draw_running_cat(oled, x, ground=60, phase=0, facing=1):
    p = Pen(oled, x, ground, facing)
    fast = phase % 2
    bob = -1 if fast else 0

    p.line([(-16, -18 + bob), (-27, -20 + bob), (-32, -17 + bob)],
           fill=1, width=2)

    if fast == 0:
        p.line([(-13, -11), (-24, -1)], fill=1, width=3)
        p.line([(6, -11), (18, -1)], fill=1, width=3)
        p.line([(-10, -11), (-15, -2)], fill=1, width=3)
        p.line([(3, -11), (10, -2)], fill=1, width=3)
    else:
        p.line([(-13, -11), (-16, -2)], fill=1, width=3)
        p.line([(5, -11), (9, -2)], fill=1, width=3)
        p.line([(-9, -11), (-22, -2)], fill=1, width=3)
        p.line([(8, -11), (20, -3)], fill=1, width=3)

    p.ell(-19, -24 + bob, 12, -7 + bob, fill=1)
    hp = Pen(oled, x, ground + bob, facing)
    draw_cat_head(hp, 18, -21, mouth_open=0.5)


def draw_lying_cat(oled, x=64, ground=60, twitch=False):
    p = Pen(oled, x, ground)
    # Cua fluixa i potes del darrere
    p.line([(-24, -5), (-34, -3), (-37, -1)], fill=1, width=2)
    p.line([(-20, -6), (-27, -1)], fill=1, width=3)
    p.line([(-15, -6), (-20, -1)], fill=1, width=3)

    # Cos
    p.ell(-27, -15, 7, -2, fill=1)

    # Pota del davant (la segona es mou lleugerament)
    p.line([(4, -5), (22, -1)], fill=1, width=3)
    if twitch:
        p.line([(4, -5), (21, -6)], fill=1, width=3)
    else:
        p.line([(4, -6), (19, -3)], fill=1, width=3)

    # Cap
    p.ell(8, -19, 26, -2, fill=1)
    p.poly([(9, -15), (5, -22), (14, -18)], fill=1)
    p.poly([(25, -15), (29, -22), (20, -18)], fill=1)
    p.poly([(9, -17), (7, -20), (12, -18)], fill=0)
    p.poly([(25, -17), (27, -20), (22, -18)], fill=0)

    # Ulls en X
    for ex in (13, 21):
        p.line([(ex - 2, -13), (ex + 2, -9)], fill=0, width=1)
        p.line([(ex - 2, -9), (ex + 2, -13)], fill=0, width=1)

    # Nas, boca i llengua
    p.poly([(16, -8), (18, -8), (17, -6)], fill=0)
    p.line([(16, -5), (18, -5)], fill=0, width=1)
    p.rrect(16, -6, 18, -2, radius=1, fill=0)

    # Bigotis
    p.line([(9, -8), (2, -9)], fill=1, width=1)
    p.line([(9, -6), (2, -5)], fill=1, width=1)
    p.line([(25, -8), (32, -9)], fill=1, width=1)
    p.line([(25, -6), (32, -5)], fill=1, width=1)


# ---------------------------------------------------------------------------
# Objectes
# ---------------------------------------------------------------------------

def draw_microsd(oled, x, y, active=False):
    d = oled.draw
    pts = [(x + 3, y), (x + 16, y), (x + 16, y + 20), (x, y + 20),
           (x, y + 4)]
    d.polygon(pts, outline=1, fill=0)
    for i in range(3):
        d.rectangle((x + 4 + i * 4, y + 4, x + 6 + i * 4, y + 8),
                    outline=1, fill=0)
    d.line((x + 3, y + 12, x + 13, y + 12), fill=1, width=1)
    d.line((x + 3, y + 15, x + 13, y + 15), fill=1, width=1)
    if active:
        d.rectangle((x + 18, y + 2, x + 19, y + 3), fill=1)
    else:
        d.rectangle((x + 18, y + 2, x + 19, y + 3), outline=1, fill=0)


def draw_paper_pile(oled, x=4, y=50, wiggle=0):
    d = oled.draw
    draw_paper(d, x + 2 + wiggle, y + 9, 15, 9)
    draw_paper(d, x, y + 4, 15, 9)
    draw_paper(d, x + 3, y, 15, 9)


def draw_broken_server(oled, x=36, y=46, t=0.0):
    d = oled.draw
    # Caixa del servidor / endoll
    d.rectangle((x, y, x + 18, 60), outline=1, fill=0)
    for ly in (y + 4, y + 8, y + 12):
        d.line((x + 4, ly, x + 14, ly), fill=1, width=1)
    # Cable desendollat i clavilla a terra
    d.line((x, y + 6, x - 8, y + 9, x - 12, 58), fill=1, width=1)
    d.rectangle((x - 26, 52, x - 15, 58), outline=1, fill=0)
    d.line((x - 15, 54, x - 11, 54), fill=1, width=1)
    d.line((x - 15, 56, x - 11, 56), fill=1, width=1)
    d.line((x - 26, 54, x - 32, 57, x - 34, 60), fill=1, width=1)

    # Espurna intermitent
    if int(t * 8) % 12 < 2:
        sx, sy = x - 2, y - 2
        d.line((sx, sy, sx - 3, sy - 4), fill=1, width=1)
        d.line((sx, sy, sx + 2, sy - 4), fill=1, width=1)
        d.line((sx, sy, sx - 1, sy + 3), fill=1, width=1)
