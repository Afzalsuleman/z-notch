#!/usr/bin/env python3
"""Takes a picture apart for a photo theme: scripts/scene.py <picture> <output folder>
Writes plate.jpg (the picture without its loose particles), bits.png (every particle on its own) and bits.bin (where each one belongs).
Needs numpy, scipy and opencv. FIGURE is the outline that stays whole, in 1600 x 1000 points; CHUNKS are the big pieces: x, y, radius."""
import json, struct, sys
import cv2, numpy as np
from scipy import ndimage

W, H = 1600, 1000
FIGURE = [(488,190),(496,108),(540,90),(552,20),(630,18),(640,34),(712,34),(716,86),(790,88),(790,150),(828,168),(824,222),(790,290),(850,240),(915,244),(1005,335),(1040,420),(1064,575),(1030,640),(1098,735),(1215,880),(1300,1000),(372,1000),(420,850),(468,680),(508,600),(498,520),(530,430),(528,370),(505,280)]
CHUNKS = [(1545,455,56),(1432,902,66),(262,700,50),(22,694,38),(150,965,58),(370,392,34),(366,476,28),(101,585,26),(166,670,26),(328,904,24),(60,816,20),(1580,818,26),(1452,545,19),(1518,91,20),(1411,495,17),(1516,420,16),(150,765,14),(1597,715,12)]

def main(source, out):
    I = cv2.resize(cv2.imread(source), (W, H), interpolation=cv2.INTER_AREA).astype(np.float32)
    figure = np.zeros((H, W), np.uint8); cv2.fillPoly(figure, [np.array(FIGURE)], 255); sky = figure == 0
    # What the sky looks like without anything small in it.
    u8 = I.astype(np.uint8); base = u8.copy(); cv2.fillPoly(base, [np.array(FIGURE)], (52, 62, 52)); soft = cv2.medianBlur(base, 25).astype(np.float32)
    d = np.abs(I - soft).max(axis=2); d[~sky] = 0
    # Metal is brown, embers are vivid green, dust is dark. Pale grey-green is only cloud.
    b, g, r = I[..., 0], I[..., 1], I[..., 2]; brown = r > g + 4; vivid = g - np.maximum(r, b) > 38; dark = I.max(axis=2) < soft.max(axis=2) - 15; mask = (d > 15) & (brown | vivid | dark)
    # The large pieces are darker or browner than the cloud around them.
    for x, y, z in CHUNKS:
        yy, xx = np.ogrid[:H, :W]; near = (xx - x) ** 2 + (yy - y) ** 2 <= z * z; ring = ((xx - x) ** 2 + (yy - y) ** 2 <= (z * 1.5) ** 2) & ~near & sky
        c = np.median(I[ring], axis=0); e = np.abs(I - c).max(axis=2); m = near & sky & (e > 9) & ((r > g - 3) | (I.max(axis=2) < 26)); m = ndimage.binary_closing(m, iterations=3) & near; lab, n = ndimage.label(m)
        if n: sizes = ndimage.sum(m, lab, range(1, n + 1)); mask |= ndimage.binary_fill_holes(lab == 1 + int(np.argmax(sizes)))
    grown = ndimage.binary_dilation(mask, iterations=3) & sky
    plate = cv2.inpaint(u8, grown.astype(np.uint8) * 255, 5, cv2.INPAINT_TELEA).astype(np.float32); blur = cv2.GaussianBlur(plate, (0, 0), 5); a = cv2.GaussianBlur(grown.astype(np.float32), (0, 0), 2)[..., None]; plate = plate * (1 - a) + blur * a; plate += np.random.default_rng(1).normal(0, 1.6, (H, W, 1)) * a
    # Each particle with a soft edge, its own colour brought back from the mix with the sky.
    diff = np.abs(I - plate).max(axis=2); alpha = np.clip((diff - 7) / 26, 0, 1) * grown; core = ndimage.binary_erosion(ndimage.binary_opening(mask, iterations=2), iterations=2); alpha = np.maximum(alpha, core)
    alpha[(~mask) & ~brown & ~vivid & (I.max(axis=2) > plate.max(axis=2))] = 0; lab, n = ndimage.label(alpha > 0.08); bits = []
    for i, s in enumerate(ndimage.find_objects(lab), 1):
        own = lab[s] == i; area = int(own.sum()); peak = float((alpha[s] * own).max())
        thin = max(own.shape) > 26 and area < own.size * .28; colour = I[s][own].mean(axis=0); pale = colour[1] > colour[2] + 2 and colour.max() > 70 and colour[1] - max(colour[0], colour[2]) < 30
        if area >= 3 and peak > .35 and max(own.shape) < 190 and not thin and not pale: bits.append((max(own.shape), area, i, s))
    bits.sort(key=lambda b: -b[1]); keep = np.zeros(n + 1, bool); keep[[b[2] for b in bits]] = True; lost = (lab > 0) & ~keep[lab]; plate[lost] = I[lost]
    size, x, y, row = 1024, 1, 1, 0; atlas = np.zeros((size, size, 4), np.uint8); rows = []
    for _, area, i, s in sorted(bits, key=lambda b: -(b[3][0].stop - b[3][0].start)):
        h, w = s[0].stop - s[0].start, s[1].stop - s[1].start
        if x + w + 1 > size: x, y, row = 1, y + row + 1, 0
        if y + h + 1 > size: break
        a = (alpha[s] * (lab[s] == i))[..., None]; c = np.clip((I[s] - (1 - a) * plate[s]) / np.maximum(a, .12), 0, 255); atlas[y:y+h, x:x+w] = np.concatenate([np.where(a > 0, c * a, 0), a * 255], axis=2).astype(np.uint8)
        rows.append((s[1].start, s[0].start, w, h, x, y, area, 0)); x += w + 1; row = max(row, h)
    cv2.imwrite(f'{out}/plate.jpg', np.clip(plate, 0, 255).astype(np.uint8), [cv2.IMWRITE_JPEG_QUALITY, 93]); cv2.imwrite(f'{out}/bits.png', atlas)
    open(f'{out}/bits.bin', 'wb').write(b''.join(struct.pack('<8f', *r) for r in rows)); print(len(rows), 'particles')

if __name__ == '__main__': main(sys.argv[1], sys.argv[2])
