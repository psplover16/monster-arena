#!/usr/bin/env python3
"""Procedural fantasy art for Monster Arena (backgrounds/icons/cards).
Regenerate: python3 scripts/generate_art.py
Output: assets/art/*.png  (1280x720 backgrounds, transparent icons)
"""
import math, os, random
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.join(os.path.dirname(__file__), "..", "assets", "art")
os.makedirs(ROOT, exist_ok=True)
W, H = 1280, 720
rng = random.Random(20261225)

def lerp(a, b, t): return tuple(int(a[i] + (b[i]-a[i])*t) for i in range(3))
def grad(w, h, top, mid, bot):
    im = Image.new("RGB", (w, h)); d = ImageDraw.Draw(im)
    for y in range(h):
        t = y/h
        c = lerp(top, mid, t*2) if t < .5 else lerp(mid, bot, (t-.5)*2)
        d.line([(0, y), (w, y)], fill=c)
    return im
def glow(im, xy, r, color, alpha=120):
    layer = Image.new("RGBA", im.size, (0,0,0,0)); d = ImageDraw.Draw(layer)
    d.ellipse([xy[0]-r, xy[1]-r, xy[0]+r, xy[1]+r], fill=color+(alpha,))
    im.alpha_composite(layer.filter(ImageFilter.GaussianBlur(r/2)))
def sparkles(d, n, box, color=(255,230,160), rmax=3):
    for _ in range(n):
        x, y = rng.uniform(box[0], box[2]), rng.uniform(box[1], box[3])
        r = rng.uniform(1, rmax)
        d.ellipse([x-r, y-r, x+r, y+r], fill=color+(rng.randint(90,220),))
        if r > 2.2:
            d.line([(x-r*3,y),(x+r*3,y)], fill=color+(120,), width=1)
            d.line([(x,y-r*3),(x,y+r*3)], fill=color+(120,), width=1)
def vignette(im, strength=110):
    v = Image.new("L", im.size, 0); d = ImageDraw.Draw(v)
    d.ellipse([-W*.25, -H*.35, W*1.25, H*1.35], fill=255)
    v = v.filter(ImageFilter.GaussianBlur(120))
    black = Image.new("RGBA", im.size, (5,4,14,255))
    im.alpha_composite(Image.composite(Image.new("RGBA", im.size, (0,0,0,0)),
        Image.blend(Image.new("RGBA", im.size, (0,0,0,0)), black, strength/255), v))
def finish(im, name):
    vignette(im)
    im.convert("RGB").save(os.path.join(ROOT, name), optimize=True)
    print(name)
def mountains(d, base, color, seed, amp=90):
    r = random.Random(seed); pts = [(0, base)]
    x = 0
    while x < W:
        x += r.randint(90, 190); pts.append((x, base-r.randint(20, amp)))
        x += r.randint(70, 150); pts.append((x, base-r.randint(0, 30)))
    pts += [(W, base), (W, H), (0, H)]
    d.polygon(pts, fill=color+(255,))
def building(d, x, y, w, h, wall, roof, win=(255,205,110)):
    d.rectangle([x, y, x+w, y+h], fill=wall+(255,))
    d.polygon([(x-10,y),(x+w/2,y-h*.38),(x+w+10,y)], fill=roof+(255,))
    d.rectangle([x+w/2-14, y+h-52, x+w/2+14, y+h], fill=(46,30,24,255))
    d.arc([x+w/2-14, y+h-66, x+w/2+14, y+h-38], 180, 360, fill=(46,30,24,255), width=26)
    for wy in range(int(y+18), int(y+h-60), 42):
        for wx in range(int(x+14), int(x+w-24), 40):
            if rng.random() < .75:
                d.rounded_rectangle([wx, wy, wx+18, wy+26], 8, fill=win+(235,))
                d.line([(wx+9,wy),(wx+9,wy+26)], fill=(90,60,30,255), width=2)
    d.line([(x,y),(x+w,y)], fill=(255,215,140,160), width=3)
def lantern(im, x, y, s=1.0, color=(255,180,80)):
    glow(im, (x, y), int(46*s), color, 110)
    d = ImageDraw.Draw(im)
    d.line([(x, y-34*s), (x, y-14*s)], fill=(30,22,18,255), width=max(2,int(3*s)))
    d.rounded_rectangle([x-13*s, y-14*s, x+13*s, y+16*s], int(8*s),
        fill=color+(255,), outline=(120,70,25,255), width=max(2,int(3*s)))
    d.ellipse([x-6*s, y-8*s, x+6*s, y+10*s], fill=(255,240,190,255))
def banner(d, x, y, w, h, color, emblem=(255,215,130)):
    d.polygon([(x,y),(x+w,y),(x+w,y+h),(x+w/2,y+h-22),(x,y+h)], fill=color+(255,))
    d.polygon([(x,y),(x+w,y),(x+w,y+h),(x+w/2,y+h-22),(x,y+h)], outline=(255,215,140,255), width=3)
    cx, cy = x+w/2, y+h*.38
    d.ellipse([cx-13,cy-13,cx+13,cy+13], outline=emblem+(255,), width=4)
    d.polygon([(cx,cy-20),(cx+6,cy),(cx,cy+20),(cx-6,cy)], fill=emblem+(255,))
def ground(d, y, color, path=(150,118,82)):
    d.rectangle([0,y,W,H], fill=color+(255,))
    d.polygon([(W*.36,H),(W*.47,y),(W*.56,y),(W*.68,H)], fill=path+(255,))
    for i in range(26):
        yy = y + (H-y)*(i/26)**1.6
        d.line([(0,yy),(W,yy)], fill=(0,0,0,36), width=2)

# ---------------- backgrounds ----------------
def bg_town():
    im = grad(W,H,(24,26,64),(92,52,96),(238,138,84)).convert("RGBA"); d = ImageDraw.Draw(im)
    sparkles(d, 130, (0,0,W,300)); glow(im,(1080,110),90,(255,190,120),130)
    d.ellipse([1036,66,1124,154], fill=(255,226,170,255))
    mountains(d, 430, (52,44,84), 1, 130); mountains(d, 480, (40,38,66), 2, 80)
    # central arena castle
    d.rectangle([470,250,810,520], fill=(74,58,78,255))
    d.ellipse([440,205,840,330], fill=(96,72,92,255))
    d.ellipse([478,228,802,318], fill=(52,40,62,255))
    for x in range(492, 800, 44):
        d.rounded_rectangle([x,352,x+24,430],10,fill=(255,196,102,240))
    for x in (452,782):
        d.rectangle([x,180,x+46,520], fill=(84,64,86,255))
        d.polygon([(x-8,180),(x+23,112),(x+54,180)], fill=(150,44,62,255))
        banner(d, x+6, 200, 34, 92, (150,44,62))
    banner(d, 612, 300, 56, 120, (128,36,58))
    building(d, 40, 360, 210, 210, (88,62,58), (112,42,52))
    building(d, 1010, 350, 225, 220, (76,62,84), (58,52,110))
    building(d, 255, 420, 165, 150, (96,70,52), (140,72,40))
    building(d, 865, 425, 155, 145, (70,76,72), (44,92,84))
    ground(d, 545, (54,48,58))
    for x in (150,360,640,920,1130): lantern(im, x, 560, 1.15)
    sparkles(d, 60, (0,480,W,H), (255,205,130), 2.4); finish(im, "bg_town.png")

def bg_arena():
    im = grad(W,H,(30,24,58),(112,54,72),(66,44,52)).convert("RGBA"); d = ImageDraw.Draw(im)
    sparkles(d, 90, (0,0,W,220))
    # stands tiers
    for i, c in enumerate([(88,58,72),(76,50,66),(64,44,60),(52,38,54)]):
        y = 120+i*62; d.rectangle([0,y,W,y+62], fill=c+(255,))
        for x in range(14, W, 34):
            col = rng.choice([(232,180,120),(190,120,110),(140,160,210),(220,210,180),(170,200,160)])
            d.ellipse([x+rng.randint(-4,4), y+16+rng.randint(-3,5),
                       x+15, y+34], fill=col+(230,))
            d.rectangle([x+2,y+32,x+13,y+48], fill=tuple(max(0,v-50) for v in col)+(230,))
    for x in (90,330,640,950,1160): banner(d, x, 92, 58, 150, rng.choice([(150,40,58),(44,80,140),(128,84,30)]))
    d.rectangle([0,368,W,392], fill=(120,88,58,255))
    for x in range(0,W,64): d.rectangle([x,368,x+30,392], fill=(96,68,44,255))
    # sand pit
    d.ellipse([-160,390,W+160,790], fill=(196,158,102,255))
    d.ellipse([60,425,1220,755], fill=(216,178,118,255))
    d.ellipse([250,470,1030,720], outline=(160,120,72,255), width=5)
    for _ in range(500):
        x,y = rng.uniform(60,1220), rng.uniform(440,710)
        d.ellipse([x,y,x+3,y+2], fill=(170,132,82,150))
    for x in (70,1210):
        d.rectangle([x-8,330,x+8,470], fill=(70,48,34,255)); lantern(im,x,318,1.5,(255,150,60))
    glow(im,(640,520),330,(255,205,140),42); finish(im,"bg_arena.png")

def bg_farm():
    im = grad(W,H,(52,104,168),(150,196,220),(250,214,150)).convert("RGBA"); d = ImageDraw.Draw(im)
    glow(im,(150,105),95,(255,236,170),150); d.ellipse([108,63,192,147], fill=(255,246,200,255))
    for cx,cy,s in [(420,100,1),(760,72,.8),(1080,125,1.1)]:
        for dx,dy,r in [(-60,8,42),(0,-14,56),(62,8,44)]:
            d.ellipse([cx+dx*s-r*s,cy+dy*s-r*.55*s,cx+dx*s+r*s,cy+dy*s+r*.55*s], fill=(255,255,255,225))
    mountains(d,400,(96,140,110),7,80)
    # windmill + barn
    d.polygon([(1010,470),(1046,250),(1092,250),(1128,470)], fill=(150,120,92,255))
    d.polygon([(1032,252),(1069,196),(1106,252)], fill=(128,62,48,255))
    for a in (0,90,180,270):
        ex,ey = 1069+118*math.cos(math.radians(a+24)), 232+118*math.sin(math.radians(a+24))
        d.line([(1069,232),(ex,ey)], fill=(240,230,210,255), width=13)
        d.line([(1069,232),(ex,ey)], fill=(120,90,60,255), width=3)
    building(d, 70, 330, 250, 190, (156,64,52), (104,44,40))
    d.rectangle([150,420,240,520], fill=(110,48,40,255))
    d.line([(150,420),(240,520)], fill=(240,220,190,255), width=6)
    d.line([(240,420),(150,520)], fill=(240,220,190,255), width=6)
    # fields
    d.rectangle([0,505,W,H], fill=(96,132,62,255))
    for i in range(9):
        x0 = -200+i*190
        d.polygon([(x0,H),(x0+330,505),(x0+430,505),(x0+260,H)],
            fill=((116,150,70) if i%2 else (84,120,54))+(255,))
    for _ in range(420):
        x,y = rng.uniform(0,W), rng.uniform(520,712); s=(y-505)/215
        col = rng.choice([(240,205,80),(150,205,90),(245,170,70)])
        d.line([(x,y),(x,y-16*s-4)], fill=(70,130,55,255), width=2)
        d.ellipse([x-4*s-2,y-22*s-6,x+4*s+2,y-12*s-2], fill=col+(255,))
    for x in range(0,W,86):
        d.rectangle([x,492,x+10,548], fill=(120,88,56,255))
    d.rectangle([0,506,W,514], fill=(140,104,66,255)); d.rectangle([0,530,W,538], fill=(140,104,66,255))
    finish(im,"bg_farm.png")

def bg_fishing():
    im = grad(W,H,(34,54,110),(238,140,96),(90,70,96)).convert("RGBA"); d = ImageDraw.Draw(im)
    glow(im,(640,330),150,(255,170,100),150); d.ellipse([576,266,704,394], fill=(255,214,150,255))
    sparkles(d,70,(0,0,W,240))
    d.rectangle([0,360,W,H], fill=(34,96,138,255))
    for y in range(372,H,26):
        for x in range(-40,W,120):
            off = (y*7+x) % 60
            d.arc([x+off,y,x+off+76,y+18],0,180,fill=(150,210,235,150),width=3)
    d.polygon([(596,H),(632,368),(652,368),(700,H)], fill=(255,190,120,110))
    # lighthouse
    d.polygon([(1052,430),(1078,190),(1126,190),(1152,430)], fill=(238,232,220,255))
    for i,y in enumerate(range(230,420,64)):
        d.polygon([(1068-i*4,y),(1136+i*4,y),(1142+i*4,y+32),(1062-i*4,y+32)], fill=(196,64,62,255))
    d.rectangle([1076,150,1128,192], fill=(52,48,66,255)); lantern(im,1102,168,1.2)
    d.polygon([(0,470),(330,430),(430,720),(0,720)], fill=(74,64,70,255))
    # pier + boat
    d.polygon([(120,720),(430,470),(520,470),(430,720)], fill=(128,94,62,255))
    for i in range(9):
        t=i/8; y=700-t*220; d.line([(150+t*290,y),(450-t*10,y)], fill=(96,68,42,255), width=5)
    for x,y in [(210,640),(330,545),(445,478)]:
        d.rectangle([x,y,x+14,y+86], fill=(92,64,42,255)); lantern(im,x+7,y-12,1.0)
    d.polygon([(720,560),(940,560),(895,625),(765,625)], fill=(128,72,48,255))
    d.rectangle([822,420,834,562], fill=(92,64,42,255))
    d.polygon([(836,428),(836,548),(922,548)], fill=(246,238,220,255))
    d.polygon([(820,440),(820,548),(752,548)], fill=(210,90,76,255))
    finish(im,"bg_fishing.png")

def bg_mine():
    im = grad(W,H,(16,14,30),(42,34,52),(24,18,28)).convert("RGBA"); d = ImageDraw.Draw(im)
    # cave arch
    d.ellipse([-260,-320,W+260,760], fill=(58,48,62,255))
    d.ellipse([-60,-180,W+60,700], fill=(34,28,44,255))
    for _ in range(90):
        x,y = rng.uniform(0,W), rng.uniform(0,560); r=rng.uniform(8,42)
        d.polygon([(x-r,y),(x,y+r*1.7),(x+r,y)], fill=(52,44,62,255))
    crystals=[(120,520,(110,220,255)),(240,585,(190,130,255)),(1060,530,(255,110,130)),
              (1160,600,(120,255,190)),(90,640,(255,205,90)),(980,640,(110,220,255))]
    for x,y,c in crystals:
        glow(im,(x,y-50),90,c,110)
        for dx,h,w in [(-34,86,24),(0,140,32),(36,96,24)]:
            d.polygon([(x+dx-w,y),(x+dx,y-h),(x+dx+w,y)], fill=c+(235,))
            d.polygon([(x+dx,y-h),(x+dx+w,y),(x+dx,y)], fill=tuple(min(255,v+55) for v in c)+(235,))
    d.rectangle([0,610,W,H], fill=(40,32,40,255))
    # rails + cart
    d.line([(250,720),(560,590)], fill=(170,175,190,255), width=6)
    d.line([(1030,720),(720,590)], fill=(170,175,190,255), width=6)
    for i in range(8):
        t=i/7; y=712-t*116; half=390-t*300
        d.line([(640-half,y),(640+half,y)], fill=(110,80,54,255), width=int(10-t*5))
    d.polygon([(540,505),(740,505),(712,592),(568,592)], fill=(96,70,52,255))
    d.rectangle([532,488,748,512], fill=(70,50,38,255))
    for x,y,c in [(590,492,(255,205,90)),(645,478,(110,220,255)),(700,492,(255,110,130))]:
        d.polygon([(x-24,y+16),(x,y-26),(x+24,y+16)], fill=c+(255,))
    for x in (575,705): d.ellipse([x-26,578,x+26,630], fill=(42,38,46,255), outline=(170,175,190,255), width=5)
    lantern(im,400,300,1.3); lantern(im,880,300,1.3)
    sparkles(d,80,(0,80,W,620),(190,220,255),2.2); finish(im,"bg_mine.png")

def interior(name, wall, floor, accent, draw_fn):
    im = grad(W,H,wall,lerp(wall,floor,.45),floor).convert("RGBA"); d = ImageDraw.Draw(im)
    for x in range(0,W,128): d.line([(x,0),(x,520)], fill=(0,0,0,42), width=3)
    d.rectangle([0,520,W,H], fill=floor+(255,))
    for i in range(12):
        x=i*128-200; d.line([(x,H),(x+330,520)], fill=(0,0,0,60), width=4)
    d.rectangle([0,512,W,528], fill=accent+(255,))
    draw_fn(im,d); finish(im,name)

def bg_shop():
    def f(im,d):
        for sx in (90,470,850):
            d.rectangle([sx,150,sx+340,510], fill=(92,62,42,255))
            for row in range(4):
                y=205+row*76; d.rectangle([sx+14,y+44,sx+326,y+56], fill=(140,96,58,255))
                for i in range(6):
                    x=sx+34+i*50; c=rng.choice([(220,90,80),(90,170,220),(240,200,90),(140,210,130),(190,130,230)])
                    if rng.random()<.5: d.rounded_rectangle([x,y,x+32,y+44],7,fill=c+(255,))
                    else:
                        d.ellipse([x+4,y+12,x+30,y+44],fill=c+(255,))
                        d.rectangle([x+12,y,x+22,y+14],fill=(240,225,190,255))
        for x in range(120,W,240): lantern(im,x,96,1.05)
        d.polygon([(0,0),(W,0),(W,54)]+[(x,84 if (x//80)%2 else 54) for x in range(W,-1,-80)],
            fill=(150,44,62,255))
    interior("bg_shop.png",(96,66,74),(74,50,44),(210,160,80),f)

def bg_bank():
    def f(im,d):
        for x in (110,330,880,1100):
            d.rectangle([x,90,x+70,520], fill=(222,214,196,255))
            d.rectangle([x-14,70,x+84,98], fill=(196,164,96,255))
            d.rectangle([x-14,492,x+84,522], fill=(196,164,96,255))
            for dx in range(10,70,16): d.line([(x+dx,104),(x+dx,488)], fill=(190,180,158,255), width=4)
        # vault
        glow(im,(640,320),230,(255,205,110),80)
        d.ellipse([455,135,825,505], fill=(86,92,110,255), outline=(220,180,96,255), width=14)
        d.ellipse([510,190,770,450], fill=(64,70,88,255), outline=(170,180,200,255), width=8)
        d.ellipse([590,270,690,370], fill=(220,180,96,255))
        for a in range(0,360,45):
            ex,ey=640+118*math.cos(math.radians(a)),320+118*math.sin(math.radians(a))
            d.line([(640,320),(ex,ey)], fill=(220,180,96,255), width=13)
        for cx in (250,1030):
            for i in range(26):
                x=cx+rng.randint(-70,70); y=610-rng.randint(0,54)+abs(x-cx)//3
                d.ellipse([x-17,y-9,x+17,y+9], fill=(246,200,84,255), outline=(180,130,40,255), width=2)
        banner(d,205,110,64,170,(44,92,84)); banner(d,1010,110,64,170,(44,92,84))
    interior("bg_bank.png",(86,92,112),(58,60,76),(220,180,96),f)

def bg_temple():
    def f(im,d):
        # stained glass
        glow(im,(640,250),250,(190,150,255),90)
        d.rounded_rectangle([500,60,780,440],90,fill=(52,44,92,255),outline=(220,190,120,255),width=8)
        cols=[(220,90,110),(250,200,90),(110,190,240),(150,230,160),(190,130,250)]
        for i in range(5):
            for j in range(6):
                d.rectangle([516+i*50,84+j*56,562+i*50,136+j*56], fill=cols[(i+j)%5]+(215,))
        d.ellipse([580,150,700,270], fill=(255,240,200,235))
        d.polygon([(640,110),(668,210),(640,330),(612,210)], fill=(255,252,240,255))
        for x in (120,300,910,1090):
            d.rectangle([x,110,x+58,520], fill=(206,198,184,255))
            d.rectangle([x-12,88,x+70,116], fill=(220,190,120,255))
        d.polygon([(470,540),(810,540),(760,455),(520,455)], fill=(120,104,96,255))
        d.rectangle([500,438,780,462], fill=(220,190,120,255))
        for x in range(360,930,72): lantern(im,x,500,.72,(255,190,110))
        sparkles(d,90,(80,40,1200,560),(230,215,255),2.6)
    interior("bg_temple.png",(62,56,96),(48,42,66),(220,190,120),f)

def bg_barracks():
    im = grad(W,H,(40,52,96),(150,110,96),(84,76,62)).convert("RGBA"); d=ImageDraw.Draw(im)
    sparkles(d,80,(0,0,W,260)); mountains(d,430,(66,70,88),11,100)
    for x,s,c in [(90,1,(150,64,54)),(400,.82,(84,104,86)),(850,.9,(120,84,58))]:
        d.polygon([(x,520),(x+150*s,300),(x+300*s,520)], fill=c+(255,))
        d.polygon([(x+105*s,520),(x+150*s,400),(x+195*s,520)], fill=(40,32,30,255))
        d.line([(x+150*s,300),(x+150*s,232)], fill=(80,58,40,255), width=6)
        d.polygon([(x+150*s,232),(x+215*s,250),(x+150*s,272)], fill=(220,170,70,255))
    d.rectangle([0,515,W,H], fill=(92,96,66,255))
    for x in (620,720,1120):
        d.rectangle([x,400,x+14,545], fill=(110,80,54,255))
        d.ellipse([x-24,352,x+38,414], fill=(216,190,140,255))
        d.line([(x-52,438),(x+66,438)], fill=(110,80,54,255), width=12)
        d.rectangle([x-40,414,x+54,505], fill=(190,160,104,255))
    for x in range(0,W,92): d.rectangle([x,548,x+11,622], fill=(116,86,56,255))
    d.rectangle([0,568,W,577], fill=(140,104,66,255))
    for x in (180,640,1100): lantern(im,x,560,1.0)
    finish(im,"bg_barracks.png")

def bg_recruit():
    im = grad(W,H,(58,44,96),(206,120,84),(92,64,62)).convert("RGBA"); d=ImageDraw.Draw(im)
    sparkles(d,70,(0,0,W,240)); mountains(d,440,(82,62,84),13,90)
    stalls=[(60,(196,70,76)),(360,(66,130,140)),(660,(216,156,62)),(960,(128,84,170))]
    for x,c in stalls:
        d.rectangle([x,330,x+260,545], fill=(104,72,52,255))
        for i in range(6):
            d.polygon([(x-14+i*48,330),(x+10+i*48,258),(x+34+i*48,330)],
                fill=(c if i%2 else (246,238,220))+(255,))
        for dx in (36,116,196):
            d.rectangle([x+dx,392,x+dx+52,492], fill=(58,46,44,255))
            for bx in range(x+dx+6,x+dx+52,13):
                d.line([(bx,392),(bx,492)], fill=(190,190,200,255), width=4)
            d.ellipse([x+dx+13,420,x+dx+39,452], fill=rng.choice([(150,210,140),(240,180,110),(170,190,240)])+(255,))
        lantern(im,x+130,352,.85)
    d.rectangle([0,540,W,H], fill=(96,74,62,255))
    for x in range(60,W,150):
        d.polygon([(x,150),(x+52,150),(x+26,196)], fill=rng.choice([(220,90,90),(90,180,220),(240,200,90),(150,220,140)])+(255,))
    d.line([(0,142),(W,142)], fill=(60,44,40,255), width=4)
    finish(im,"bg_recruit.png")

def bg_banker():
    def f(im,d):
        glow(im,(640,120),260,(255,215,140),100)
        for x in (240,640,1040):
            d.line([(x,0),(x,74)], fill=(220,190,120,255), width=5)
            for a in range(0,360,45):
                ex,ey=x+62*math.cos(math.radians(a)),104+30*math.sin(math.radians(a))
                lantern(im,int(ex),int(ey),.55)
            d.ellipse([x-70,78,x+70,128], outline=(220,190,120,255), width=5)
        # gaming table
        d.ellipse([300,430,980,650], fill=(44,110,76,255), outline=(150,104,58,255), width=18)
        d.ellipse([390,468,890,612], outline=(240,220,160,200), width=4)
        for cx,cy,c in [(500,530,(220,70,70)),(640,505,(70,120,230)),(780,530,(240,200,80)),(640,565,(160,90,220))]:
            for i in range(5):
                d.ellipse([cx-30,cy-i*9-11,cx+30,cy-i*9+11], fill=c+(255,), outline=(255,255,255,255), width=3)
        for x,y,a in [(430,585,-18),(810,585,16)]:
            card=Image.new("RGBA",(74,104),(0,0,0,0)); cd=ImageDraw.Draw(card)
            cd.rounded_rectangle([2,2,72,102],9,fill=(250,248,240,255),outline=(190,60,70,255),width=4)
            cd.ellipse([22,32,52,62],fill=(210,60,76,255))
            im.alpha_composite(card.rotate(a,expand=True),(x,y))
        banner(d,90,180,72,200,(96,36,84)); banner(d,1118,180,72,200,(96,36,84))
        sparkles(d,70,(0,60,W,500),(255,225,160),2.4)
    interior("bg_banker.png",(74,40,82),(52,34,58),(220,190,120),f)

# ---------------- icons ----------------
def icon_canvas(): return Image.new("RGBA",(256,256),(0,0,0,0))
def save_icon(im,name):
    im.save(os.path.join(ROOT,name),optimize=True); print(name)
def disc(d,c=(52,44,78),ring=(255,205,110)):
    d.ellipse([18,18,238,238],fill=c+(238,),outline=ring+(255,),width=9)
    d.ellipse([34,34,222,222],outline=(255,255,255,70),width=3)
def sword(d,x,y,ang,color=(225,232,245)):
    im=Image.new("RGBA",(256,256),(0,0,0,0)); dd=ImageDraw.Draw(im)
    dd.polygon([(128,18),(142,52),(136,168),(120,168),(114,52)],fill=color+(255,),outline=(90,100,130,255))
    dd.rectangle([86,166,170,182],fill=(220,170,70,255))
    dd.rectangle([120,182,136,224],fill=(110,72,44,255))
    dd.ellipse([114,218,142,246],fill=(220,170,70,255))
    return im.rotate(ang,center=(128,128),expand=False)
def make_icons():
    specs={}
    im=icon_canvas(); d=ImageDraw.Draw(im); disc(d,(96,44,58))
    im.alpha_composite(sword(d,0,0,38)); im.alpha_composite(sword(d,0,0,-38)); save_icon(im,"icon_arena.png")
    im=icon_canvas(); d=ImageDraw.Draw(im); disc(d,(84,44,96))
    for i,c in enumerate([(220,70,70),(240,200,80),(70,120,230)]):
        d.ellipse([58,150-i*34,198,196-i*34],fill=c+(255,),outline=(255,255,255,255),width=6)
    d.polygon([(128,42),(146,78),(186,82),(156,108),(166,146),(128,124),(90,146),(100,108),(70,82),(110,78)],fill=(255,220,110,255))
    save_icon(im,"icon_banker.png")
    im=icon_canvas(); d=ImageDraw.Draw(im); disc(d,(52,84,84))
    d.polygon([(52,92),(128,44),(204,92)],fill=(240,214,150,255))
    for x in (66,106,146): d.rectangle([x,104,x+24,188],fill=(238,232,216,255))
    d.rectangle([50,188,206,208],fill=(240,214,150,255))
    d.ellipse([104,118,152,166],fill=(246,200,84,255),outline=(180,130,40,255),width=5)
    save_icon(im,"icon_bank.png")
    im=icon_canvas(); d=ImageDraw.Draw(im); disc(d,(72,62,128))
    d.rounded_rectangle([78,44,178,196],38,fill=(120,100,210,255),outline=(255,225,160,255),width=6)
    d.polygon([(128,66),(146,124),(128,182),(110,124)],fill=(255,248,220,255))
    d.rectangle([52,196,204,216],fill=(240,214,150,255)); save_icon(im,"icon_temple.png")
    im=icon_canvas(); d=ImageDraw.Draw(im); disc(d,(140,74,52))
    d.polygon([(58,104),(198,104),(182,216),(74,216)],fill=(196,96,64,255),outline=(255,220,160,255))
    d.arc([86,52,170,132],180,360,fill=(255,220,160,255),width=12)
    d.ellipse([104,138,152,186],fill=(246,200,84,255)); save_icon(im,"icon_shop.png")
    im=icon_canvas(); d=ImageDraw.Draw(im); disc(d,(62,88,66))
    d.polygon([(128,38),(196,66),(188,150),(128,218),(68,150),(60,66)],fill=(150,170,190,255),outline=(255,220,160,255))
    d.polygon([(128,58),(176,78),(170,142),(128,192),(86,142),(80,78)],fill=(84,120,150,255))
    d.polygon([(128,78),(140,112),(176,114),(148,136),(158,172),(128,150),(98,172),(108,136),(80,114),(116,112)],fill=(255,220,110,255))
    save_icon(im,"icon_barracks.png")
    im=icon_canvas(); d=ImageDraw.Draw(im); disc(d,(76,116,54))
    for dx in (-42,0,42):
        d.line([(128+dx,218),(128+dx,92)],fill=(220,180,80,255),width=8)
        for i in range(5):
            y=196-i*24
            d.ellipse([128+dx-24,y-16,128+dx,y+8],fill=(246,205,90,255))
            d.ellipse([128+dx,y-16,128+dx+24,y+8],fill=(236,190,76,255))
    save_icon(im,"icon_farm.png")
    im=icon_canvas(); d=ImageDraw.Draw(im); disc(d,(42,96,140))
    d.polygon([(42,128),(118,74),(196,104),(214,128),(196,152),(118,182)],fill=(110,200,240,255),outline=(255,255,255,255))
    d.polygon([(58,128),(24,92),(30,164)],fill=(70,160,220,255))
    d.ellipse([168,112,188,132],fill=(30,50,80,255))
    d.arc([92,92,150,164],-70,70,fill=(255,255,255,220),width=6)
    save_icon(im,"icon_fishing.png")
    im=icon_canvas(); d=ImageDraw.Draw(im); disc(d,(88,70,58))
    d.line([(70,196),(168,98)],fill=(150,104,62,255),width=20)
    d.arc([52,20,226,170],200,340,fill=(205,214,228,255),width=24)
    d.polygon([(196,190),(222,146),(238,196),(214,224)],fill=(120,225,255,255),outline=(255,255,255,255))
    save_icon(im,"icon_mine.png")
    im=icon_canvas(); d=ImageDraw.Draw(im); disc(d,(128,84,44))
    d.ellipse([78,112,178,204],fill=(240,196,140,255))
    for x,y in [(62,86),(104,62),(152,62),(194,86)]:
        d.ellipse([x-24,y-28,x+24,y+28],fill=(240,196,140,255))
    save_icon(im,"icon_recruit.png")
    # zones
    im=icon_canvas(); d=ImageDraw.Draw(im); disc(d,(120,44,66))
    d.rounded_rectangle([58,58,198,198],26,fill=(250,246,238,255),outline=(190,60,70,255),width=7)
    for x,y in [(92,92),(164,92),(128,128),(92,164),(164,164)]:
        d.ellipse([x-17,y-17,x+17,y+17],fill=(190,50,66,255))
    save_icon(im,"icon_zone_gamble.png")
    im=icon_canvas(); d=ImageDraw.Draw(im); disc(d,(62,104,84))
    d.polygon([(44,122),(128,52),(212,122)],fill=(196,84,64,255))
    d.rectangle([70,118,186,208],fill=(246,226,190,255))
    d.rectangle([110,150,146,208],fill=(120,78,50,255))
    d.ellipse([168,66,196,94],fill=(255,220,110,255)); save_icon(im,"icon_zone_life.png")
    im=icon_canvas(); d=ImageDraw.Draw(im); disc(d,(96,76,48))
    d.line([(78,204),(150,112)],fill=(150,104,62,255),width=20)
    d.polygon([(118,58),(206,58),(206,104),(150,104),(150,132),(118,132)],fill=(205,214,228,255),outline=(120,130,150,255))
    save_icon(im,"icon_zone_work.png")
    # chests by grade
    grades={"small":((150,104,62),(190,190,200)),"mid":((128,80,48),(246,200,84)),
            "high":((96,64,140),(255,220,110)),"special":((70,44,110),(140,240,255))}
    for grade,(wood,metal) in grades.items():
        im=icon_canvas(); d=ImageDraw.Draw(im)
        glow(im,(128,132),105,metal,90 if grade in("high","special") else 45)
        d=ImageDraw.Draw(im)
        d.rounded_rectangle([34,104,222,214],16,fill=wood+(255,),outline=(52,36,26,255),width=7)
        d.pieslice([34,42,222,168],180,360,fill=tuple(min(255,v+24) for v in wood)+(255,),outline=(52,36,26,255),width=7)
        d.rectangle([34,128,222,146],fill=metal+(255,))
        d.rectangle([116,74,140,214],fill=metal+(255,))
        d.rounded_rectangle([104,124,152,176],10,fill=(246,214,110,255),outline=(140,100,36,255),width=5)
        d.ellipse([119,138,137,156],fill=(70,48,26,255)); d.rectangle([124,148,132,166],fill=(70,48,26,255))
        if grade=="special":
            d.polygon([(128,26),(140,58),(174,60),(148,82),(158,116),(128,96),(98,116),(108,82),(82,60),(116,58)],fill=(180,245,255,255))
        save_icon(im,f"chest_{grade}.png")

def make_cards():
    cards=[("attack",(214,74,58),"sword"),("crit_rate",(240,160,52),"star"),
           ("crit_damage",(236,84,140),"burst"),("move_speed",(84,200,150),"wind"),
           ("accuracy",(84,160,240),"target"),("defense",(110,140,200),"shield"),
           ("tenacity",(160,110,240),"gem"),("special_heal",(92,214,130),"heart"),
           ("special_cd",(120,200,240),"clock"),("special_delay",(150,130,220),"hourglass"),
           ("special_chests",(240,190,80),"chest"),("special_weather",(110,180,250),"cloud"),
           ("special_reset",(250,140,90),"cycle"),("dice",(240,220,120),"dice")]
    for cid,color,sym in cards:
        im=Image.new("RGBA",(240,336),(0,0,0,0)); d=ImageDraw.Draw(im)
        glow(im,(120,168),120,color,70); d=ImageDraw.Draw(im)
        d.rounded_rectangle([10,10,230,326],24,fill=(34,30,52,255),outline=color+(255,),width=8)
        d.rounded_rectangle([26,26,214,310],18,outline=(255,225,170,200),width=3)
        d.ellipse([48,54,192,198],fill=color+(235,),outline=(255,240,210,255),width=6)
        cx,cy=120,126
        if sym=="sword":
            d.polygon([(cx,66),(cx+14,96),(cx+8,168),(cx-8,168),(cx-14,96)],fill=(250,252,255,255))
            d.rectangle([cx-36,166,cx+36,180],fill=(90,60,30,255))
        elif sym in("star","burst"):
            pts=[]
            for i in range(16):
                r=58 if i%2==0 else 24; a=i*math.pi/8-math.pi/2
                pts.append((cx+r*math.cos(a),cy+r*math.sin(a)))
            d.polygon(pts,fill=(255,248,220,255))
        elif sym=="wind":
            for dy in (-34,0,34):
                d.arc([cx-56,cy+dy-24,cx+40,cy+dy+24],180,360,fill=(255,255,255,255),width=10)
                d.line([(cx-56,cy+dy),(cx+56,cy+dy)],fill=(255,255,255,255),width=10)
        elif sym=="target":
            for r,c in [(56,(255,255,255)),(40,(220,70,70)),(24,(255,255,255)),(11,(220,70,70))]:
                d.ellipse([cx-r,cy-r,cx+r,cy+r],fill=c+(255,))
        elif sym=="shield":
            d.polygon([(cx,62),(cx+52,84),(cx+44,150),(cx,192),(cx-44,150),(cx-52,84)],fill=(240,246,255,255))
            d.polygon([(cx,80),(cx+36,94),(cx+30,142),(cx,172),(cx-30,142),(cx-36,94)],fill=color+(255,))
        elif sym=="gem":
            d.polygon([(cx-48,96),(cx-20,66),(cx+20,66),(cx+48,96),(cx,190)],fill=(235,225,255,255))
            d.line([(cx-48,96),(cx+48,96)],fill=color+(255,),width=5)
            d.line([(cx-20,66),(cx,190)],fill=color+(255,),width=4)
            d.line([(cx+20,66),(cx,190)],fill=color+(255,),width=4)
        elif sym=="heart":
            d.polygon([(cx,188),(cx-58,122),(cx-58,88),(cx-28,66),(cx,88),(cx+28,66),(cx+58,88),(cx+58,122)],fill=(255,240,244,255))
        elif sym in("clock","hourglass","cycle"):
            d.ellipse([cx-54,cy-54,cx+54,cy+54],fill=(250,250,246,255),outline=(90,80,70,255),width=6)
            d.line([(cx,cy),(cx,cy-38)],fill=(60,60,80,255),width=8)
            d.line([(cx,cy),(cx+30,cy+16)],fill=(60,60,80,255),width=8)
        elif sym=="chest":
            d.rounded_rectangle([cx-56,cy-6,cx+56,cy+52],10,fill=(150,104,62,255))
            d.pieslice([cx-56,cy-58,cx+56,cy+34],180,360,fill=(176,126,76,255))
            d.rectangle([cx-10,cy-44,cx+10,cy+52],fill=(246,214,110,255))
        elif sym=="cloud":
            for dx,dy,r in [(-34,16,34),(0,-12,44),(38,16,34)]:
                d.ellipse([cx+dx-r,cy+dy-r,cx+dx+r,cy+dy+r],fill=(255,255,255,255))
            d.polygon([(cx+6,cy+28),(cx-16,cy+78),(cx+8,cy+78),(cx-8,cy+112),(cx+34,cy+52),(cx+12,cy+52)],fill=(255,220,90,255))
        elif sym=="dice":
            d.rounded_rectangle([cx-54,cy-54,cx+54,cy+54],20,fill=(250,246,238,255),outline=(190,60,70,255),width=6)
            for x,y in [(-28,-28),(28,-28),(0,0),(-28,28),(28,28)]:
                d.ellipse([cx+x-11,cy+y-11,cx+x+11,cy+y+11],fill=(190,50,66,255))
        for x in (44,120,196):
            d.polygon([(x,238),(x+12,262),(x,286),(x-12,262)],fill=color+(255,))
        d.rectangle([44,296,196,304],fill=(255,225,170,220))
        save_icon(im,f"card_{cid}.png")

def make_brokers():
    people=[("broker_old_chen",(238,232,220),(92,84,76),"glasses"),
            ("broker_madam_lan",(150,90,200),(246,214,196),"hat"),
            ("broker_one_eye",(70,120,200),(232,186,150),"eyepatch"),
            ("broker_twins_sister",(230,90,110),(250,222,200),"bow"),
            ("broker_skinny_monkey",(110,170,90),(226,190,152),"hood"),
            ("broker_gold_tooth",(240,190,70),(150,104,72),"gold")]
    for pid,cloth,skin,feat in people:
        im=icon_canvas(); glow(im,(128,128),105,cloth,80); d=ImageDraw.Draw(im)
        disc(d,tuple(max(0,v-70) for v in cloth))
        d.polygon([(44,238),(66,168),(190,168),(212,238)],fill=cloth+(255,))
        d.polygon([(104,170),(128,214),(152,170)],fill=(250,246,238,255))
        d.ellipse([76,52,180,168],fill=skin+(255,))
        d.arc([76,40,180,120],180,360,fill=(70,52,44,255),width=20)
        for x in (104,152):
            d.ellipse([x-7,104,x+7,118],fill=(40,32,30,255))
        d.arc([104,122,152,156],15,165,fill=(150,84,70,255),width=5)
        if feat=="glasses":
            for x in (104,152): d.ellipse([x-22,90,x+22,132],outline=(70,60,50,255),width=5)
            d.line([(126,110),(130,110)],fill=(70,60,50,255),width=5)
            d.polygon([(92,142),(164,142),(146,218),(128,232),(110,218)],fill=(244,244,240,255))
        elif feat=="hat":
            d.ellipse([52,52,204,92],fill=(128,70,180,255))
            d.rounded_rectangle([88,10,168,72],16,fill=(150,90,200,255))
            d.polygon([(168,30),(222,2),(196,58)],fill=(250,190,220,255))
            d.ellipse([150,128,176,142],fill=(210,70,90,255))
        elif feat=="eyepatch":
            d.arc([72,42,184,112],180,360,fill=(60,110,190,255),width=30)
            d.ellipse([132,90,176,132],fill=(36,32,40,255))
            d.line([(82,72),(168,124)],fill=(36,32,40,255),width=7)
        elif feat=="bow":
            for s in (-1,1):
                d.polygon([(128,44),(128+s*58,18),(128+s*58,72)],fill=(230,60,80,255))
            d.ellipse([114,32,142,60],fill=(190,40,62,255))
            for x,y in [(94,128),(104,136),(152,128),(162,136)]:
                d.ellipse([x-3,y-3,x+3,y+3],fill=(190,130,100,255))
        elif feat=="hood":
            d.arc([58,30,198,190],160,380,fill=(84,140,72,255),width=34)
            d.polygon([(104,150),(152,150),(128,196)],fill=skin+(255,))
        elif feat=="gold":
            for i,x in enumerate(range(70,190,24)):
                d.ellipse([x,176+(i%2)*26,x+22,198+(i%2)*26],fill=(250,210,90,255))
            d.rectangle([116,140,140,154],fill=(255,220,90,255),outline=(160,120,40,255),width=2)
        save_icon(im,f"{pid}.png")

if __name__=="__main__":
    for fn in [bg_town,bg_arena,bg_farm,bg_fishing,bg_mine,bg_shop,bg_bank,
               bg_temple,bg_barracks,bg_recruit,bg_banker]:
        fn()
    make_icons(); make_cards(); make_brokers()
    print("ART DONE", len(os.listdir(ROOT)))
