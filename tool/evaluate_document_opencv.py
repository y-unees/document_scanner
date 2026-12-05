"""Offline Canny and contour comparison. Requires Pillow, NumPy, and OpenCV."""

import json
import statistics
from pathlib import Path
from time import perf_counter

import cv2
import numpy as np
from PIL import Image, ImageOps

ROOT = Path("test/fixtures/document_detection")


def detect(path):
    start = perf_counter()
    with Image.open(path) as original:
        gray = np.asarray(ImageOps.exif_transpose(original).convert("L"))
    h, w = gray.shape
    scale = min(1, 320 / max(h, w))
    gray = cv2.resize(gray, (round(w * scale), round(h * scale)), interpolation=cv2.INTER_AREA)
    h, w = gray.shape
    blur = cv2.GaussianBlur(gray, (5, 5), 0)
    best = None
    best_area = 0
    for low, high in [(18, 48), (36, 84), (60, 140)]:
        edges = cv2.Canny(blur, low, high)
        closed = cv2.morphologyEx(edges, cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))
        contours, _ = cv2.findContours(closed, cv2.RETR_LIST, cv2.CHAIN_APPROX_SIMPLE)
        for contour in contours:
            hull = cv2.convexHull(contour)
            quad = cv2.approxPolyDP(hull, 0.025 * cv2.arcLength(hull, True), True)
            if len(quad) != 4 or not cv2.isContourConvex(quad):
                continue
            points = quad.reshape((4, 2))
            if np.any(points < 2) or np.any(points >= [w - 2, h - 2]):
                continue
            area = cv2.contourArea(quad)
            if not 0.055 * w * h <= area <= 0.94 * w * h or area <= best_area:
                continue
            best = (points / [w - 1, h - 1]).astype(np.float32)
            best_area = area
    return best, (perf_counter() - start) * 1000


def main():
    cv2.setNumThreads(1)
    rows = []
    for sample in json.loads((ROOT / "reference.json").read_text()):
        polygon, elapsed = detect(ROOT / sample["file"])
        overlap = None
        if polygon is not None and sample.get("corners"):
            reference = np.asarray(sample["corners"], dtype=np.float32)
            common, _ = cv2.intersectConvexConvex(polygon, reference)
            overlap = common / (cv2.contourArea(polygon) + cv2.contourArea(reference) - common)
        rows.append({
            "file": sample["file"], "kind": sample["kind"], "split": sample["split"],
            "iou": overlap, "found": polygon is not None, "ms": elapsed,
        })
    output = Path(".dart_tool/detection-qa/opencv.json")
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(rows, indent=2) + "\n")
    print(f"OpenCV {cv2.__version__} median {statistics.median(row['ms'] for row in rows):.1f} ms")


if __name__ == "__main__":
    main()
