"""Local Smart Cleanup proof of concept. Outputs are never used by the app."""

import json
from pathlib import Path
from time import perf_counter

import cv2
import numpy as np
from PIL import Image, ImageOps


FIXTURES = Path("test/fixtures/document_detection")
OUTPUT = Path(".dart_tool/scanflow13-qa/cleanup")


def load(prefix):
    path = next(FIXTURES.glob(prefix + "*.jpg"))
    with Image.open(path) as original:
        image = ImageOps.exif_transpose(original).convert("RGB")
        image.thumbnail((700, 700))
        return cv2.cvtColor(np.asarray(image), cv2.COLOR_RGB2BGR)


def trial(name, source, center, radii, simulated=False):
    height, width = source.shape[:2]
    mask = np.zeros((height, width), np.uint8)
    point = (round(center[0] * width), round(center[1] * height))
    ellipse = (round(radii[0] * width), round(radii[1] * height))
    cv2.ellipse(mask, point, ellipse, 0, 0, 360, 255, -1)
    image = source.copy()
    selected = mask != 0
    if simulated:
        image[selected] = (45, 80, 140)
    cv2.imwrite(str(OUTPUT / f"{name}-input.png"), image)
    cv2.imwrite(str(OUTPUT / f"{name}-mask.png"), mask)
    results = []
    for method, algorithm in [("telea", cv2.INPAINT_TELEA), ("ns", cv2.INPAINT_NS)]:
        start = perf_counter()
        candidate = cv2.inpaint(image, mask, 3, algorithm)
        elapsed = (perf_counter() - start) * 1000
        cv2.imwrite(str(OUTPUT / f"{name}-{method}.png"), candidate)
        results.append({
            "case": name,
            "method": method,
            "milliseconds": round(elapsed, 2),
            "mask_pixels": int(selected.sum()),
            "outside_pixels_changed": int(np.any(image[~selected] != candidate[~selected], axis=1).sum()),
            "masked_mae_vs_uncovered_truth": (
                round(float(np.abs(candidate[selected].astype(float) - source[selected]).mean()), 2)
                if simulated else None
            ),
        })
    return results


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    rows = [
        *trial("plain-paper-spot", load("6f4c"), (.32, .28), (.021, .020), simulated=True),
        *trial("notebook-occluded-print", load("bc851"), (.63, .58), (.066, .085), simulated=True),
        *trial("real-finger-at-margin", load("2a86"), (.958, .57), (.040, .12)),
    ]
    (OUTPUT / "metrics.json").write_text(json.dumps(rows, indent=2) + "\n")
    print(json.dumps(rows, indent=2))


if __name__ == "__main__":
    main()
