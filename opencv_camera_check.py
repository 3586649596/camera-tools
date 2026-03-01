#!/usr/bin/env python3
import argparse
import os
import cv2


def try_open(dev_index: int):
    cap = cv2.VideoCapture(dev_index, cv2.CAP_V4L2)
    if cap.isOpened():
        return cap
    cap.release()
    cap = cv2.VideoCapture(dev_index)
    if cap.isOpened():
        return cap
    cap.release()
    return None


def main():
    parser = argparse.ArgumentParser(description="OpenCV camera smoke test")
    parser.add_argument(
        "--devices",
        default="22,0",
        help="comma-separated video indices to try in order (default: 22,0)",
    )
    parser.add_argument("--frames", type=int, default=30, help="frames to read")
    parser.add_argument(
        "--output", default="/tmp/opencv_test.jpg", help="path to save first frame"
    )
    args = parser.parse_args()

    devs = []
    for item in args.devices.split(","):
        item = item.strip()
        if item:
            devs.append(int(item))

    cap = None
    opened_idx = None
    for idx in devs:
        cap = try_open(idx)
        if cap is not None:
            opened_idx = idx
            break

    if cap is None:
        print(f"ERROR: failed to open any device from {devs}")
        return 1

    width = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
    height = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
    fps = cap.get(cv2.CAP_PROP_FPS)

    first = None
    frames_ok = 0
    for _ in range(args.frames):
        ok, frame = cap.read()
        if not ok or frame is None:
            continue
        frames_ok += 1
        if first is None:
            first = frame.copy()

    cap.release()

    if first is None:
        print("ERROR: stream opened but no frames were read")
        return 2

    if not cv2.imwrite(args.output, first):
        print(f"ERROR: failed to write image to {args.output}")
        return 3

    print(f"opened_device: /dev/video{opened_idx}")
    print(f"resolution: {width}x{height}")
    print(f"fps: {fps}")
    print(f"frames_read: {frames_ok}")
    print(f"saved: {args.output} size_bytes={os.path.getsize(args.output)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
