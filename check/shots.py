import os, sys, glob
from PIL import Image, ImageChops, ImageDraw
d = sys.argv[1]; out = d + '-out'; os.makedirs(out, exist_ok=True)
for page in '12':
    fs = sorted(glob.glob(f'{d}/{page}__*.png')); ims = [(os.path.basename(f)[3:-4], Image.open(f).convert('RGB')) for f in fs]
    ims = [(n, i.crop((0, 0, i.width, int(i.height * .92))).resize((420, int(i.height * .92 * 420 / i.width)), Image.LANCZOS)) for n, i in ims]
    if not ims: continue
    w = sum(i.width + 8 for _, i in ims); sh = Image.new('RGB', (w, ims[0][1].height + 18), 'white'); x = 0
    for n, i in ims: ImageDraw.Draw(sh).text((x + 4, 2), n, fill='black'); sh.paste(i, (x, 18)); x += i.width + 8
    sh.save(f'{out}/page{page}.webp', quality=82)
for pre in ('m', 'back', 's'):
    fs = sorted(glob.glob(f'{d}/{pre}[0-9].png')); ims = [Image.open(f).convert('RGB') for f in fs]
    for a, b in zip(ims, ims[1:]):
        box = (0, 150, a.width, a.height - 200)
        h = ImageChops.difference(a.crop(box), b.crop(box)).convert('L').point(lambda v: 255 if v > 24 else 0)
        print(pre, 'changed px', sum(h.histogram()[255:]), 'box', h.getbbox())
    if pre == 'm' and ims:
        c = [i.crop((0, 640, i.width, 1180)).resize((540, 270), Image.LANCZOS) for i in ims]
        sh = Image.new('RGB', (1088, 278 * ((len(c) + 1) // 2)), 'white')
        for k, i in enumerate(c): sh.paste(i, (k % 2 * 548, k // 2 * 278))
        sh.save(f'{out}/motion.webp', quality=82)
