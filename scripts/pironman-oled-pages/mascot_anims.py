"""Animacions del moix per a cada estat del homelab."""

import math

try:
    from .mascot_art import (
        FONT_PATH, Pen, draw_broken_server, draw_cat_head, draw_dotted_rect,
        draw_ground, draw_heart, draw_label, draw_lying_cat, draw_microsd,
        draw_note, draw_paper, draw_paper_pile, draw_parcel, draw_running_cat,
        draw_sitting, draw_sparkle, draw_walk_cat, draw_wave_column,
    )
except ImportError:  # execució directa per proves
    from mascot_art import (
        FONT_PATH, Pen, draw_broken_server, draw_cat_head, draw_dotted_rect,
        draw_ground, draw_heart, draw_label, draw_lying_cat, draw_microsd,
        draw_note, draw_paper, draw_paper_pile, draw_parcel, draw_running_cat,
        draw_sitting, draw_sparkle, draw_walk_cat, draw_wave_column,
    )


def _pingpong(t, lo, hi, travel, pause=0.0):
    span = hi - lo
    leg = travel + pause
    cycle = leg * 2.0
    u = t % cycle
    if u < travel:
        return lo + span * (u / travel), 1
    u -= travel
    if u < pause:
        return hi, 1
    u -= pause
    if u < travel:
        return hi - span * (u / travel), -1
    return lo, -1


def _draw_push_cat(oled, x, t):
    p = Pen(oled, x, 60, 1)
    sway = 2.0 * math.sin(t * 10)
    p.line([(-18, -16), (-26, -23 + sway), (-29, -29 + sway)],
           fill=1, width=2)
    p.line([(-14, -10), (-24, -1)], fill=1, width=3)
    p.line([(-8, -11), (-17, -2)], fill=1, width=3)
    p.ell(-20, -24, 4, -8, fill=1)
    wave = 1 if int(t * 8) % 2 else 0
    p.line([(2, -10), (22, -9 - wave)], fill=1, width=3)
    p.line([(1, -8), (21, -6)], fill=1, width=3)
    draw_cat_head(p, 9, -21, blink=True, mood='worried', mouth_open=0.4)


def anim_boot(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw
    u = t % 5.6

    if u < 1.8:  # adormit fet una bola
        breath = -1 if math.sin(u * 2 * math.pi / 1.8) > 0 else 0
        p = Pen(oled, 44, 60 + breath)
        p.ell(-18, -18, 18, -2, fill=1)
        p.line([(-14, -5), (-3, -3), (8, -4), (13, -8)], fill=0, width=1)
        draw_cat_head(p, 10, -16, blink=True)
        for i in range(3):
            z = (u * 0.55 + i * 0.33) % 1.0
            zx = int(66 + z * 14 + i * 2)
            zy = int(40 - z * 22)
            oled.draw_text('Z', zx, zy, size=8 + i * 2,
                           font_path=FONT_PATH)
    elif u < 3.0:  # estirament cap endavant
        sway = 1.5 * math.sin((u - 1.8) * 8)
        p = Pen(oled, 46, 60)
        p.line([(-14, -16), (-21, -24 + sway), (-23, -31 + sway)],
               fill=1, width=2)
        p.line([(-7, -18), (11, -11)], fill=1, width=10)
        p.ell(-15, -25, 0, -11, fill=1)
        p.ell(5, -17, 18, -5, fill=1)
        p.line([(-9, -12), (-11, -1)], fill=1, width=3)
        p.line([(-3, -12), (-5, -1)], fill=1, width=3)
        p.line([(11, -8), (28, -2)], fill=1, width=3)
        p.line([(9, -6), (25, -1)], fill=1, width=3)
        draw_cat_head(p, 18, -13, blink=True, mouth_open=0.3)
    elif u < 4.2:  # badall
        q = (u - 3.0) / 1.2
        yawn = math.sin(math.pi * q)
        draw_sitting(oled, 48, 60, blink=True, mouth_open=0.35 + 0.85 * yawn,
                     head_dy=-1 if yawn > 0.6 else 0)
    else:  # despert, mirant a banda i banda
        q = u - 4.2
        blink = q < 0.25
        draw_sitting(oled, 48, 60, blink=blink,
                     head_dx=int(round(1.5 * math.sin(q * 4.5))),
                     tail=1.5 * math.sin(q * 6))


def anim_ok(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw
    x, facing = _pingpong(t, 34, 94, 4.2, 0.4)
    phase = int(t * 8) % 4
    blink = (t % 3.2) < 0.28
    draw_walk_cat(oled, x, 60, phase, facing, blink=blink)

    pt = t % 2.8
    if pt < 1.25:
        q = pt / 1.25
        px = int(round(x + facing * 2 - 3))
        py = int(round(26 - 11 * q))
        if int(t / 2.8) % 2 == 0:
            draw_heart(d, px, py)
        else:
            draw_note(d, px + 3, py + 5)


def anim_busy(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw
    x, facing = _pingpong(t, 36, 92, 3.2, 0.35)
    phase = int(t * 10) % 4
    blink = (t % 2.7) < 0.22
    draw_walk_cat(oled, x, 60, phase, facing, blink=blink, backpack=True)

    # Barretes d'activitat sobre la motxilla
    base_x = int(round(x - 8 * facing))
    for i in range(3):
        height = 3 + ((int(t * 8) + i * 2) % 3) * 2
        bx = base_x + (i - 1) * 4
        d.rectangle((bx, 27 - height, bx + 1, 27), fill=1)


def anim_cpu(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw
    x, facing = _pingpong(t, 34, 92, 1.05, 0.22)

    # Ratlles de velocitat darrere
    for i in range(3):
        ly = 31 + i * 8
        shift = (int(t * 16) + i * 7) % 12
        if facing == 1:
            x0 = int(x - 28 - shift)
            x1 = x0 - 12
        else:
            x0 = int(x + 28 + shift)
            x1 = x0 + 12
        d.line((x0, ly, x1, ly), fill=1, width=1)

    # Petites polsegueres
    for i in range(2):
        q = (t * 3 + i * 0.5) % 1.0
        dx = int(round(x - facing * (20 + 10 * q)))
        dy = 58 - i * 3
        d.ellipse((dx - 2, dy - 2, dx + 2, dy + 2), outline=1, fill=0)

    draw_running_cat(oled, x, 60, int(t * 8) % 4, facing)


def anim_hot(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw

    draw_wave_column(d, 42, 48, 22, phase=t * 6)
    draw_wave_column(d, 86, 48, 22, phase=t * 6 + 1.5)

    pant = 0.5 + 0.5 * math.sin(t * 10)
    draw_sitting(
        oled, 64, 60,
        blink=(t % 2.6) < 0.20,
        mood='worried',
        mouth_open=0.8 + 0.2 * math.sin(t * 10),
        tongue=int(round(1 + 2 * pant)),
        tail=3 * math.sin(t * 9),
    )

    drop_x = (46, 50, 78, 82)
    for i, dx in enumerate(drop_x):
        q = (t * 0.9 + i * 0.27) % 1.0
        dy = int(30 + 24 * q)
        if dy < 59:
            d.ellipse((dx - 1, dy - 2, dx + 1, dy + 1), fill=1)


def anim_hot_critical(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw

    for i, x in enumerate((22, 42, 86, 104)):
        draw_wave_column(d, x, 50, 24, phase=t * 8 + i)

    drop_x = (28, 36, 94, 102)
    for i, dx in enumerate(drop_x):
        q = (t * 1.1 + i * 0.25) % 1.0
        dy = int(28 + 30 * q)
        if dy < 58:
            d.ellipse((dx - 1, dy - 2, dx + 1, dy + 1), fill=1)

    draw_lying_cat(oled, 64, 60, twitch=(int(t * 8) % 8 < 2))

    if int(t * 4) % 2 == 0:
        oled.draw_text('!', 8, 18, size=30, font_path=FONT_PATH)


def anim_disk_high(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw
    nudge = 1 if int(t * 8) % 4 in (1, 2) else 0
    cat_x = 30 + nudge
    pile_x = 56 + nudge

    _draw_push_cat(oled, cat_x, t)

    # Pila de caixes i papers que es balanceja
    dy = 1 if int(t * 8) % 4 in (2, 3) else 0
    d.rectangle((pile_x, 47, pile_x + 48, 60), outline=1, fill=0, width=2)
    d.line((pile_x + 16, 47, pile_x + 16, 60), fill=1, width=1)
    d.rectangle((pile_x + 7, 36 + dy, pile_x + 43, 47 + dy),
                outline=1, fill=0, width=2)
    for i in range(3):
        draw_paper(d, pile_x + 14 + i * 3, 27 + i * 3,
                   13 - i * 2, 7)

    # Un paper rellisca i cau
    q = (t % 2.4) / 2.4
    if 0.35 < q < 0.82:
        r = (q - 0.35) / 0.47
        px = int(pile_x + 38 + 12 * r)
        py = int(31 + 25 * r * r)
        draw_paper(d, min(px, 118), py, 7, 6)

    # Gota de suor
    q2 = (t * 0.8) % 1.0
    sy = int(25 + 12 * q2)
    d.ellipse((cat_x + 22, sy - 2, cat_x + 24, sy + 1), fill=1)


def anim_disk_critical(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw
    dx = 1 if int(t * 8) % 4 in (1, 2) else 0

    # Caixa plena
    d.rectangle((62 + dx, 48, 106 + dx, 60), outline=1, fill=0, width=2)
    d.line((66 + dx, 52, 102 + dx, 52), fill=1, width=1)
    d.line((66 + dx, 56, 102 + dx, 56), fill=1, width=1)

    # El moix assegut a sobre, espantat
    draw_sitting(
        oled, 84 + dx, 48,
        mood='worried',
        head_dx=1 if int(t * 8) % 2 else -1,
        mouth_open=0.8,
        tail=3 * math.sin(t * 12),
    )

    # Papers que surten disparats pels costats
    for i in range(4):
        q = (t * 0.8 + i * 0.27) % 1.0
        if q < 0.9:
            side = -1 if i % 2 == 0 else 1
            start = 64 if side < 0 else 104
            px = start + side * (6 + 18 * q) + dx
            py = int(54 - 18 * math.sin(math.pi * q) + 12 * q * q)
            draw_paper(d, int(px), py, 6, 5)

    if int(t * 4) % 2 == 0:
        oled.draw_text('!', 14, 18, size=30, font_path=FONT_PATH)


def anim_service_down(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw

    draw_broken_server(oled, 36, 46, t)

    draw_sitting(
        oled, 78, 60,
        blink=(t % 2.6) < 0.30,
        mood='sad',
        ears=1.0,
        head_dy=1,
        tail=1.0 * math.sin(t * 2),
    )

    # Pota que empeny el servidor cada 2,8 s
    u = t % 2.8
    if 0.8 <= u < 1.5:
        q = (u - 0.8) / 0.7
        reach = int(round(10 * math.sin(math.pi * q)))
        d.rounded_rectangle((65 - reach, 50, 67, 54), radius=2, fill=1)

    if int(t * 4) % 2 == 0:
        oled.draw_text('!', 30, 22, size=20, font_path=FONT_PATH)


def anim_service_unhealthy(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw

    draw_sitting(
        oled, 40, 60,
        blink=(t % 3.1) < 0.22,
        mood='worried',
        head_dx=int(round(2 * math.sin(t * 3))),
        tail=2 * math.sin(t * 4),
    )

    # Monitor amb pols irregular
    d.rectangle((84, 32, 124, 52), outline=1, fill=0, width=2)
    d.rectangle((101, 52, 107, 60), outline=1, fill=0)
    d.line((94, 60, 114, 60), fill=1, width=2)
    pattern = (0, 0, 1, 0, -5, 4, -1, 0, 0, 0, 2, -2, 0, 0, 0)
    shift = int(t * 18)
    pts = []
    for x in range(87, 122):
        v = pattern[(x + shift) % len(pattern)]
        pts.append((x, 42 - v))
    d.line(pts, fill=1, width=1)

    if (t % 2.0) < 0.9:
        oled.draw_text('?', 58, 18, size=14, font_path=FONT_PATH)


def anim_backup_sd(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw
    u = t % 4.0

    draw_paper_pile(oled, 4, 50, wiggle=1 if u > 3.65 else 0)
    inserting = 1.70 <= u < 2.15
    draw_microsd(oled, 108, 38,
                 active=(inserting and int(t * 16) % 2 == 0))

    if u < 1.8:
        x = 36 + 44 * (u / 1.8)
        facing = 1
        carrying = 'paper' if u < 1.72 else None
        phase = int(t * 8) % 4
    elif u < 2.0:
        x = 80
        facing = 1
        carrying = None
        phase = 0
    elif u < 3.8:
        x = 80 - 44 * ((u - 2.0) / 1.8)
        facing = -1
        carrying = None
        phase = int(t * 8) % 4
    else:
        x = 36
        facing = 1
        carrying = None
        phase = 0

    # El paper entra dins la targeta SD
    if 1.72 <= u < 2.0:
        p = (u - 1.72) / 0.28
        px = int(98 + 10 * p)
        py = int(42 - 3 * p)
        draw_paper(d, px, py, 7, 5)

    draw_walk_cat(oled, x, 60, phase, facing,
                  blink=(t % 3.0) < 0.22, carrying=carrying)


def anim_backup_pc(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw
    u = t % 2.4

    draw_parcel(d, 4, 52, 11, 8)
    happy = 1.15 <= u < 2.05
    draw_sitting(
        oled, 32, 60,
        blink=(t % 3.4) < 0.22,
        mood='happy' if happy else 'normal',
        tail=2 * math.sin(t * 5),
    )

    if u < 0.28:
        d.rounded_rectangle((38, 43, 47, 48), radius=2, fill=1)
        draw_parcel(d, 44, 36, 8, 8)
    elif u < 1.18:
        p = (u - 0.28) / 0.9
        x = 50 + 48 * p
        y = ((1 - p) ** 2 * 42 + 2 * (1 - p) * p * 8
             + p * p * 44)
        for k in range(1, 7):
            pp = p - k * 0.055
            if pp >= 0:
                xx = 50 + 48 * pp
                yy = ((1 - pp) ** 2 * 42 + 2 * (1 - pp) * pp * 8
                      + pp * pp * 44)
                d.rectangle((int(round(xx)), int(round(yy)),
                             int(round(xx)), int(round(yy))), fill=1)
        draw_parcel(d, int(round(x)) - 4, int(round(y)) - 4, 8, 8)

    # Petit PC
    d.rectangle((92, 36, 124, 54), outline=1, fill=0, width=2)
    d.rectangle((104, 54, 112, 60), outline=1, fill=0)
    d.line((98, 60, 118, 60), fill=1, width=2)
    if 1.12 <= u < 2.05:
        d.line((99, 45, 104, 50), fill=1, width=2)
        d.line((104, 50, 114, 40), fill=1, width=2)
    else:
        d.rectangle((98, 43, 108, 49), outline=1, fill=0)
        d.line((99, 43, 101, 41), fill=1, width=1)
        d.line((101, 41, 108, 41), fill=1, width=1)
        if int(t * 4) % 2 == 0:
            d.rectangle((115, 46, 117, 48), fill=1)


def anim_backup_ok(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw

    hop = abs(math.sin(math.pi * t / 0.6)) * 4
    gy = 60 - int(round(hop))
    draw_sitting(oled, 52, gy, mood='happy', tail=3 * math.sin(t * 10))

    # Gran marca de verificació
    d.line((92, 38, 101, 47), fill=1, width=4)
    d.line((101, 47, 118, 25), fill=1, width=4)

    for i in range(8):
        ang = i * math.pi / 4 + 0.3
        p = (t * 0.9 + i / 8.0) % 1.0
        radius = 14 + 20 * p
        sx = int(64 + math.cos(ang) * radius)
        sy = int(36 + math.sin(ang) * radius * 0.7)
        if 0 <= sx < 128 and 14 <= sy < 62:
            draw_sparkle(d, sx, sy, size=2 if p < 0.5 else 1)


def anim_backup_fail(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw
    u = t % 4.0

    if u < 1.2:
        angle, lift, mood, ears, reach = 0.35, 0.0, 'worried', 0.2, 0.0
    elif u < 1.8:
        q = (u - 1.2) / 0.6
        angle = 0.35 * (1 - q)
        lift = 2 * math.sin(math.pi * q)
        mood, ears, reach = 'worried', 0.2, 8 * math.sin(math.pi * q)
    elif u < 2.1:
        q = (u - 1.8) / 0.3
        angle, lift, mood, ears, reach = 0.35 * q, 2 * (1 - q), 'sad', 0.9, 0.0
    else:
        angle, lift, mood, ears, reach = 0.35, 0.0, 'sad', 1.0, 0.0

    cat_x = 38
    draw_sitting(oled, cat_x, 60, blink=(t % 2.7) < 0.25,
                 mood=mood, ears=ears)
    if reach > 0:
        d.rounded_rectangle((cat_x + 8, 49, cat_x + 10 + int(reach), 53),
                            radius=2, fill=1)

    jig = 3 if 1.8 <= u < 2.2 else 0
    for px, py in ((56, 55), (66, 58), (100, 56), (110, 59)):
        draw_paper(d, px, py - jig, 7, 5)

    cx = 86
    cy = 51 - lift
    hw, hh = 14.0, 9.0
    cos_a, sin_a = math.cos(angle), math.sin(angle)
    corners = ((-hw, -hh), (hw, -hh), (hw, hh), (-hw, hh))
    pts = [(cx + lx * cos_a - ly * sin_a,
            cy + lx * sin_a + ly * cos_a) for lx, ly in corners]
    d.polygon(pts, outline=1, fill=0)
    d.line(pts + [pts[0]], fill=1, width=2)

    if int(t * 4) % 2 == 0:
        oled.draw_text('!', 80, 18, size=22, font_path=FONT_PATH)


def anim_pc_no(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw
    u = t % 4.4

    ground_y = 60
    if u < 1.2:
        x = 30 + 32 * (u / 1.2)
        facing, carrying, mood, phase = 1, 'parcel', 'normal', int(t * 8) % 4
        blink = (t % 3.0) < 0.22
    elif u < 2.2:
        x, facing, carrying, mood, phase = 62, 1, 'parcel', 'normal', 0
        blink = (t % 3.0) < 0.22
        if 1.35 <= u < 1.85:
            ground_y = 59 if int(t * 8) % 2 else 60
    elif u < 3.2:
        x, facing, carrying, mood, phase = 62, 1, 'parcel', 'sad', 0
        blink = False
    else:
        x = 62 - 32 * ((u - 3.2) / 1.2)
        facing, carrying, mood, phase = -1, None, 'normal', int(t * 8) % 4
        blink = (t % 3.0) < 0.22

    draw_walk_cat(oled, x, ground_y, phase, facing, blink=blink, mood=mood,
                  carrying=carrying,
                  carry_dy=4 if (u >= 2.2 and u < 3.2) else 0)

    # PC dibuixat amb punts (adormit)
    draw_dotted_rect(d, 98, 36, 124, 54, step=3)
    for y in range(55, 61, 3):
        d.rectangle((108, y, 108, y), fill=1)
        d.rectangle((114, y, 114, y), fill=1)
    for x in range(102, 121, 3):
        d.rectangle((x, 61, x, 61), fill=1)

    zoff = int(round(1.5 * math.sin(t * 3)))
    oled.draw_text('z', 101, 28 + zoff, size=8, font_path=FONT_PATH)
    oled.draw_text('z', 109, 23 + zoff, size=10, font_path=FONT_PATH)
    oled.draw_text('z', 116, 18 + zoff, size=12, font_path=FONT_PATH)

    if 2.4 <= u < 3.2:
        oled.draw_text('?', 72, 18, size=14, font_path=FONT_PATH)


def anim_no_net(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw
    u = t % 2.0
    poke = math.sin(math.pi * u / 0.55) if u < 0.55 else 0.0
    swing = 4 * math.sin(t * 2.5) + 4 * poke

    # Wi-Fi ratllat
    for r in (11, 7, 3):
        d.arc((104 - r, 31 - r, 104 + r, 31 + r), 225, 315,
              fill=1, width=1)
    d.ellipse((103, 30, 105, 32), fill=1)
    d.line((94, 20, 114, 32), fill=1, width=2)

    # Endoll de paret i cable desendollat
    d.rectangle((116, 34, 126, 44), outline=1, fill=0)
    d.rectangle((118, 37, 119, 38), fill=1)
    d.rectangle((122, 37, 123, 38), fill=1)
    pts = [(116, 42), (108 + swing * 0.4, 45),
           (100 + swing * 0.8, 49), (92 + swing, 53)]
    d.line(pts, fill=1, width=2)
    px = int(round(84 + swing))
    py = 54
    d.rectangle((px - 7, py - 4, px + 2, py + 3), outline=1, fill=0)
    d.line((px - 7, py - 1, px - 11, py - 1), fill=1, width=1)
    d.line((px - 7, py + 1, px - 11, py + 1), fill=1, width=1)

    draw_sitting(oled, 56, 60, blink=(t % 2.8) < 0.25, mood='worried',
                 ears=0.2, head_dx=1 if swing >= 0 else -1,
                 tail=2 * math.sin(t * 4))

    if poke > 0:
        reach = int(round(12 * poke))
        d.rounded_rectangle((69, 48, 69 + reach, 52), radius=2, fill=1)


def anim_no_data(oled, t, label):
    draw_label(oled, label)
    draw_ground(oled)
    d = oled.draw

    draw_sitting(
        oled, 48, 60,
        blink=(t % 2.6) < 0.24,
        mood='worried',
        head_dx=int(round(2 * math.sin(t * 1.8))),
        ears=0.15 if int(t * 8) % 20 in (0, 1) else 0.0,
        tail=2 * math.sin(t * 3),
    )

    for i in range(3):
        phase = (int(t * 4) + i) % 3
        cx = 88 + i * 10
        cy = 7
        if phase == 0:
            d.ellipse((cx - 2, cy - 2, cx + 2, cy + 2), fill=1)
        else:
            d.ellipse((cx - 1, cy - 1, cx + 1, cy + 1), fill=1)

    if (t % 2.0) < 0.9:
        oled.draw_text('?', 68, 18, size=14, font_path=FONT_PATH)
