#!/usr/bin/env python3
import cv2


def open_camera(indices):
    for idx in indices:
        cap = cv2.VideoCapture(idx, cv2.CAP_V4L2)
        if cap.isOpened():
            return cap, idx
        cap.release()
        cap = cv2.VideoCapture(idx)
        if cap.isOpened():
            return cap, idx
        cap.release()
    return None, None


def main():
    cap, idx = open_camera([22, 0])
    if cap is None:
        raise SystemExit("ERROR: cannot open /dev/video22 or /dev/video0")

    cv2.namedWindow("OpenCV Camera", cv2.WINDOW_NORMAL)
    print(f"opened /dev/video{idx}")
    print("press q or ESC to quit")

    while True:
        ok, frame = cap.read()
        if not ok or frame is None:
            continue
        cv2.imshow("OpenCV Camera", frame)
        key = cv2.waitKey(1) & 0xFF
        if key == ord("q") or key == 27:
            break

    cap.release()
    cv2.destroyAllWindows()


if __name__ == "__main__":
    main()
