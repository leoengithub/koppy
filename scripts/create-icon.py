#!/usr/bin/env python3
"""Draw Koppy's bundled icon with the locally installed Pillow package."""

from pathlib import Path
from tempfile import TemporaryDirectory
from PIL import Image, ImageDraw
import subprocess

root = Path(__file__).resolve().parents[1]
canvas = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
draw = ImageDraw.Draw(canvas)

# Mist's calm blue field and a clear clipboard silhouette.
draw.rounded_rectangle((32, 32, 992, 992), radius=226, fill=(45, 93, 132, 255))
draw.rounded_rectangle((55, 55, 969, 969), radius=207, outline=(148, 195, 220, 95), width=7)
draw.rounded_rectangle((233, 200, 800, 855), radius=91, fill=(239, 249, 253, 255))
draw.rounded_rectangle((331, 168, 701, 292), radius=58, fill=(197, 225, 238, 255))
draw.rounded_rectangle((403, 148, 629, 242), radius=45, fill=(239, 249, 253, 255))

ink = (43, 92, 128, 255)
draw.rounded_rectangle((355, 396, 416, 693), radius=22, fill=ink)
draw.polygon(((445, 548), (624, 397), (682, 441), (522, 570)), fill=ink)
draw.polygon(((483, 536), (547, 508), (689, 689), (624, 732)), fill=ink)

sizes = ((16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
         (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
         (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
         (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
         (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"))

with TemporaryDirectory(prefix="KoppyIcon-") as temporary:
    iconset = Path(temporary) / "Koppy.iconset"
    iconset.mkdir()
    for pixels, name in sizes:
        canvas.resize((pixels, pixels), Image.Resampling.LANCZOS).save(iconset / name)
    subprocess.run(["iconutil", "-c", "icns", str(iconset),
                    "-o", str(root / "Resources/Koppy.icns")], check=True)

print(root / "Resources/Koppy.icns")
