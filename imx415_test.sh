#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob

MODE=""
DEVICE=""
SENSOR_DEVICE=""
WIDTH="1920"
HEIGHT="1080"
FPS="30"
BUFFERS="512"
IO_MODE="4"
OUTPUT=""
SINK="autovideosink"
DRY_RUN="0"
SHOW_CONTROLS="0"
CONTROLS_ONLY="0"
SET_EXPOSURE=""
SET_GAIN=""
SET_HFLIP=""
SET_VFLIP=""
ENABLE_COLOR_FIX="1"
VB_HUE="0.18"
VB_SATURATION="0.90"
VB_CONTRAST="1.24"
VB_BRIGHTNESS="0.12"
DEFAULT_EXPOSURE="1900"
DEFAULT_GAIN="24"
APPLIED_SENSOR_CTRL="0"
DEFAULT_OUTPUT_DIR="/home/radxa/imx415_output"

usage() {
  cat <<'EOF'
IMX415 camera test helper (ROCK 5B/5B+)

Usage:
  imx415_test.sh [options]

Modes:
  preview   Live preview
  photo     Capture a JPEG image
  record    Record H.264 stream to TS file

Options:
  -m, --mode <preview|photo|record>   Test mode
  -d, --device <path>                 V4L2 device (auto-detect if omitted)
      --sensor-device <path>          Sensor subdev (auto-detect if omitted)
  -w, --width <num>                   Width (default: 1920)
  -H, --height <num>                  Height (default: 1080)
  -f, --fps <num>                     FPS (default: 30, record mode)
  -b, --buffers <num>                 Buffers in record mode (default: 512)
      --io-mode <num>                 v4l2src io-mode (default: 4)
  -o, --output <file>                 Output file for photo/record
      --sink <name>                   Preview sink (default: autovideosink)
      --show-controls                 Show sensor controls and exit (if no mode)
      --exposure <num>                Set sensor exposure (e.g. 2242)
      --gain <num>                    Set sensor analogue_gain (0-240)
      --hflip <0|1>                   Set horizontal_flip
      --vflip <0|1>                   Set vertical_flip
      --fix-green                     Enable software anti-green color correction
      --no-fix-green                  Disable software color correction
      --hue <num>                     videobalance hue (default: 0.18)
      --saturation <num>              videobalance saturation (default: 0.90)
      --contrast <num>                videobalance contrast (default: 1.24)
      --brightness <num>              videobalance brightness (default: 0.12)
      --controls-only                 Apply controls only, do not start stream
      --list-devices                  List /dev/video* and exit
      --dry-run                       Print command only
      --help                          Show this help

Examples:
  ./imx415_test.sh --mode preview
  ./imx415_test.sh -m photo -d /dev/video-camera0 -o /home/radxa/imx415_output/test.jpg
  ./imx415_test.sh -m record -d /dev/video-camera0 -o /home/radxa/imx415_output/test.ts -f 30 -b 512
  ./imx415_test.sh --show-controls
  ./imx415_test.sh -m preview
  ./imx415_test.sh --exposure 1600 --gain 15 -m preview
  ./imx415_test.sh --no-fix-green -m photo
EOF
}

die() {
  echo "Error: $*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Missing command: $1"
}

list_devices() {
  local dev
  echo "Detected video devices:"
  ls -1 /dev/video* 2>/dev/null || echo "No /dev/video* found"
  echo
  if command -v v4l2-ctl >/dev/null 2>&1; then
    echo "v4l2-ctl --list-devices:"
    v4l2-ctl --list-devices || true
    echo
    echo "Quick-openable device nodes:"
    for dev in /dev/video*; do
      if v4l2-ctl -d "$dev" --all >/dev/null 2>&1; then
        echo "  $dev"
      fi
    done
  fi
}

detect_device() {
  local dev
  local candidates=(
    "/dev/video-camera0"
    "/dev/video22"
    "/dev/video31"
    "/dev/video0"
    "/dev/video11"
  )

  for dev in "${candidates[@]}"; do
    [[ -e "$dev" ]] || continue
    if command -v v4l2-ctl >/dev/null 2>&1; then
      if v4l2-ctl -d "$dev" --all >/dev/null 2>&1; then
        echo "$dev"
        return 0
      fi
    else
      echo "$dev"
      return 0
    fi
  done

  for dev in /dev/video*; do
    if command -v v4l2-ctl >/dev/null 2>&1; then
      if v4l2-ctl -d "$dev" --all >/dev/null 2>&1; then
        echo "$dev"
        return 0
      fi
    else
      echo "$dev"
      return 0
    fi
  done

  return 1
}

validate_device() {
  if command -v v4l2-ctl >/dev/null 2>&1; then
    v4l2-ctl -d "$DEVICE" --all >/dev/null 2>&1
    return $?
  fi
  [[ -e "$DEVICE" ]]
}

sensor_has_ctrl() {
  local dev="$1"
  local ctrl="$2"
  v4l2-ctl -d "$dev" --list-ctrls 2>/dev/null | grep -Eq "^[[:space:]]*${ctrl}[[:space:]]"
}

detect_sensor_device() {
  local dev
  for dev in /dev/v4l-subdev*; do
    [[ -e "$dev" ]] || continue
    if sensor_has_ctrl "$dev" "exposure" && sensor_has_ctrl "$dev" "analogue_gain"; then
      echo "$dev"
      return 0
    fi
  done
  return 1
}

show_sensor_controls() {
  echo "Sensor controls on $SENSOR_DEVICE:"
  v4l2-ctl -d "$SENSOR_DEVICE" --list-ctrls || true
  echo
  echo "Current values:"
  v4l2-ctl -d "$SENSOR_DEVICE" --all | sed -n '/User Controls/,$p' || true
}

is_uint() {
  [[ "$1" =~ ^[0-9]+$ ]]
}

is_bool01() {
  [[ "$1" == "0" || "$1" == "1" ]]
}

is_number() {
  [[ "$1" =~ ^-?[0-9]+([.][0-9]+)?$ ]]
}

prompt_mode() {
  echo "请选择测试模式:"
  echo "  1) preview (预览)"
  echo "  2) photo   (拍照)"
  echo "  3) record  (录像)"
  read -r -p "输入 1/2/3: " choice
  case "$choice" in
    1) MODE="preview" ;;
    2) MODE="photo" ;;
    3) MODE="record" ;;
    *) die "无效选择: $choice" ;;
  esac
}

run_cmd() {
  if [[ "$DRY_RUN" == "1" ]]; then
    printf '[dry-run] '
    printf '%q ' "$@"
    echo
  else
    printf 'Running: '
    printf '%q ' "$@"
    echo
    "$@"
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -m|--mode)
      MODE="${2:-}"
      shift 2
      ;;
    -d|--device)
      DEVICE="${2:-}"
      shift 2
      ;;
    --sensor-device)
      SENSOR_DEVICE="${2:-}"
      shift 2
      ;;
    -w|--width)
      WIDTH="${2:-}"
      shift 2
      ;;
    -H|--height)
      HEIGHT="${2:-}"
      shift 2
      ;;
    -f|--fps)
      FPS="${2:-}"
      shift 2
      ;;
    -b|--buffers)
      BUFFERS="${2:-}"
      shift 2
      ;;
    --io-mode)
      IO_MODE="${2:-}"
      shift 2
      ;;
    -o|--output)
      OUTPUT="${2:-}"
      shift 2
      ;;
    --sink)
      SINK="${2:-}"
      shift 2
      ;;
    --show-controls)
      SHOW_CONTROLS="1"
      shift
      ;;
    --exposure)
      SET_EXPOSURE="${2:-}"
      shift 2
      ;;
    --gain)
      SET_GAIN="${2:-}"
      shift 2
      ;;
    --hflip)
      SET_HFLIP="${2:-}"
      shift 2
      ;;
    --vflip)
      SET_VFLIP="${2:-}"
      shift 2
      ;;
    --fix-green)
      ENABLE_COLOR_FIX="1"
      shift
      ;;
    --no-fix-green)
      ENABLE_COLOR_FIX="0"
      shift
      ;;
    --hue)
      VB_HUE="${2:-}"
      ENABLE_COLOR_FIX="1"
      shift 2
      ;;
    --saturation)
      VB_SATURATION="${2:-}"
      ENABLE_COLOR_FIX="1"
      shift 2
      ;;
    --contrast)
      VB_CONTRAST="${2:-}"
      ENABLE_COLOR_FIX="1"
      shift 2
      ;;
    --brightness)
      VB_BRIGHTNESS="${2:-}"
      ENABLE_COLOR_FIX="1"
      shift 2
      ;;
    --controls-only)
      CONTROLS_ONLY="1"
      shift
      ;;
    --list-devices)
      list_devices
      exit 0
      ;;
    --dry-run)
      DRY_RUN="1"
      shift
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      die "Unknown argument: $1 (use --help)"
      ;;
  esac
done

HAS_SET_CTRL="0"
if [[ -n "$SET_EXPOSURE" || -n "$SET_GAIN" || -n "$SET_HFLIP" || -n "$SET_VFLIP" ]]; then
  HAS_SET_CTRL="1"
fi

if [[ "$SHOW_CONTROLS" == "1" || "$HAS_SET_CTRL" == "1" || "$CONTROLS_ONLY" == "1" ]]; then
  need_cmd v4l2-ctl

  if [[ -z "$SENSOR_DEVICE" ]]; then
    SENSOR_DEVICE="$(detect_sensor_device || true)"
  fi

  [[ -n "$SENSOR_DEVICE" ]] || die "No sensor subdev with exposure/gain controls found. Use --sensor-device"
  [[ -e "$SENSOR_DEVICE" ]] || die "Sensor device path not found: $SENSOR_DEVICE"
  v4l2-ctl -d "$SENSOR_DEVICE" --all >/dev/null 2>&1 || die "Cannot open sensor device: $SENSOR_DEVICE"
  echo "Using sensor device: $SENSOR_DEVICE"

  if [[ "$SHOW_CONTROLS" == "1" ]]; then
    show_sensor_controls
    if [[ "$HAS_SET_CTRL" != "1" && -z "$MODE" ]]; then
      exit 0
    fi
  fi

  if [[ -n "$SET_EXPOSURE" ]]; then
    is_uint "$SET_EXPOSURE" || die "--exposure must be an integer"
    run_cmd v4l2-ctl -d "$SENSOR_DEVICE" --set-ctrl "exposure=${SET_EXPOSURE}"
    APPLIED_SENSOR_CTRL="1"
  fi
  if [[ -n "$SET_GAIN" ]]; then
    is_uint "$SET_GAIN" || die "--gain must be an integer"
    run_cmd v4l2-ctl -d "$SENSOR_DEVICE" --set-ctrl "analogue_gain=${SET_GAIN}"
    APPLIED_SENSOR_CTRL="1"
  fi
  if [[ -n "$SET_HFLIP" ]]; then
    is_bool01 "$SET_HFLIP" || die "--hflip must be 0 or 1"
    run_cmd v4l2-ctl -d "$SENSOR_DEVICE" --set-ctrl "horizontal_flip=${SET_HFLIP}"
    APPLIED_SENSOR_CTRL="1"
  fi
  if [[ -n "$SET_VFLIP" ]]; then
    is_bool01 "$SET_VFLIP" || die "--vflip must be 0 or 1"
    run_cmd v4l2-ctl -d "$SENSOR_DEVICE" --set-ctrl "vertical_flip=${SET_VFLIP}"
    APPLIED_SENSOR_CTRL="1"
  fi

  if [[ "$APPLIED_SENSOR_CTRL" == "1" && "$DRY_RUN" != "1" ]]; then
    echo "Applied controls:"
    v4l2-ctl -d "$SENSOR_DEVICE" --get-ctrl=exposure,analogue_gain,horizontal_flip,vertical_flip || true
  fi

  if [[ "$CONTROLS_ONLY" == "1" ]]; then
    exit 0
  fi
fi

need_cmd gst-launch-1.0

if [[ "$ENABLE_COLOR_FIX" == "1" ]]; then
  is_number "$VB_HUE" || die "--hue must be a number"
  is_number "$VB_SATURATION" || die "--saturation must be a number"
  is_number "$VB_CONTRAST" || die "--contrast must be a number"
  is_number "$VB_BRIGHTNESS" || die "--brightness must be a number"
  need_cmd gst-inspect-1.0
  gst-inspect-1.0 videobalance >/dev/null 2>&1 || die "Missing GStreamer plugin: videobalance"
  echo "Software color correction enabled:"
  echo "  hue=$VB_HUE saturation=$VB_SATURATION contrast=$VB_CONTRAST brightness=$VB_BRIGHTNESS"
fi

if [[ -z "$MODE" ]]; then
  prompt_mode
fi

if [[ "$CONTROLS_ONLY" != "1" && "$APPLIED_SENSOR_CTRL" == "0" ]]; then
  if command -v v4l2-ctl >/dev/null 2>&1; then
    if [[ -z "$SENSOR_DEVICE" ]]; then
      SENSOR_DEVICE="$(detect_sensor_device || true)"
    fi
    if [[ -n "$SENSOR_DEVICE" && -e "$SENSOR_DEVICE" ]] && v4l2-ctl -d "$SENSOR_DEVICE" --all >/dev/null 2>&1; then
      echo "Using sensor device: $SENSOR_DEVICE"
      echo "Applying default controls: exposure=$DEFAULT_EXPOSURE, gain=$DEFAULT_GAIN"
      run_cmd v4l2-ctl -d "$SENSOR_DEVICE" --set-ctrl "exposure=${DEFAULT_EXPOSURE}"
      run_cmd v4l2-ctl -d "$SENSOR_DEVICE" --set-ctrl "analogue_gain=${DEFAULT_GAIN}"
      if [[ "$DRY_RUN" != "1" ]]; then
        echo "Applied default controls:"
        v4l2-ctl -d "$SENSOR_DEVICE" --get-ctrl=exposure,analogue_gain,horizontal_flip,vertical_flip || true
      fi
      APPLIED_SENSOR_CTRL="1"
    else
      echo "Warning: cannot apply default exposure/gain (sensor device not available)." >&2
    fi
  else
    echo "Warning: v4l2-ctl not found; skip default exposure/gain." >&2
  fi
fi

if [[ -z "$DEVICE" ]]; then
  DEVICE="$(detect_device || true)"
fi

[[ -n "$DEVICE" ]] || die "No usable video device found. Run: $0 --list-devices"
[[ -e "$DEVICE" ]] || die "Device path not found: $DEVICE"
if ! validate_device; then
  echo "Selected device cannot be opened: $DEVICE" >&2
  list_devices >&2
  die "Please choose another device with --device /dev/videoX"
fi
echo "Using device: $DEVICE"

CAPS="video/x-raw,format=NV12,width=${WIDTH},height=${HEIGHT}"
COLOR_STAGE=()
if [[ "$ENABLE_COLOR_FIX" == "1" ]]; then
  COLOR_STAGE=(
    '!' videobalance
    "hue=${VB_HUE}"
    "saturation=${VB_SATURATION}"
    "contrast=${VB_CONTRAST}"
    "brightness=${VB_BRIGHTNESS}"
    '!' videoconvert
  )
fi

case "$MODE" in
  preview)
    run_cmd \
      gst-launch-1.0 \
      v4l2src device="$DEVICE" io-mode="$IO_MODE" \
      '!' videoconvert \
      "${COLOR_STAGE[@]}" \
      '!' "$CAPS" \
      '!' "$SINK"
    ;;
  photo)
    if [[ -z "$OUTPUT" ]]; then
      OUTPUT="${DEFAULT_OUTPUT_DIR}/imx415_$(date +%Y%m%d_%H%M%S).jpg"
    fi
    mkdir -p "$(dirname "$OUTPUT")"
    run_cmd \
      gst-launch-1.0 -e \
      v4l2src num-buffers=1 device="$DEVICE" io-mode="$IO_MODE" \
      '!' videoconvert \
      "${COLOR_STAGE[@]}" \
      '!' "$CAPS" \
      '!' jpegenc \
      '!' filesink location="$OUTPUT"
    echo "Saved photo: $OUTPUT"
    ;;
  record)
    if [[ -z "$OUTPUT" ]]; then
      OUTPUT="${DEFAULT_OUTPUT_DIR}/imx415_$(date +%Y%m%d_%H%M%S).ts"
    fi
    mkdir -p "$(dirname "$OUTPUT")"
    run_cmd \
      gst-launch-1.0 -e \
      v4l2src num-buffers="$BUFFERS" device="$DEVICE" io-mode="$IO_MODE" \
      '!' videoconvert \
      "${COLOR_STAGE[@]}" \
      '!' "${CAPS},framerate=${FPS}/1" \
      '!' tee name=t \
      '!' queue \
      '!' mpph264enc \
      '!' queue \
      '!' h264parse \
      '!' mpegtsmux \
      '!' filesink location="$OUTPUT"
    echo "Saved video: $OUTPUT"
    ;;
  *)
    die "Unsupported mode: $MODE"
    ;;
esac
