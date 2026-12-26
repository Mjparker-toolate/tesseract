"""Overlay tesseract TSV word boxes on the input image.

usage: python3 draw_boxes.py <image> <out.tsv> <boxes.png>

Words are outlined in red with their confidence above; lines in blue.
Gives a visual check of segmentation/layout changes, not just text.
"""
import csv
import sys

from PIL import Image, ImageDraw

img_path, tsv_path, out_path = sys.argv[1:4]
img = Image.open(img_path).convert("RGB")
draw = ImageDraw.Draw(img)
words = 0
with open(tsv_path, newline="", encoding="utf-8") as f:
    for row in csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE):
        x, y = int(row["left"]), int(row["top"])
        w, h = int(row["width"]), int(row["height"])
        if row["level"] == "4":  # text line
            draw.rectangle([x - 3, y - 3, x + w + 3, y + h + 3], outline=(0, 90, 255), width=1)
        elif row["level"] == "5" and row["text"].strip():  # word
            words += 1
            draw.rectangle([x, y, x + w, y + h], outline=(230, 0, 0), width=2)
            draw.text((x, max(0, y - 12)), f'{float(row["conf"]):.0f}', fill=(230, 0, 0))
img.save(out_path)
print(f"draw_boxes: {words} words -> {out_path}")
