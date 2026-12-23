#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""NamiMusic 试听专辑《三幕风景》三张封面生成脚本。

全部画面由 numpy + Pillow 程序化绘制（原创艺术插画/摄影感合成），
输出 900×900 JPG 到 Demo 目录：
  coast-sunset.jpg   海岸日落（暖调）
  night-tram.jpg     雨夜电车（冷调霓虹）
  valley-morning.jpg 雾谷晨光（柔和晨雾）

用法: python3 build_covers.py [1|2|3|all]
"""
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W = H = 900
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "Demo")
SERIF = "/system/fonts/NotoSerifCJK-Regular.ttc"
SANS = "/system/fonts/NotoSansCJK-Regular.ttc"
SC = 2  # TTC 中简体中文字形索引

yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)


# --------------------------------------------------------------------------
# 基础工具
# --------------------------------------------------------------------------
def clip01(a):
    return np.clip(a, 0.0, 1.0)


def screen(img, add):
    return 1.0 - (1.0 - clip01(img)) * (1.0 - clip01(add))


def over(img, color, alpha):
    c = np.asarray(color, np.float32) / 255.0 if np.max(color) > 1.0 else np.asarray(color, np.float32)
    a = np.clip(alpha, 0, 1)[..., None]
    return img * (1 - a) + c * a


def vgrad(stops):
    ys = np.linspace(0, 1, H, dtype=np.float32)
    out = np.zeros((H, W, 3), dtype=np.float32)
    for i in range(len(stops) - 1):
        p0, c0 = stops[i]
        p1, c1 = stops[i + 1]
        c0 = np.asarray(c0, np.float32) / 255.0
        c1 = np.asarray(c1, np.float32) / 255.0
        m = (ys >= p0) & (ys <= p1)
        if p1 <= p0:
            continue
        f = ((ys[m] - p0) / (p1 - p0))[:, None, None]
        out[m] = c0[None, None, :] * (1 - f) + c1[None, None, :] * f
    return out


def radial(cx, cy, rx, ry=None, power=2.0):
    if ry is None:
        ry = rx
    d = np.sqrt(((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2)
    return np.exp(-(d ** power)).astype(np.float32)


def gblur(a, sigma):
    """FFT 高斯模糊，支持 HxW 或 HxWx3 浮点数组。"""
    if sigma <= 0:
        return a
    squeeze = a.ndim == 2
    if squeeze:
        a = a[..., None]
    h, w = a.shape[:2]
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.rfftfreq(w)[None, :]
    G = np.exp(-2.0 * (np.pi * sigma) ** 2 * (fx ** 2 + fy ** 2)).astype(np.float32)
    out = np.empty_like(a)
    for c in range(a.shape[2]):
        F = np.fft.rfft2(a[..., c])
        out[..., c] = np.fft.irfft2(F * G, s=(h, w))
    return out[..., 0] if squeeze else out


def vnoise2(cx, cy, octaves=4, seed=0, persistence=0.5):
    rng = np.random.default_rng(seed)
    total = np.zeros((H, W), np.float32)
    amp = 1.0
    norm = 0.0
    sx, sy = float(cx), float(cy)
    for _ in range(octaves):
        gw = max(2, int(W / sx))
        gh = max(2, int(H / sy))
        g = rng.random((gh, gw)).astype(np.float32)
        im = Image.fromarray(g).resize((W, H), Image.BICUBIC)
        total += np.asarray(im, np.float32) * amp
        norm += amp
        amp *= persistence
        sx = max(2.0, sx / 2)
        sy = max(2.0, sy / 2)
    return total / norm


def layer(fn, blur=0.0):
    """在 2x 画布上用 PIL 绘制 RGBA 图层，缩回 900 并返回浮点 RGBA。"""
    S = 2
    im = Image.new("RGBA", (W * S, H * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    fn(d, S)
    im = im.resize((W, H), Image.LANCZOS)
    a = np.asarray(im, np.float32) / 255.0
    if blur > 0:
        a = gblur(a, blur)
    return a


def over_rgba(img, lay):
    a = np.clip(lay[..., 3:4], 0, 1)
    return img * (1 - a) + lay[..., :3] * a


def mask_layer(fn, blur=0.0):
    S = 2
    im = Image.new("L", (W * S, H * S), 0)
    d = ImageDraw.Draw(im)
    fn(d, S)
    im = im.resize((W, H), Image.LANCZOS)
    m = np.asarray(im, np.float32) / 255.0
    if blur > 0:
        m = gblur(m, blur)
    return m


def add_text(img, title, sub, color=(255, 244, 228), alpha_title=0.93, alpha_sub=0.62, x=62):
    pil = Image.fromarray((clip01(img) * 255).astype(np.uint8))
    draw = ImageDraw.Draw(pil, "RGBA")
    ft = ImageFont.truetype(SERIF, 46, index=SC)
    fs = ImageFont.truetype(SANS, 15, index=SC)
    yb = H - 62 - 46 - 30
    # 细线
    draw.line([(x, yb - 24), (x + 30, yb - 24)], fill=color + (int(255 * 0.55),), width=2)
    # 文字阴影 + 正文
    draw.text((x + 1, yb + 2), title, font=ft, fill=(0, 0, 0, 70))
    draw.text((x, yb), title, font=ft, fill=color + (int(255 * alpha_title),))
    sx = x
    sy = yb + 64
    for ch in sub:
        draw.text((sx + 1, sy + 1), ch, font=fs, fill=(0, 0, 0, 60))
        draw.text((sx, sy), ch, font=fs, fill=color + (int(255 * alpha_sub),))
        sx += draw.textlength(ch, font=fs) + 3.6
    return np.asarray(pil, np.float32) / 255.0


def grain_vignette(img, grain=0.018, vig=0.28, seed=1):
    vg = radial(W / 2, H * 0.52, W * 0.80, W * 0.80, 2.4)
    img = img * (1 - vig * (1 - vg))[..., None]
    rng = np.random.default_rng(seed)
    g = gblur(rng.standard_normal((H, W)).astype(np.float32), 0.55)
    return clip01(img + g[..., None] * grain)


def save(img, name, quality=93):
    path = os.path.join(OUT, name)
    im = Image.fromarray((clip01(img) * 255 + 0.5).astype(np.uint8))
    im.save(path, "JPEG", quality=quality, optimize=True, progressive=True)
    print("saved", path, im.size, os.path.getsize(path))


# --------------------------------------------------------------------------
# 封面 1 · 海岸日落
# --------------------------------------------------------------------------
def cover1():
    horizon = 0.60 * H
    sx, sy = 0.62 * W, 0.545 * H

    img = vgrad([(0.0, (20, 18, 52)), (0.16, (46, 32, 78)), (0.32, (104, 52, 88)),
                 (0.45, (186, 80, 72)), (0.545, (240, 128, 66)), (0.595, (255, 196, 116)),
                 (0.602, (255, 214, 140)), (1.0, (255, 214, 140))])
    sea = vgrad([(0.60, (206, 108, 84)), (0.66, (132, 74, 98)), (0.78, (58, 44, 86)),
                 (0.90, (22, 24, 56)), (1.0, (10, 12, 32))])
    below = yy >= horizon
    img = np.where(below[..., None], sea, img)

    # 天空暖光
    img = screen(img, np.array([255, 140, 80], np.float32) / 255 * (radial(sx, sy, 430, 300, 1.5) * 0.52)[..., None])
    img = screen(img, np.array([255, 190, 110], np.float32) / 255 * (radial(sx, sy, 185, 125, 1.6) * 0.72)[..., None])

    # 云层（受光暖色 / 背光暗紫）
    n1 = vnoise2(280, 95, 5, seed=3)
    n2 = vnoise2(130, 42, 4, seed=4)
    band = clip01((yy / H - 0.05) / 0.10) * clip01((0.585 - yy / H) / 0.055)
    cm = clip01((n1 * 0.72 + n2 * 0.28 - 0.47) * 2.7) * band
    cm = gblur(cm, 2.0)
    lit = clip01(radial(sx, sy, 340, 240, 1.4) * 1.15 + (yy / H - 0.10) * 0.55)
    c_dark = np.array([58, 38, 72], np.float32) / 255
    c_warm = np.array([255, 150, 92], np.float32) / 255
    ccol = c_dark[None, None, :] * (1 - lit[..., None]) + c_warm[None, None, :] * lit[..., None]
    img = img * (1 - (cm * 0.82)[..., None]) + ccol * (cm * 0.82)[..., None]

    # 太阳
    disc = clip01((radial(sx, sy, 46, 46, 2.8) - 0.22) * 1.8)
    img = screen(img, np.array([255, 246, 214], np.float32) / 255 * (disc * 0.95)[..., None])
    fl = np.exp(-((xx - sx) / 330) ** 2) * np.exp(-((yy - sy) / 10) ** 2)
    img = screen(img, np.array([255, 200, 140], np.float32) / 255 * (fl * 0.5)[..., None])

    # 海面波纹
    w1 = vnoise2(70, 2.6, 4, seed=5)
    w2 = vnoise2(30, 1.6, 3, seed=6)
    seam = (yy >= horizon).astype(np.float32)
    mod = 1 + (w1 - 0.5) * 0.34 * seam + (w2 - 0.5) * 0.18 * seam
    img = clip01(img * mod[..., None])

    # 落日倒影光柱
    colw = np.maximum(70 + (yy - horizon) * 0.35, 30.0)
    col = np.exp(-((xx - sx) / colw) ** 2) * seam * np.exp(-(yy - horizon) / (0.26 * H))
    streak = clip01((w1 * 0.65 + w2 * 0.35 - 0.38) * 3.0)
    refl = col * (0.35 + 0.9 * streak)
    img = screen(img, np.array([255, 176, 100], np.float32) / 255 * (refl * 0.9)[..., None])
    gl = col * clip01((w2 - 0.62) * 6.0)
    img = screen(img, np.array([255, 236, 190], np.float32) / 255 * (gl * 0.8)[..., None])

    # 海平线亮边
    hl = np.exp(-((yy - horizon) / 4.5) ** 2) * np.exp(-((xx - sx) / 520) ** 2)
    img = screen(img, np.array([255, 214, 150], np.float32) / 255 * (hl * 0.55)[..., None])

    # 左侧岬角剪影 + 灯塔
    def cliff(d, S):
        pts = [(0, 0.606), (0, 0.505), (0.05, 0.497), (0.10, 0.504), (0.16, 0.521),
               (0.22, 0.544), (0.29, 0.571), (0.36, 0.591), (0.42, 0.607)]
        d.polygon([(x * W * S, y * H * S) for x, y in pts], fill=255)
        # 灯塔
        lx, ly = 0.095 * W, 0.488 * H
        d.rectangle([(lx - 3.5) * S, (ly + 4) * S, (lx + 3.5) * S, (ly + 26) * S], fill=255)
        d.rectangle([(lx - 5.5) * S, (ly - 2) * S, (lx + 5.5) * S, (ly + 6) * S], fill=255)
        d.polygon([((lx - 6) * S, (ly - 2) * S), ((lx + 6) * S, (ly - 2) * S), (lx * S, (ly - 12) * S)], fill=255)

    hm = mask_layer(cliff, 0.6)
    img = img * (1 - hm[..., None]) + np.array([22, 15, 30], np.float32) / 255 * hm[..., None]
    img = screen(img, np.array([255, 140, 80], np.float32) / 255 * (hm * radial(sx, sy, 420, 300, 1.6) * 0.28)[..., None])
    # 灯塔灯光
    lx, ly = 0.095 * W, 0.486 * H
    img = screen(img, np.array([255, 232, 172], np.float32) / 255 * (radial(lx, ly, 12, 12, 2.4) * 0.95)[..., None])
    img = screen(img, np.array([255, 180, 110], np.float32) / 255 * (radial(lx, ly, 64, 64, 1.5) * 0.35)[..., None])

    # 海鸟
    def birds(d, S):
        for (bx, by, s) in ((0.33, 0.27, 11), (0.37, 0.24, 8), (0.41, 0.29, 9), (0.30, 0.31, 7), (0.45, 0.26, 6)):
            x, y = bx * W * S, by * H * S
            d.arc([x - s * S, y - s * S * 0.7, x, y + s * S * 0.2], 200, 340, fill=255, width=2 * S)
            d.arc([x, y - s * S * 0.7, x + s * S, y + s * S * 0.2], 200, 340, fill=255, width=2 * S)

    bm = mask_layer(birds, 0.3)
    img = img * (1 - bm[..., None] * 0.75) + np.array([28, 20, 36], np.float32) / 255 * bm[..., None] * 0.75

    # 前景湿沙与浪沫
    sand_y = 0.872 * H
    sand = vgrad([(0.872, (64, 38, 48)), (0.93, (34, 22, 36)), (1.0, (16, 12, 26))])
    sm = clip01((yy - sand_y) / 6.0)
    img = img * (1 - sm[..., None]) + sand * sm[..., None]
    edge = sand_y + np.sin(xx[0] / 58.0) * 5 + (vnoise2(60, 10, 2, seed=8)[0] - 0.5) * 14
    foam = np.exp(-((yy - edge[None, :]) / 4.0) ** 2) * (0.45 + 0.55 * vnoise2(20, 4, 3, seed=9))
    img = screen(img, np.array([255, 225, 195], np.float32) / 255 * (foam * 0.55)[..., None])
    sref = np.exp(-((xx - sx) / 110) ** 2) * (yy > sand_y) * 0.5 * (0.5 + 0.5 * w1)
    img = screen(img, np.array([255, 150, 90], np.float32) / 255 * (sref * 0.3)[..., None])

    # 镜头光斑
    for (fx, fy, fr, col, al) in ((0.47, 0.68, 26, (255, 150, 90), 0.08), (0.36, 0.77, 44, (255, 120, 160), 0.05),
                                  (0.26, 0.87, 18, (120, 200, 255), 0.07), (0.72, 0.44, 16, (255, 220, 150), 0.10)):
        img = screen(img, np.array(col, np.float32) / 255 * (radial(fx * W, fy * H, fr, fr, 2.0) * al)[..., None])

    img = grain_vignette(img, grain=0.018, vig=0.30, seed=77)
    img = add_text(img, "海岸日落", "NAMI STUDIO   ·   三幕风景")
    save(img, "coast-sunset.jpg")


# --------------------------------------------------------------------------
# 封面 2 · 雨夜电车
# --------------------------------------------------------------------------
def cover2():
    street = 0.66 * H
    img = vgrad([(0.0, (5, 8, 22)), (0.30, (10, 20, 40)), (0.55, (16, 32, 52)),
                 (0.66, (9, 16, 28)), (1.0, (3, 6, 14))])
    img = screen(img, np.array([30, 70, 110], np.float32) / 255 * (radial(W * 0.5, street, 620, 260, 1.6) * 0.35)[..., None])

    # 远景楼群
    def far(d, S):
        rng = np.random.default_rng(5)
        x = 0
        while x < W:
            bw = int(rng.integers(30, 78))
            bh = int(rng.integers(95, 250))
            top = street - bh
            d.rectangle([x * S, top * S, (x + bw) * S, (street + 6) * S], fill=(16, 28, 46, 255))
            for wy in range(int(top) + 10, int(street) - 12, 14):
                for wx in range(int(x) + 7, int(x + bw) - 7, 11):
                    if rng.random() < 0.25:
                        col = (255, 205, 130, 185) if rng.random() < 0.75 else (140, 210, 255, 140)
                        d.rectangle([wx * S, wy * S, (wx + 5) * S, (wy + 7) * S], fill=col)
            x += bw + int(rng.integers(0, 6))

    img = over_rgba(img, layer(far, 1.0))

    # 近景楼群
    def near(d, S):
        rng = np.random.default_rng(15)
        for x0, x1, top in ((0.0, 0.13, 0.30), (0.0, 0.085, 0.20), (0.66, 0.88, 0.27), (0.78, 1.0, 0.34)):
            d.rectangle([x0 * W * S, top * H * S, x1 * W * S, street * S], fill=(8, 16, 28, 255))
            for wy in range(int(top * H) + 14, int(street) - 14, 17):
                for wx in range(int(x0 * W) + 10, int(x1 * W) - 10, 14):
                    if rng.random() < 0.22:
                        d.rectangle([wx * S, wy * S, (wx + 6) * S, (wy + 8) * S],
                                    fill=(255, 196, 120, 150) if rng.random() < 0.8 else (120, 200, 255, 120))

    img = over_rgba(img, layer(near, 0.8))

    # 霓虹招牌「夜行」
    def neon(d, S):
        x0, y0, x1, y1 = 0.030 * W, 0.195 * H, 0.108 * W, 0.40 * H
        d.rounded_rectangle([x0 * S, y0 * S, x1 * S, y1 * S], radius=7 * S, fill=(36, 12, 20, 235))
        d.rounded_rectangle([x0 * S, y0 * S, x1 * S, y1 * S], radius=7 * S, outline=(255, 110, 96, 255), width=2 * S)
        f = ImageFont.truetype(SERIF, 42 * S, index=SC)
        cx = (x0 + x1) / 2 * S
        d.text((cx, (y0 + 34) * S), "夜", font=f, fill=(255, 150, 130, 255), anchor="mm")
        d.text((cx, (y0 + 110) * S), "行", font=f, fill=(255, 150, 130, 255), anchor="mm")

    img = over_rgba(img, layer(neon, 0.7))
    img = screen(img, np.array([255, 90, 80], np.float32) / 255 * (radial(0.069 * W, 0.30 * H, 90, 130, 1.5) * 0.28)[..., None])

    # 散景光斑
    rng = np.random.default_rng(21)
    bok = np.zeros((H, W, 3), np.float32)
    cols = [(255, 170, 80), (255, 90, 70), (90, 200, 255), (255, 235, 200), (255, 130, 60)]
    for _ in range(64):
        bx = rng.uniform(0, W)
        by = rng.uniform(0.40, 0.655) * H
        r = rng.uniform(5, 24)
        c = np.array(cols[int(rng.integers(0, len(cols)))], np.float32) / 255
        bok += radial(bx, by, r, r, 2.0)[..., None] * c * rng.uniform(0.10, 0.30)
    img = screen(img, clip01(bok))

    # 电车
    bx0, bx1 = 0.13 * W, 0.63 * W
    by0, by1 = 0.445 * H, 0.655 * H
    nwin = 6
    wgap = 16.0
    ww = (bx1 - bx0 - 30 - (nwin - 1) * wgap) / nwin

    def tram(d, S):
        # 车底阴影
        d.ellipse([(bx0 + 20) * S, (by1 - 8) * S, (bx1 - 10) * S, (by1 + 16) * S], fill=(0, 0, 0, 130))
        # 车体
        d.rounded_rectangle([bx0 * S, by0 * S, bx1 * S, by1 * S], radius=20 * S, fill=(18, 30, 44, 255))
        d.rounded_rectangle([(bx0 + 10) * S, (by0 - 10) * S, (bx1 - 10) * S, (by0 + 16) * S], radius=10 * S, fill=(26, 42, 58, 255))
        d.rectangle([bx0 * S, (by1 - 36) * S, bx1 * S, (by1 - 28) * S], fill=(214, 170, 92, 220))
        for i in range(nwin):
            wx0 = bx0 + 15 + i * (ww + wgap)
            wy0 = by0 + 26
            wy1 = by1 - 56
            d.rounded_rectangle([wx0 * S, wy0 * S, (wx0 + ww) * S, wy1 * S], radius=6 * S, fill=(238, 192, 122, 255))
            d.rounded_rectangle([(wx0 + 6) * S, (wy0 + 8) * S, (wx0 + ww - 6) * S, (wy1 - 8) * S], radius=4 * S, fill=(250, 216, 150, 255))
            # 竖框
            mx = wx0 + ww / 2
            d.rectangle([(mx - 1.4) * S, (wy0 + 3) * S, (mx + 1.4) * S, (wy1 - 3) * S], fill=(40, 56, 72, 255))
        for i in (2, 4):
            dx = bx0 + 15 + i * (ww + wgap) + ww * 0.25
            d.rectangle([dx * S, (by0 + 26) * S, (dx + ww * 0.5) * S, (by1 - 20) * S], fill=(24, 40, 56, 255))
        # 车头斜窗
        d.polygon([(bx1 - 16) * S, by0 * S, bx1 * S, (by0 + 36) * S, bx1 * S, by1 * S, (bx1 - 16) * S, by1 * S], fill=(22, 36, 52, 255))
        d.polygon([(bx1 - 15) * S, (by0 + 24) * S, (bx1 - 4) * S, (by0 + 46) * S, (bx1 - 4) * S, (by0 + 120) * S, (bx1 - 15) * S, (by0 + 120) * S], fill=(255, 214, 140, 230))
        # 前灯 / 尾灯
        d.ellipse([(bx1 - 26) * S, (by0 + 128) * S, (bx1 - 8) * S, (by0 + 146) * S], fill=(255, 248, 220, 255))
        d.ellipse([(bx0 + 4) * S, (by0 + 128) * S, (bx0 + 16) * S, (by0 + 140) * S], fill=(255, 90, 80, 255))
        # 车轮
        for wx in (bx0 + 70, bx1 - 110):
            d.ellipse([wx * S, (by1 - 4) * S, (wx + 46) * S, (by1 + 42) * S], fill=(8, 14, 24, 255))
            d.ellipse([(wx + 13) * S, (by1 + 9) * S, (wx + 33) * S, (by1 + 29) * S], fill=(30, 44, 60, 255))
        # 受电弓与架空线
        cx = (bx0 + bx1) / 2
        d.line([(cx - 40) * S, (by0 - 10) * S, cx * S, (by0 - 58) * S], fill=(30, 46, 62, 255), width=3 * S)
        d.line([(cx + 40) * S, (by0 - 10) * S, cx * S, (by0 - 58) * S], fill=(30, 46, 62, 255), width=3 * S)
        d.line([(cx - 56) * S, (by0 - 58) * S, (cx + 56) * S, (by0 - 58) * S], fill=(40, 60, 80, 255), width=3 * S)
        d.line([0, (by0 - 58) * S, W * S, (by0 - 58) * S], fill=(40, 60, 80, 170), width=2 * S)
        for px in (0.07 * W, 0.90 * W):
            d.line([px * S, (by0 - 72) * S, px * S, street * S], fill=(22, 36, 52, 235), width=5 * S)

    img = over_rgba(img, layer(tram, 0.5))
    # 车灯与车窗光晕
    img = screen(img, np.array([255, 236, 190], np.float32) / 255 * (radial(bx1 - 16, by0 + 137, 24, 24, 2.2) * 0.9)[..., None])
    img = screen(img, np.array([255, 190, 120], np.float32) / 255 * (radial(bx1 - 16, by0 + 137, 120, 120, 1.5) * 0.42)[..., None])
    img = screen(img, np.array([255, 90, 80], np.float32) / 255 * (radial(bx0 + 10, by0 + 134, 60, 60, 1.6) * 0.32)[..., None])
    # 车窗溢出暖光
    for i in range(nwin):
        wx0 = bx0 + 15 + i * (ww + wgap)
        img = screen(img, np.array([255, 190, 110], np.float32) / 255 *
                     (radial(wx0 + ww / 2, (by0 + by1) / 2 - 12, 70, 52, 1.6) * 0.10)[..., None])

    # 湿路面倒影（把街景上方翻转、模糊、拉丝）
    band = img[int(0.36 * H):int(street)].copy()
    bimg = Image.fromarray((clip01(band) * 255).astype(np.uint8)).transpose(Image.FLIP_TOP_BOTTOM)
    bh = int(0.32 * H)
    bimg = bimg.resize((W, bh), Image.BILINEAR)
    rb = np.asarray(bimg, np.float32) / 255.0
    rb = gblur(rb, 5.0)
    ripple = vnoise2(70, 2.2, 3, seed=44)[:bh]
    rb *= (0.62 + 0.55 * ripple)[..., None]
    fade = np.linspace(1.0, 0.10, bh, dtype=np.float32)[:, None]
    rb *= fade[..., None]
    y0 = int(street)
    hh = min(bh, H - y0)
    img[y0:y0 + hh] = screen(img[y0:y0 + hh], clip01(rb[:hh] * 0.62))

    # 路面积水高光
    puddle = (vnoise2(120, 14, 3, seed=45) > 0.55).astype(np.float32) * (yy > street)
    puddle = gblur(puddle, 4.0)
    img = screen(img, np.array([255, 190, 130], np.float32) / 255 * (puddle * 0.12)[..., None])

    # 雨丝
    def rain(d, S):
        rng = np.random.default_rng(33)
        for _ in range(1500):
            x = rng.uniform(-40, W)
            y = rng.uniform(-20, H)
            ln = rng.uniform(16, 50)
            a = int(rng.integers(8, 34))
            d.line([x * S, y * S, (x - ln * 0.22) * S, (y + ln) * S], fill=(205, 228, 255, a), width=S)

    rl = layer(rain, 0.35)
    img = screen(img, rl[..., :3] * rl[..., 3:4] * 1.1)

    # 地面雨滴涟漪
    def rings(d, S):
        rng = np.random.default_rng(55)
        for _ in range(26):
            cx0 = rng.uniform(0.05, 0.95) * W
            cy0 = rng.uniform(0.72, 0.95) * H
            r = rng.uniform(6, 22)
            d.ellipse([(cx0 - r) * S, (cy0 - r * 0.32) * S, (cx0 + r) * S, (cy0 + r * 0.32) * S],
                      outline=(190, 220, 255, 40), width=S)

    img = screen(img, layer(rings, 0.4)[..., :3] * layer(rings, 0.4)[..., 3:4])

    img = grain_vignette(img, grain=0.020, vig=0.34, seed=88)
    img = add_text(img, "雨夜电车", "NAMI STUDIO   ·   三幕风景")
    save(img, "night-tram.jpg")


# --------------------------------------------------------------------------
# 封面 3 · 雾谷晨光
# --------------------------------------------------------------------------
def cover3():
    sx, sy = 0.63 * W, 0.385 * H
    img = vgrad([(0.0, (168, 198, 212)), (0.16, (206, 222, 222)), (0.30, (238, 228, 204)),
                 (0.40, (250, 224, 178)), (0.46, (252, 226, 182)), (0.60, (250, 230, 196)), (1.0, (250, 230, 196))])
    img = screen(img, np.array([255, 238, 200], np.float32) / 255 * (radial(sx, sy, 300, 240, 1.5) * 0.75)[..., None])
    core = radial(sx, sy, 46, 46, 2.6)
    img = screen(img, np.array([255, 250, 232], np.float32) / 255 * (clip01((core - 0.2) * 1.7) * 0.95)[..., None])

    # 晨光光束
    rays = np.zeros((H, W), np.float32)
    rng = np.random.default_rng(9)
    dx = xx - sx
    dy = yy - sy
    dist = np.sqrt(dx * dx + dy * dy) + 1e-3
    ang = np.arctan2(dy, dx)
    for _ in range(16):
        a0 = rng.uniform(0.12, 0.88) * np.pi
        spread = rng.uniform(0.02, 0.05)
        m = np.exp(-((ang - a0) / spread) ** 2) * np.exp(-dist / (0.55 * H)) * (dy > 0)
        rays += m * rng.uniform(0.4, 1.0)
    rays = gblur(rays, 3.0)
    img = screen(img, np.array([255, 238, 200], np.float32) / 255 * (clip01(rays) * 0.22)[..., None])

    # 层叠山脊 + 雾带
    def ridge_y(base, amp, seed, freq=1.0):
        r = np.random.default_rng(seed)
        x = np.arange(W) / W
        y = np.zeros(W)
        for k, a in ((1, 1.0), (2, 0.45), (3, 0.25), (5, 0.12), (8, 0.06)):
            y += a * np.sin(2 * np.pi * (k * freq * x + r.uniform(0, 1)))
        y = y / (np.abs(y).max() + 1e-9)
        return base * H + y * amp * H

    layers = [
        (0.435, 0.030, (196, 210, 212), 1, 0.7),
        (0.480, 0.034, (168, 190, 190), 2, 0.9),
        (0.535, 0.040, (128, 158, 156), 3, 1.0),
        (0.605, 0.046, (86, 122, 118), 4, 1.1),
        (0.700, 0.052, (48, 82, 78), 5, 1.2),
    ]
    for i, (base, amp, col, seed, freq) in enumerate(layers):
        ry = ridge_y(base, amp, seed, freq)
        mask = clip01((yy - ry[None, :]) / 1.6 + 0.5)
        c = np.array(col, np.float32) / 255
        depth = clip01((yy - ry[None, :]) / (0.16 * H))
        shade = c[None, None, :] * (1 - 0.16 * depth[..., None])
        img = img * (1 - mask[..., None]) + shade * mask[..., None]
        # 雾带
        mist = np.exp(-((yy - (base * H + amp * H * 0.35)) / (0.030 * H)) ** 2) * \
            (0.45 + 0.55 * vnoise2(120, 16, 3, seed=10 + seed))
        img = img * (1 - (mist * 0.5)[..., None]) + np.array([246, 244, 232], np.float32) / 255 * (mist * 0.5)[..., None]

    # 谷底湖面
    lake_y = 0.790 * H
    band = img[int(0.50 * H):int(lake_y)].copy()
    bimg = Image.fromarray((clip01(band) * 255).astype(np.uint8)).transpose(Image.FLIP_TOP_BOTTOM)
    bh = int(0.115 * H)
    bimg = bimg.resize((W, bh), Image.BILINEAR)
    rb = gblur(np.asarray(bimg, np.float32) / 255.0, 4.0)
    rb *= (0.72 + 0.3 * vnoise2(90, 2.0, 3, seed=60)[:bh])[..., None]
    y0 = int(lake_y)
    hh = min(bh, H - y0)
    fade = np.linspace(0.85, 0.35, hh, dtype=np.float32)[:, None, None]
    img[y0:y0 + hh] = img[y0:y0 + hh] * (1 - fade * 0.55) + rb[:hh] * fade * 0.55
    # 湖面太阳光柱
    lake_mask = (yy >= lake_y).astype(np.float32)
    lcol = np.exp(-((xx - sx) / np.maximum(60 + (yy - lake_y) * 0.4, 30.0)) ** 2) * lake_mask * np.exp(-(yy - lake_y) / (0.10 * H))
    lrip = clip01((vnoise2(90, 2.2, 3, seed=61) - 0.42) * 3.2)
    img = screen(img, np.array([255, 232, 190], np.float32) / 255 * (lcol * (0.35 + 0.8 * lrip) * 0.7)[..., None])

    # 湖面小舟
    def boat(d, S):
        bx, by = 0.42 * W, 0.842 * H
        d.polygon([(bx - 22) * S, by * S, (bx + 24) * S, by * S, (bx + 16) * S, (by + 8) * S, (bx - 15) * S, (by + 8) * S],
                  fill=(30, 52, 50, 255))
        d.line([(bx - 2) * S, by * S, (bx - 2) * S, (by - 16) * S], fill=(30, 52, 50, 255), width=2 * S)
        d.ellipse([(bx - 5) * S, (by - 22) * S, (bx + 1) * S, (by - 16) * S], fill=(30, 52, 50, 255))

    img = over_rgba(img, layer(boat, 0.6))

    # 前景松林
    def pines(d, S):
        rng = np.random.default_rng(71)
        for side in (0, 1):
            for _ in range(7):
                if side == 0:
                    x = rng.uniform(0.015, 0.27) * W
                else:
                    x = rng.uniform(0.75, 0.985) * W
                base_y = 0.97 * H
                h = rng.uniform(0.15, 0.26) * H
                w = h * rng.uniform(0.26, 0.36)
                col = (16, 38, 36, 255)
                d.rectangle([(x - 3) * S, (base_y - h * 0.25) * S, (x + 3) * S, base_y * S], fill=col)
                tiers = 5
                for t in range(tiers):
                    ty = base_y - h * (0.18 + 0.82 * t / tiers)
                    tw = w * (1.0 - 0.62 * t / tiers)
                    th = h * 0.26
                    d.polygon([((x - tw) * S, (ty + th) * S), ((x + tw) * S, (ty + th) * S), (x * S, (ty - th * 0.35) * S)], fill=col)

    img = over_rgba(img, layer(pines, 0.6))

    # 飞鸟
    def birds(d, S):
        for (bx, by, s) in ((0.47, 0.26, 9), (0.52, 0.23, 7), (0.56, 0.28, 8), (0.72, 0.24, 7), (0.77, 0.29, 6), (0.44, 0.31, 6)):
            x, y = bx * W * S, by * H * S
            d.arc([x - s * S, y - s * S * 0.7, x, y + s * S * 0.2], 200, 340, fill=255, width=2 * S)
            d.arc([x, y - s * S * 0.7, x + s * S, y + s * S * 0.2], 200, 340, fill=255, width=2 * S)

    bm = mask_layer(birds, 0.3)
    img = img * (1 - bm[..., None] * 0.7) + np.array([40, 56, 54], np.float32) / 255 * bm[..., None] * 0.7

    img = grain_vignette(img, grain=0.016, vig=0.20, seed=99)
    img = add_text(img, "雾谷晨光", "NAMI STUDIO   ·   三幕风景")
    save(img, "valley-morning.jpg")


def main():
    which = sys.argv[1] if len(sys.argv) > 1 else "all"
    if which in ("1", "all"):
        cover1()
    if which in ("2", "all"):
        cover2()
    if which in ("3", "all"):
        cover3()


if __name__ == "__main__":
    main()
