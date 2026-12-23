# Shrinks a screenshot so it fits in the job log.
import sys
from PIL import Image
p = sys.argv[1]
im = Image.open(p).convert('RGB')
im.thumbnail((360, 800))
im.save(p[:-4] + '.jpg', quality=55)
import os
os.remove(p)
