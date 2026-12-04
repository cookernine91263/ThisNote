"""Render the ThisNote open-book icon for Flutter, Windows and Android."""

from pathlib import Path

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
BRAND = ROOT / "app/assets/brand"
WINDOWS = ROOT / "app/windows/runner/resources"
ANDROID = ROOT / "app/android/app/src/main/res"
SIZES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
ICO_SIZES = [(side, side) for side in (16, 20, 24, 32, 40, 48, 64, 128, 256)]
PAPER = "#F4EBDD"
INK = "#221F1B"
CINNABAR = "#C44638"
MASTER = 1024
SCALE = 3 * MASTER


def cubic(start, control_a, control_b, end):
    for step in range(1, 49):
        t = step / 48
        u = 1 - t
        yield tuple(
            u**3 * a + 3 * u**2 * t * b + 3 * u * t**2 * c + t**3 * d
            for a, b, c, d in zip(start, control_a, control_b, end)
        )


def open_book(background, pages):
    canvas = Image.new("RGBA", (SCALE, SCALE))
    draw = ImageDraw.Draw(canvas)
    draw.rounded_rectangle(
        tuple(SCALE * n for n in (0.052, 0.052, 0.948, 0.948)),
        radius=0.202 * SCALE,
        fill=background,
    )
    gutter = (0.5, 0.612)
    upper_gutter = (0.5, 0.570)
    tip = (0.155, 0.560)
    upper_tip = (0.191, 0.464)
    left_page = [
        gutter,
        *cubic(gutter, (0.412, 0.505), (0.284, 0.504), tip),
        *cubic(tip, (0.191, 0.521), (0.215, 0.479), upper_tip),
        *cubic(upper_tip, (0.309, 0.421), (0.468, 0.474), upper_gutter),
    ]
    outline = left_page + [(1 - x, y) for x, y in reversed(left_page)]
    draw.polygon([(x * SCALE, y * SCALE) for x, y in outline], fill=pages)
    draw.rounded_rectangle(
        tuple(SCALE * n for n in (0.481, 0.383, 0.519, 0.498)),
        radius=0.019 * SCALE,
        fill=CINNABAR,
    )
    return canvas.resize((MASTER, MASTER), Image.Resampling.LANCZOS)


def export_icon(theme, background, pages):
    icon = open_book(background, pages)
    suffix = "" if theme == "light" else "_dark"
    icon.save(BRAND / f"icon{suffix}.png", optimize=True)
    icon.resize((256, 256), Image.Resampling.LANCZOS).save(
        BRAND / f"icon{suffix}_256.png", optimize=True
    )
    windows_name = f"app_icon{suffix}.ico"
    icon.save(WINDOWS / windows_name, sizes=ICO_SIZES)
    if theme == "light":
        (BRAND / windows_name).write_bytes((WINDOWS / windows_name).read_bytes())
    for density, side in SIZES.items():
        icon.resize((side, side), Image.Resampling.LANCZOS).save(
            ANDROID / f"mipmap-{density}" / f"ic_launcher{suffix}.png", optimize=True
        )


if __name__ == "__main__":
    export_icon("light", PAPER, INK)
    export_icon("dark", INK, PAPER)
