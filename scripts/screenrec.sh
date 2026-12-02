#!/usr/bin/env bash

# Screen recorder wrapper for wf-recorder (Sway / wlroots)
# - FPS
# - Encoding (libx264rgb or default)
# - Format (mp4 / mkv)
# - Fullscreen or region (slurp)
# - Optional custom height (auto width from aspect ratio)

set -euo pipefail

VIDEOS_DIR="${HOME}/Videos/screenrec"
mkdir -p "$VIDEOS_DIR"

# ---------- Helpers ----------
ask() {
    local prompt="$1"
    local default="${2:-}"
    local reply

    if [[ -n "$default" ]]; then
        read -rp "$prompt [$default]: " reply
        echo "${reply:-$default}"
    else
        read -rp "$prompt: " reply
        echo "$reply"
    fi
}

# Get focused output resolution (requires jq)
get_output_resolution() {
    if ! command -v jq &>/dev/null; then
        echo "Error: 'jq' is required to detect screen resolution." >&2
        echo "Install it with: sudo pacman -S jq   (or your distro equivalent)" >&2
        exit 1
    fi

    local res
    res=$(swaymsg -t get_outputs | jq -r '.[] | select(.focused) | "\(.current_mode.width)x\(.current_mode.height)"')
    if [[ -z "$res" || "$res" == "nullxnull" ]]; then
        echo "Error: could not detect focused output resolution." >&2
        exit 1
    fi
    echo "$res"
}

# Make a number even (codecs prefer even dimensions)
even() {
    local n=$1
    echo $(( (n + 1) / 2 * 2 ))
}

# ---------- User choices ----------
echo "=== wf-recorder helper ==="
echo

# FPS
while true; do
    FPS=$(ask "Desired FPS" "60")
    if [[ "$FPS" =~ ^[0-9]+$ ]] && (( FPS > 0 && FPS <= 240 )); then
        break
    fi
    echo "Please enter a number between 1 and 240."
done

# Encoding
echo
echo "Encoding:"
echo "  1) libx264rgb  (software, full RGB range – recommended for color accuracy)"
echo "  2) default     (whatever wf-recorder uses normally)"
while true; do
    ENC_CHOICE=$(ask "Choose encoding" "1")
    case "$ENC_CHOICE" in
        1|libx264rgb|rgb) ENCODING="libx264rgb"; break ;;
        2|default|def)    ENCODING=""; break ;;
        *) echo "Please enter 1 or 2." ;;
    esac
done

# Container format
echo
echo "Output format:"
echo "  1) mp4"
echo "  2) mkv"
while true; do
    FMT_CHOICE=$(ask "Choose format" "1")
    case "$FMT_CHOICE" in
        1|mp4) EXT="mp4"; break ;;
        2|mkv) EXT="mkv"; break ;;
        *) echo "Please enter 1 or 2." ;;
    esac
done

# Target height (optional)
echo
echo "Custom resolution (optional):"
echo "  Type a height (e.g. 720) → width will be calculated from the source aspect ratio."
echo "  Just press Enter to use the native resolution."
TARGET_HEIGHT=$(ask "Target height (empty = native)" "")

# Capture mode
echo
echo "Capture mode:"
echo "  1) Select region with slurp"
echo "  2) Fullscreen (focused output)"
while true; do
    MODE_CHOICE=$(ask "Choose mode" "1")
    case "$MODE_CHOICE" in
        1|region|select|slurp) MODE="region"; break ;;
        2|fullscreen|full)     MODE="fullscreen"; break ;;
        *) echo "Please enter 1 or 2." ;;
    esac
done

# ---------- Determine source resolution ----------
GEOMETRY=""
if [[ "$MODE" == "region" ]]; then
    echo
    echo "Select the region with your mouse (slurp)..."
    GEOMETRY=$(slurp)
    # slurp outputs: X,Y WxH   or   WxH+X+Y  depending on version
    if [[ "$GEOMETRY" =~ ([0-9]+)x([0-9]+) ]]; then
        SRC_W="${BASH_REMATCH[1]}"
        SRC_H="${BASH_REMATCH[2]}"
    else
        echo "Error: could not parse geometry from slurp: $GEOMETRY" >&2
        exit 1
    fi
else
    RES=$(get_output_resolution)
    SRC_W=${RES%x*}
    SRC_H=${RES#*x}
fi

# ---------- Calculate target resolution ----------
SCALE_FILTER=""
if [[ -n "$TARGET_HEIGHT" ]]; then
    if ! [[ "$TARGET_HEIGHT" =~ ^[0-9]+$ ]] || (( TARGET_HEIGHT < 100 || TARGET_HEIGHT > 4320 )); then
        echo "Error: height must be a number between 100 and 4320." >&2
        exit 1
    fi

    # width = height * (src_w / src_h), then force even
    TARGET_WIDTH=$(even $(( TARGET_HEIGHT * SRC_W / SRC_H )))
    TARGET_HEIGHT=$(even "$TARGET_HEIGHT")

    SCALE_FILTER="scale=${TARGET_WIDTH}:${TARGET_HEIGHT}"
    echo
    echo "Scaling → ${TARGET_WIDTH}x${TARGET_HEIGHT}  (source was ${SRC_W}x${SRC_H})"
else
    echo
    echo "Using native resolution: ${SRC_W}x${SRC_H}"
fi

# ---------- Build filename ----------
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
FILENAME="screenrec_${TIMESTAMP}.${EXT}"
OUTPUT="${VIDEOS_DIR}/${FILENAME}"

# ---------- Build command ----------
CMD=(wf-recorder -r "$FPS" -f "$OUTPUT")

if [[ -n "$ENCODING" ]]; then
    CMD+=(-c "$ENCODING")
fi

if [[ -n "$SCALE_FILTER" ]]; then
    CMD+=(-F "$SCALE_FILTER")
fi

if [[ "$MODE" == "region" ]]; then
    CMD+=(-g "$GEOMETRY")
fi

# ---------- Confirm & run ----------
echo
echo "About to run:"
printf '  %q' "${CMD[@]}"
echo
echo
echo "Output file: $OUTPUT"
echo
read -rp "Press Enter to start recording (Ctrl+C to stop later)... "

echo "Recording... (Ctrl+C to stop)"
"${CMD[@]}"

echo
echo "Saved to: $OUTPUT"
