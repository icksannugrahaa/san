#!/usr/bin/env python3
"""
Generate all SAN (Sandroid Assistant Notch) icons, menu bar icons, room backdrops,
and SVG brand marks from the official Sandroid logo mark.
"""
import math
import os
import shutil
import subprocess
import tempfile
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SANDROID_SVG = "/Users/a2199/Documents/Project/bot-sandroid/landing_page/assets/logo-sandroid-mark.svg"
SANDROID_PNG = "/Users/a2199/Documents/Project/bot-sandroid/landing_page/assets/logo-sandroid.png"


def load_transparent_mark() -> Image.Image:
    im = Image.open(SANDROID_PNG).convert("RGBA")
    bbox = im.getbbox()
    cropped = im.crop(bbox) if bbox else im
    # Keep only the Sandroid droid emblem (drop the bottom "SANDROID" text band for crisp small icons)
    emblem = cropped.crop((0, 0, cropped.width, int(cropped.height * 0.78)))
    ebbox = emblem.getbbox()
    return emblem.crop(ebbox) if ebbox else emblem


def make_squircle_mask(size: int, radius_ratio: float = 0.225) -> Image.Image:
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    pad = int(size * 0.04)
    r = int(size * radius_ratio)
    draw.rounded_rectangle([pad, pad, size - pad, size - pad], radius=r, fill=255)
    return mask


def compose_app_icon(
    mark: Image.Image,
    size: int = 1024,
    bg_top: tuple[int, int, int] = (14, 24, 22),
    bg_bot: tuple[int, int, int] = (8, 13, 16),
    glow_rgb: tuple[int, int, int] = (52, 211, 153),
    squircle: bool = True,
    tint_mark: tuple[int, int, int] | None = None,
) -> Image.Image:
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    bg = Image.new("RGBA", (size, size), (*bg_bot, 255))
    draw = ImageDraw.Draw(bg)
    for y in range(size):
        t = y / max(size - 1, 1)
        r = int(bg_top[0] * (1 - t) + bg_bot[0] * t)
        g = int(bg_top[1] * (1 - t) + bg_bot[1] * t)
        b = int(bg_top[2] * (1 - t) + bg_bot[2] * t)
        draw.line([(0, y), (size, y)], fill=(r, g, b, 255))

    # Subtle radial emerald glow behind the Sandroid mark
    glow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    gdraw = ImageDraw.Draw(glow)
    cx, cy = size // 2, int(size * 0.48)
    for rad in range(int(size * 0.42), 0, -max(1, size // 64)):
        alpha = int(58 * (1.0 - rad / (size * 0.42)) ** 1.6)
        gdraw.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], fill=(*glow_rgb, alpha))
    bg = Image.alpha_composite(bg, glow)

    # Fit mark cleanly inside icon
    bbox = mark.getbbox()
    cropped = mark.crop(bbox) if bbox else mark
    target_h = int(size * 0.68)
    scale = target_h / max(cropped.height, 1)
    tw, th = max(1, int(cropped.width * scale)), max(1, int(cropped.height * scale))
    fitted = cropped.resize((tw, th), Image.Resampling.LANCZOS)
    if tint_mark is not None:
        alpha = fitted.split()[3]
        tinted = Image.new("RGBA", fitted.size, (*tint_mark, 255))
        tinted.putalpha(alpha)
        fitted = tinted

    px = (size - tw) // 2
    py = (size - th) // 2 + int(size * 0.01)
    bg.alpha_composite(fitted, (px, py))

    if squircle:
        mask = make_squircle_mask(size)
        img.paste(bg, (0, 0), mask)
        return img
    return bg


def make_menubar_icon(width: int, height: int) -> Image.Image:
    """Monochrome template Sandroid droid head silhouette for macOS menu bar."""
    ss = 4
    w, h = width * ss, height * ss
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    fg = (0, 0, 0, 255)
    # Antennae
    lw = max(2, int(h * 0.075))
    d.line([(w * 0.34, h * 0.30), (w * 0.25, h * 0.11)], fill=fg, width=lw)
    d.line([(w * 0.66, h * 0.30), (w * 0.75, h * 0.11)], fill=fg, width=lw)
    tr = lw * 0.85
    for cx, cy in [(w * 0.25, h * 0.11), (w * 0.75, h * 0.11)]:
        d.ellipse([cx - tr, cy - tr, cx + tr, cy + tr], fill=fg)
    # Rounded droid head
    d.rounded_rectangle([w * 0.16, h * 0.27, w * 0.84, h * 0.86], radius=h * 0.22, fill=fg)
    # Cutout visor eyes (transparent)
    eye_r = h * 0.085
    for cx in [w * 0.38, w * 0.62]:
        d.ellipse([cx - eye_r, h * 0.48 - eye_r, cx + eye_r, h * 0.48 + eye_r], fill=(0, 0, 0, 0))
    # Subtle smile cutout
    d.arc([w * 0.40, h * 0.54, w * 0.60, h * 0.72], start=15, end=165, fill=(0, 0, 0, 0), width=max(2, int(h * 0.055)))
    return im.resize((width, height), Image.Resampling.LANCZOS)


def make_sandroid_room(width: int = 2688, height: int = 1504) -> tuple[Image.Image, Image.Image]:
    """Generate clean procedural emerald-dark Sandroid Lab room backdrop + window overlay."""
    room = Image.new("RGB", (width, height), (10, 17, 20))
    d = ImageDraw.Draw(room)
    # Wall gradient
    for y in range(height):
        t = y / height
        r = int(13 + 9 * t)
        g = int(26 + 14 * (1 - abs(t - 0.45)))
        b = int(28 + 12 * (1 - t))
        d.line([(0, y), (width, y)], fill=(r, g, b))
    # Floor desk plane
    floor_y = int(height * 0.76)
    d.rectangle([0, floor_y, width, height], fill=(16, 26, 28))
    d.line([(0, floor_y), (width, floor_y)], fill=(52, 180, 128), width=4)
    # Subtle ambient emerald window panel in background
    wx0, wy0, wx1, wy1 = int(width * 0.12), int(height * 0.14), int(width * 0.40), int(height * 0.60)
    d.rounded_rectangle([wx0, wy0, wx1, wy1], radius=28, fill=(8, 32, 34), outline=(52, 211, 153), width=6)
    d.line([(int((wx0 + wx1) / 2), wy0), (int((wx0 + wx1) / 2), wy1)], fill=(30, 90, 74), width=4)
    d.line([(wx0, int((wy0 + wy1) / 2)), (wx1, int((wy0 + wy1) / 2))], fill=(30, 90, 74), width=4)

    # Window overlay (RGBA glass reflection)
    win = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    wd = ImageDraw.Draw(win)
    wd.rounded_rectangle([wx0 + 10, wy0 + 10, wx1 - 10, wy1 - 10], radius=22, fill=(110, 231, 183, 18))
    return room, win


SAN_WORDMARK_SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 180 48">
  <text x="90" y="35" text-anchor="middle" font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Display', Inter, sans-serif" font-size="34" font-weight="800" letter-spacing="8" fill="#FFFFFF">SAN</text>
</svg>
"""


def main() -> None:
    os.makedirs(os.path.join(ROOT, "docs", "media"), exist_ok=True)
    shutil.copy2(SANDROID_SVG, os.path.join(ROOT, "docs", "media", "san-logo.svg"))

    mark = load_transparent_mark()
    icon_1024 = compose_app_icon(mark, 1024, squircle=True)
    icon_fullbleed = compose_app_icon(mark, 1024, squircle=False)

    # Docs icon
    icon_1024.resize((256, 256), Image.Resampling.LANCZOS).save(os.path.join(ROOT, "docs", "media", "san-icon.png"))

    apple_root = os.path.join(ROOT, "SanApple")

    # macOS AppIcon
    mac_iconset = os.path.join(apple_root, "Assets.xcassets", "AppIcon.appiconset")
    for fname, px in [
        ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
    ]:
        icon_1024.resize((px, px), Image.Resampling.LANCZOS).save(os.path.join(mac_iconset, fname))

    # macOS MenuBarIcon
    mb_dir = os.path.join(apple_root, "Assets.xcassets", "MenuBarIcon.imageset")
    for fname, (w, h) in [("menubar.png", (24, 18)), ("menubar@2x.png", (48, 36)), ("menubar@3x.png", (72, 54))]:
        make_menubar_icon(w, h).save(os.path.join(mb_dir, fname))

    # macOS Room assets
    room_img, win_img = make_sandroid_room()
    room_dir = os.path.join(apple_root, "Assets.xcassets", "Room")
    room_jpg = os.path.join(room_dir, "SandroidRoom.imageset", "SandroidRoom.jpg")
    if os.path.isdir(os.path.dirname(room_jpg)):
        room_img.save(room_jpg, quality=88)
    win_png = os.path.join(room_dir, "SandroidRoomWindow.imageset", "SandroidRoomWindow.png")
    if os.path.isdir(os.path.dirname(win_png)):
        win_img.save(win_png)

    # iOS PhoneAssets icons
    phone_assets = os.path.join(apple_root, "PhoneAssets.xcassets")
    if os.path.isdir(phone_assets):
        icon_dark = compose_app_icon(mark, 1024, bg_top=(8, 12, 14), bg_bot=(3, 6, 8), glow_rgb=(34, 197, 94), squircle=False)
        icon_tinted = compose_app_icon(mark, 1024, bg_top=(18, 22, 24), bg_bot=(10, 12, 14), glow_rgb=(180, 255, 220), squircle=False, tint_mark=(235, 255, 245))
        icon_glow = compose_app_icon(mark, 1024, bg_top=(12, 46, 36), bg_bot=(6, 18, 16), glow_rgb=(110, 231, 183), squircle=False)
        icon_emerald = compose_app_icon(mark, 1024, bg_top=(16, 185, 129), bg_bot=(4, 120, 87), glow_rgb=(187, 247, 208), squircle=False)
        icon_night = compose_app_icon(mark, 1024, bg_top=(15, 23, 42), bg_bot=(6, 10, 22), glow_rgb=(56, 189, 248), squircle=False)
        icon_amber = compose_app_icon(mark, 1024, bg_top=(34, 24, 14), bg_bot=(16, 11, 8), glow_rgb=(251, 146, 60), squircle=False)

        variants = {
            "AppIcon.appiconset/icon-1024.png": icon_fullbleed,
            "AppIcon.appiconset/icon-1024-dark.png": icon_dark,
            "AppIcon.appiconset/icon-1024-tinted.png": icon_tinted,
            "AppIcon-Glow.appiconset/icon-1024.png": icon_glow,
            "AppIcon-Orange.appiconset/icon-1024.png": icon_emerald,
            "AppIcon-SandroidNight.appiconset/icon-1024.png": icon_night,
            "AppIcon-SandroidAmber.appiconset/icon-1024.png": icon_amber,
            "IconPreview-San.imageset/preview.png": icon_1024.resize((180, 180), Image.Resampling.LANCZOS),
            "IconPreview-Glow.imageset/preview.png": icon_glow.resize((180, 180), Image.Resampling.LANCZOS),
            "IconPreview-Orange.imageset/preview.png": icon_emerald.resize((180, 180), Image.Resampling.LANCZOS),
            "IconPreview-SandroidNight.imageset/preview.png": icon_night.resize((180, 180), Image.Resampling.LANCZOS),
            "IconPreview-SandroidAmber.imageset/preview.png": icon_amber.resize((180, 180), Image.Resampling.LANCZOS),
        }
        for rel, im in variants.items():
            p = os.path.join(phone_assets, rel)
            if os.path.isdir(os.path.dirname(p)):
                im.save(p)
        sign_p = os.path.join(phone_assets, "SanSign.imageset", "san-sign-white.svg")
        if os.path.isdir(os.path.dirname(sign_p)):
            shutil.copy2(SANDROID_SVG, sign_p)
        word_p = os.path.join(phone_assets, "SanWordmark.imageset", "san-wordmark-white.svg")
        if os.path.isdir(os.path.dirname(word_p)):
            with open(word_p, "w", encoding="utf-8") as f:
                f.write(SAN_WORDMARK_SVG)

    # Android launcher icon
    and_launcher = os.path.join(ROOT, "android", "app", "src", "main", "res", "mipmap-xxxhdpi", "ic_launcher.png")
    if os.path.isdir(os.path.dirname(and_launcher)):
        icon_fullbleed.resize((512, 512), Image.Resampling.LANCZOS).save(and_launcher)

    # Windows/Linux Tauri icons
    win_icons = os.path.join(ROOT, "windows", "src-tauri", "icons")
    if os.path.isdir(win_icons):
        icon_1024.resize((512, 512), Image.Resampling.LANCZOS).save(os.path.join(win_icons, "icon.png"))
        icon_1024.resize((32, 32), Image.Resampling.LANCZOS).save(os.path.join(win_icons, "32x32.png"))
        icon_1024.resize((128, 128), Image.Resampling.LANCZOS).save(os.path.join(win_icons, "128x128.png"))
        icon_1024.resize((256, 256), Image.Resampling.LANCZOS).save(os.path.join(win_icons, "128x128@2x.png"))
        icon_1024.save(
            os.path.join(win_icons, "icon.ico"),
            format="ICO",
            sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)],
        )

    print("Generated all SAN icons, menu bar icons, room backdrops, and brand SVGs.")


if __name__ == "__main__":
    main()
