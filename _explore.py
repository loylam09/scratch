from PIL import Image
import colorsys

im = Image.open("art/彩票背板.png").convert("RGBA")
W, H = im.size
print("backboard size", W, H, "aspect", W/H)

# downsample for robust stats
small = im.resize((W//4, H//4), Image.Resampling.BOX)
sw, sh = small.size
px = small.load()

# sample bright saturated colors
print("\n--- hue histogram (s>0.4, v>0.6) ---")
bins = [0]*36
for y in range(sh):
    for x in range(sw):
        r,g,b,a = px[x,y]
        if a < 200: continue
        h,s,v = colorsys.rgb_to_hsv(r/255,g/255,b/255)
        if s > 0.4 and v > 0.6:
            deg = h*360
            bins[int(deg//10) % 36] += 1
for i,c in enumerate(bins):
    if c > 100:
        print(f"{i*10}-{(i+1)*10}: {c}")

# detect orange panel via hue/sat/value
print("\n--- orange panel bbox (h 10-50, s>0.3, v>0.4) ---")
minx,miny,maxx,maxy = W,H,0,0
c=0
for y in range(sh):
    for x in range(sw):
        r,g,b,a = px[x,y]
        if a < 200: continue
        h,s,v = colorsys.rgb_to_hsv(r/255,g/255,b/255)
        deg = h*360
        if 10 <= deg <= 50 and s > 0.3 and v > 0.4:
            c += 1
            if x < minx: minx = x
            if x > maxx: maxx = x
            if y < miny: miny = y
            if y > maxy: maxy = y
print("panel pixels", c, "bbox", minx, miny, maxx, maxy)
print("scaled up", minx*4, miny*4, maxx*4, maxy*4)
print("size", (maxx-minx)*4, (maxy-miny)*4)

# detect white/light frame with high luminance
print("\n--- white-ish border (lum>210) ---")
for thr in [200, 220, 240]:
    minx,miny,maxx,maxy = W,H,0,0
    c=0
    for y in range(sh):
        for x in range(sw):
            r,g,b,a = px[x,y]
            if a < 200: continue
            if r>=thr and g>=thr and b>=thr:
                c += 1
                if x < minx: minx = x
                if x > maxx: maxx = x
                if y < miny: miny = y
                if y > maxy: maxy = y
    print("thr", thr, "pixels", c, "bbox", minx*4, miny*4, maxx*4, maxy*4, "size", (maxx-minx)*4, (maxy-miny)*4)

# find longest white horizontal runs per row
print("\n--- rows with long white runs (thr 220, >0.5 width) ---")
thr=220
rows=[]
for y in range(H):
    cur=0; best=0
    for x in range(W):
        r,g,b,a = im.getpixel((x,y))
        if a>200 and r>=thr and g>=thr and b>=thr:
            cur+=1; best=max(best,cur)
        else: cur=0
    if best > W*0.5:
        rows.append((y,best))
print("count", len(rows))
if rows:
    for y,b in rows[:5]: print("y",y,"run",b)
    print("...")
    for y,b in rows[-5:]: print("y",y,"run",b)

# find longest white vertical runs per col
print("\n--- cols with long white runs (thr 220, >0.3 height) ---")
cols=[]
for x in range(W):
    cur=0; best=0
    for y in range(H):
        r,g,b,a = im.getpixel((x,y))
        if a>200 and r>=thr and g>=thr and b>=thr:
            cur+=1; best=max(best,cur)
        else: cur=0
    if best > H*0.3:
        cols.append((x,best))
print("count", len(cols))
if cols:
    for x,b in cols[:5]: print("x",x,"run",b)
    print("...")
    for x,b in cols[-5:]: print("x",x,"run",b)
