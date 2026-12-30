#!/usr/bin/env python3
"""Takes a picture of somebody in front of a drawn circle apart, so the circle can turn: scripts/rings.py <picture> <output folder>
Writes paper.jpg (the ground outside the circle), disc.jpg (the whole circle, with the part behind the figure filled in), figure.png and face.jpg for the icons.
The centre it prints belongs into Chart.centre and the shader.
Needs numpy, scipy and opencv. FIGURE is a rough outline of the person, in points of a 1600 wide picture."""
import sys
import cv2, numpy as np
from scipy import ndimage

FIGURE = [(38,140),(62,140),(240,322),(330,325),(405,365),(520,400),(640,462),(700,395),(760,372),(845,372),(828,330),(832,235),(842,200),(835,130),(900,45),(990,8),(1080,18),(1170,75),(1215,150),(1240,250),(1195,300),(1150,330),(1145,385),(1110,410),(1085,480),(1030,530),(1055,560),(1085,610),(1075,690),(1110,770),(1220,897),(370,897),(300,700),(255,560),(180,460),(175,400),(205,365),(110,225)]
W, R = 1600, 700  # width of the picture, half the side of the disc

def centre(ink, free):
    """The point around which the lines run in circles: there the ink per radius is most uneven."""
    best = (0, 0, 0); yy, xx = np.nonzero(free); v = ink[yy, xx]
    for step, span in ((20, 120), (5, 20), (1, 5)):
        ox, oy = (870, 640) if best[0] == 0 else best[1:]
        for cx in range(ox - span, ox + span + 1, step):
            for cy in range(oy - span, oy + span + 1, step):
                r = np.hypot(xx - cx, yy - cy); k = (r > 380) & (r < 680); b = r[k].astype(int); n = np.bincount(b, minlength=700); m = np.bincount(b, v[k], minlength=700) / np.maximum(n, 1); g = n > 60
                s = float(np.std((m - ndimage.uniform_filter1d(m, 41))[g]))
                if s > best[0]: best = (s, cx, cy)
    return best

def main(source, out):
    I = cv2.imread(source); H = round(I.shape[0] * W / I.shape[1]); I = cv2.resize(I, (W, H), interpolation=cv2.INTER_CUBIC)
    # The figure: sure inside, sure outside, and a band where GrabCut decides.
    rough = np.zeros((H, W), np.uint8); cv2.fillPoly(rough, [np.array(FIGURE)], 1); inner = cv2.erode(rough, np.ones((31, 31))); outer = cv2.dilate(rough, np.ones((25, 25)))
    m = np.full((H, W), cv2.GC_BGD, np.uint8); m[outer > 0] = cv2.GC_PR_BGD; m[rough > 0] = cv2.GC_PR_FGD; m[inner > 0] = cv2.GC_FGD
    cv2.grabCut(I, m, None, np.zeros((1, 65)), np.zeros((1, 65)), 6, cv2.GC_INIT_WITH_MASK); f = (m == 1) | (m == 3)
    f = ndimage.binary_opening(f, iterations=1); lab, n = ndimage.label(f); f = lab == 1 + int(np.argmax(ndimage.sum(f, lab, range(1, n + 1)))); f = ndimage.binary_fill_holes(ndimage.binary_closing(np.pad(f, 6, mode='edge'), iterations=4)[6:-6, 6:-6])
    # The paper without lines, and the lines as a share of it.
    paper = cv2.GaussianBlur(cv2.morphologyEx(np.where(f[..., None], np.array([226, 239, 245], np.uint8), I).astype(np.uint8), cv2.MORPH_CLOSE, np.ones((25, 25))), (0, 0), 25).astype(np.float32)
    known = ~ndimage.binary_dilation(f, iterations=5); ink = 1 - I.astype(np.float32).mean(axis=2) / paper.mean(axis=2); s, cx, cy = centre(np.clip(ink, 0, 1), known); print('centre', cx, cy)
    # The disc in polar form: an angle nobody can see takes over the lines of one that can be seen, at the same radius.
    A = 4096; a = np.arange(A) / A * 2 * np.pi; r = np.arange(R + 40); mx = (cx + np.cos(a)[:, None] * r).astype(np.float32); my = (cy + np.sin(a)[:, None] * r).astype(np.float32)
    share = np.clip(I.astype(np.float32) / paper, 0, 1.06); polar = cv2.remap(share, mx, my, cv2.INTER_CUBIC, borderValue=(1, 1, 1)); ok = cv2.remap(known.astype(np.float32), mx, my, cv2.INTER_LINEAR, borderValue=0) > .98
    fill = polar.copy(); have = ok.copy(); soft = np.where(ok, 1., 0.).astype(np.float32)
    for turn in [.5, .25, .75, .125, .375, .625, .875] + [k / 16 for k in range(1, 16, 2)] + [k / 64 for k in range(1, 64)]:
        d = int(turn * A); other, seen = np.roll(polar, d, axis=0), np.roll(ok, d, axis=0); new = seen & ~have; fill[new] = other[new]; have |= new
    print('still empty from the centre to radius', int(np.max(np.nonzero(~have.all(axis=0))[0], initial=0))); fill[~have] = 1
    yy, xx = np.mgrid[-R:R, -R:R].astype(np.float32); rr = np.hypot(xx, yy); disc = cv2.remap(fill, rr, ((np.arctan2(yy, xx) / (2 * np.pi)) % 1 * A).astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_WRAP)
    ground = np.where(known[..., None], share, 1)
    fine = f.astype(np.float32); alpha = np.clip(cv2.GaussianBlur(fine, (0, 0), 1.3) * 1.5 - .35, 0, 1)[..., None]
    cv2.imwrite(f'{out}/paper.jpg', np.clip(ground * 240, 0, 255).astype(np.uint8), [cv2.IMWRITE_JPEG_QUALITY, 92]); cv2.imwrite(f'{out}/disc.jpg', np.clip(disc * 240, 0, 255).astype(np.uint8), [cv2.IMWRITE_JPEG_QUALITY, 92])
    cv2.imwrite(f'{out}/figure.png', np.concatenate([I * alpha, alpha * 255], axis=2).astype(np.uint8)); cv2.imwrite(f'{out}/face.jpg', I[0:470, 800:1270], [cv2.IMWRITE_JPEG_QUALITY, 93])

if __name__ == '__main__': main(sys.argv[1], sys.argv[2])
