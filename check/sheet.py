# Flattens each state's layers (or takes whole pictures) into contact sheets.
import os, sys
from PIL import Image, ImageDraw
root = sys.argv[1]; out = root + '-sheets'; os.makedirs(out, exist_ok=True)
pics = {}
for dp, _, fs in os.walk(root):
    rel = os.path.relpath(dp, root)
    layered = {f[:-4] for f in fs if f.endswith('.png')}
    for shape in "abc":
        if f'{shape}_back' in layered:
            im = None
            for l in ('back', 'boat', 'water'):
                p = Image.open(f'{dp}/{shape}_{l}.png').convert('RGBA')
                im = p if im is None else Image.alpha_composite(im, p)
            pics.setdefault(shape, []).append((rel, im))
    for f in sorted(fs):
        if f.endswith('.png') and f[:2] not in ("a_", "b_", "c_"):
            pics.setdefault(f.split('__')[0], []).append((f[:-4].split('__')[-1], Image.open(f'{dp}/{f}').convert('RGBA')))
for name, items in pics.items():
    items.sort(key=lambda x: x[0])
    w = max(i.width for _, i in items); s = min(1, 560 / w)
    cells = [(n, i.resize((int(i.width * s), int(i.height * s)), Image.LANCZOS)) for n, i in items]
    cw = max(i.width for _, i in cells) + 10; ch = max(i.height for _, i in cells) + 26
    cols = max(1, 1700 // cw); rows = (len(cells) + cols - 1) // cols
    sheet = Image.new('RGB', (cols * cw, rows * ch), (225, 225, 230)); d = ImageDraw.Draw(sheet)
    for k, (n, i) in enumerate(cells):
        x, y = k % cols * cw + 5, k // cols * ch + 20
        d.text((x, y - 15), n, fill=(0, 0, 0)); sheet.paste(i, (x, y), i)
    sheet.save(f'{out}/{name}.webp', quality=80)
