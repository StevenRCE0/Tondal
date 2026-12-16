#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

APP_PATH=""
OUTPUT_PATH=""
VOLNAME="Tondal"
BACKGROUND_PATH="$REPO_ROOT/packaging/dmg/background.tiff"
VOLICON_PATH=""
SKIP_FINDER="${TONDAL_DMG_SKIP_FINDER:-0}"

# Layout constants (synchronized with packaging/dmg/generate-background.swift)
WIN_X=160
WIN_Y=120
WIN_W=660
WIN_H=440
ICON_SIZE=128
TEXT_SIZE=13
APP_POS_X=188
APP_POS_Y=188
APPS_POS_X=472
APPS_POS_Y=188

usage() {
	cat <<EOF
Usage: $(basename "$0") --app <path/to/Tondal.app> --output <path/to/Tondal.dmg> [options]

Options:
  --app <path>         Path to the built/signed Tondal.app bundle (required)
  --output <path>      Output .dmg file path (required)
  --volname <name>     Mounted volume name (default: Tondal)
  --background <path>  DMG background image (default: packaging/dmg/background.tiff)
  --volicon <path>     Custom volume icon .icns (default: auto-detect from app bundle)
  --skip-finder        Skip Finder AppleScript styling (deterministic fallback)
  -h, --help           Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
	case "$1" in
		--app)
			APP_PATH="${2:-}"
			shift 2
			;;
		--output)
			OUTPUT_PATH="${2:-}"
			shift 2
			;;
		--volname)
			VOLNAME="${2:-}"
			shift 2
			;;
		--background)
			BACKGROUND_PATH="${2:-}"
			shift 2
			;;
		--volicon)
			VOLICON_PATH="${2:-}"
			shift 2
			;;
		--skip-finder)
			SKIP_FINDER=1
			shift
			;;
		-h|--help)
			usage
			exit 0
			;;
		*)
			echo "error: unknown argument: $1" >&2
			usage >&2
			exit 1
			;;
	esac
done

if [[ -z "$APP_PATH" || -z "$OUTPUT_PATH" ]]; then
	echo "error: --app and --output are required" >&2
	usage >&2
	exit 1
fi

if [[ ! -d "$APP_PATH" ]]; then
	echo "error: app bundle not found: $APP_PATH" >&2
	exit 1
fi

APP_PATH="$(cd "$(dirname "$APP_PATH")" && pwd)/$(basename "$APP_PATH")"
APP_NAME="$(basename "$APP_PATH")"

OUTPUT_DIR="$(dirname "$OUTPUT_PATH")"
mkdir -p "$OUTPUT_DIR"
OUTPUT_PATH="$(cd "$OUTPUT_DIR" && pwd)/$(basename "$OUTPUT_PATH")"

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/tondal-dmg.XXXXXX")"
MOUNT_DIR=""
MOUNT_DEV=""

cleanup() {
	set +e
	if [[ -n "$MOUNT_DEV" ]]; then
		hdiutil detach "$MOUNT_DEV" >/dev/null 2>&1 || hdiutil detach -force "$MOUNT_DEV" >/dev/null 2>&1 || true
	elif [[ -n "$MOUNT_DIR" && -d "$MOUNT_DIR" ]]; then
		hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1 || hdiutil detach -force "$MOUNT_DIR" >/dev/null 2>&1 || true
	fi
	rm -rf "$WORK_DIR"
}
trap cleanup EXIT

# Resolve or generate background artwork
if [[ ! -f "$BACKGROUND_PATH" ]]; then
	GENERATOR="$REPO_ROOT/packaging/dmg/generate-background.swift"
	if [[ -f "$GENERATOR" ]] && command -v swift >/dev/null 2>&1; then
		echo "Background image not found at $BACKGROUND_PATH; generating via Swift..."
		mkdir -p "$WORK_DIR/bg"
		swift -module-cache-path "$WORK_DIR/swift-cache" "$GENERATOR" "$WORK_DIR/bg"
		BACKGROUND_PATH="$WORK_DIR/bg/background.tiff"
	else
		echo "warning: background image not found at $BACKGROUND_PATH; continuing without background" >&2
		BACKGROUND_PATH=""
	fi
fi

# Auto-detect app icon .icns for volume icon if not explicitly provided
if [[ -z "$VOLICON_PATH" ]]; then
	INFO_PLIST="$APP_PATH/Contents/Info.plist"
	if [[ -f "$INFO_PLIST" ]]; then
		ICON_KEY="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIconFile" "$INFO_PLIST" 2>/dev/null || true)"
		if [[ -n "$ICON_KEY" ]]; then
			[[ "$ICON_KEY" == *.icns ]] || ICON_KEY="${ICON_KEY}.icns"
			if [[ -f "$APP_PATH/Contents/Resources/$ICON_KEY" ]]; then
				VOLICON_PATH="$APP_PATH/Contents/Resources/$ICON_KEY"
			fi
		fi
	fi
	if [[ -z "$VOLICON_PATH" && -f "$APP_PATH/Contents/Resources/AppIcon.icns" ]]; then
		VOLICON_PATH="$APP_PATH/Contents/Resources/AppIcon.icns"
	fi
fi

STAGE_DIR="$WORK_DIR/staging"
mkdir -p "$STAGE_DIR"

echo "Staging $APP_NAME..."
ditto "$APP_PATH" "$STAGE_DIR/$APP_NAME"
ln -s /Applications "$STAGE_DIR/Applications"

BG_FILENAME=""
if [[ -n "$BACKGROUND_PATH" && -f "$BACKGROUND_PATH" ]]; then
	BG_FILENAME="$(basename "$BACKGROUND_PATH")"
	mkdir -p "$STAGE_DIR/.background"
	cp "$BACKGROUND_PATH" "$STAGE_DIR/.background/$BG_FILENAME"
	chflags hidden "$STAGE_DIR/.background" 2>/dev/null || true
	if command -v SetFile >/dev/null 2>&1; then
		SetFile -a V "$STAGE_DIR/.background" 2>/dev/null || true
	fi
fi

if [[ -n "$VOLICON_PATH" && -f "$VOLICON_PATH" ]]; then
	cp "$VOLICON_PATH" "$STAGE_DIR/.VolumeIcon.icns"
	chflags hidden "$STAGE_DIR/.VolumeIcon.icns" 2>/dev/null || true
	if command -v SetFile >/dev/null 2>&1; then
		SetFile -a V "$STAGE_DIR/.VolumeIcon.icns" 2>/dev/null || true
	fi
fi

RW_DMG="$WORK_DIR/temp.rw.dmg"
echo "Creating read-write disk image..."
hdiutil create \
	-volname "$VOLNAME" \
	-srcfolder "$STAGE_DIR" \
	-ov \
	-format UDRW \
	-fs HFS+ \
	"$RW_DMG" >/dev/null

# Attach RW DMG into /Volumes (Finder requires /Volumes mounts for .DS_Store container windows)
ATTACH_OUTPUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")"
MOUNT_DEV="$(echo "$ATTACH_OUTPUT" | awk 'NR==1 {print $1}')"
MOUNT_DIR="$(echo "$ATTACH_OUTPUT" | awk -F'\t' '/\/Volumes\// {print $NF; exit}' | sed 's/[[:space:]]*$//')"
if [[ -z "$MOUNT_DIR" || ! -d "$MOUNT_DIR" ]]; then
	echo "error: failed to determine mount point from hdiutil attach output:" >&2
	echo "$ATTACH_OUTPUT" >&2
	exit 1
fi
echo "Mounted $MOUNT_DEV at $MOUNT_DIR"

if [[ -f "$MOUNT_DIR/.VolumeIcon.icns" ]] && command -v SetFile >/dev/null 2>&1; then
	SetFile -a C "$MOUNT_DIR" 2>/dev/null || true
fi

if [[ "$SKIP_FINDER" != "1" ]]; then
	configure_finder() {
		local win_right=$((WIN_X + WIN_W))
		local win_bottom=$((WIN_Y + WIN_H))
		local tmp_right=$((win_right - 2))
		local tmp_bottom=$((win_bottom - 2))

		osascript - "$VOLNAME" "$MOUNT_DIR" "$APP_NAME" "$BG_FILENAME" \
			"$WIN_X" "$WIN_Y" "$win_right" "$win_bottom" "$tmp_right" "$tmp_bottom" \
			"$ICON_SIZE" "$TEXT_SIZE" "$APP_POS_X" "$APP_POS_Y" "$APPS_POS_X" "$APPS_POS_Y" <<'APPLESCRIPT'
on run argv
	set volName to item 1 of argv
	set mountDir to item 2 of argv
	set appName to item 3 of argv
	set bgFileName to item 4 of argv
	set winLeft to (item 5 of argv) as integer
	set winTop to (item 6 of argv) as integer
	set winRight to (item 7 of argv) as integer
	set winBottom to (item 8 of argv) as integer
	set tmpRight to (item 9 of argv) as integer
	set tmpBottom to (item 10 of argv) as integer
	set iconSz to (item 11 of argv) as integer
	set textSz to (item 12 of argv) as integer
	set appX to (item 13 of argv) as integer
	set appY to (item 14 of argv) as integer
	set appsX to (item 15 of argv) as integer
	set appsY to (item 16 of argv) as integer

	with timeout of 45 seconds
		tell application "Finder"
			set targetDisk to missing value
			repeat with d in (every disk)
				try
					if POSIX path of (d as alias) is (mountDir & "/") then
						set targetDisk to d
						exit repeat
					end if
				end try
			end repeat
			if targetDisk is missing value then
				set targetDisk to disk volName
			end if

			tell targetDisk
				open
				delay 1
				set current view of container window to icon view
				set toolbar visible of container window to false
				set statusbar visible of container window to false
				try
					set pathbar visible of container window to false
				end try
				try
					set sidebar width of container window to 0
				end try
				set bounds of container window to {winLeft, winTop, winRight, winBottom}

				set viewOptions to icon view options of container window
				set arrangement of viewOptions to not arranged
				set icon size of viewOptions to iconSz
				set text size of viewOptions to textSz
				if bgFileName is not "" then
					set background picture of viewOptions to file (".background:" & bgFileName)
				end if

				set position of item appName of container window to {appX, appY}
				set position of item "Applications" of container window to {appsX, appsY}
				try
					set position of item ".background" of container window to {winRight - winLeft + 180, 100}
				end try
				try
					set position of item ".VolumeIcon.icns" of container window to {winRight - winLeft + 180, 200}
				end try
				try
					set position of item ".fseventsd" of container window to {winRight - winLeft + 180, 300}
				end try

				close
				open
				delay 1
				set bounds of container window to {winLeft, winTop, tmpRight, tmpBottom}
				set bounds of container window to {winLeft, winTop, winRight, winBottom}
				delay 2
				close
			end tell
		end tell
	end timeout
end run
APPLESCRIPT
	}

	echo "Configuring Finder window layout..."
	finder_ok=0
	for attempt in 1 2; do
		if configure_finder; then
			finder_ok=1
			break
		fi
		echo "warning: Finder AppleScript attempt $attempt failed; retrying..." >&2
		sleep 2
	done

	if [[ "$finder_ok" -eq 1 ]]; then
		# Wait briefly for Finder to flush .DS_Store to disk
		for _ in $(seq 1 10); do
			sync
			if [[ -f "$MOUNT_DIR/.DS_Store" ]]; then
				break
			fi
			sleep 1
		done
		sleep 1
		if [[ -f "$MOUNT_DIR/.DS_Store" ]]; then
			echo "Finder layout persisted (.DS_Store written)."
		else
			echo "warning: Finder completed but .DS_Store was not found on volume." >&2
		fi
	else
		echo "warning: Finder AppleScript could not run in this session; continuing with clean unstyled DMG fallback." >&2
	fi
else
	echo "Skipping Finder layout (--skip-finder)."
fi

sync
sleep 1

# Detach RW DMG with retries in case Spotlight/Finder briefly holds the volume
detach_ok=0
for attempt in 1 2 3 4 5; do
	if hdiutil detach "$MOUNT_DEV" >/dev/null 2>&1; then
		detach_ok=1
		MOUNT_DEV=""
		break
	fi
	sleep 2
done
if [[ "$detach_ok" -ne 1 ]]; then
	echo "Forcing detach of $MOUNT_DEV..."
	hdiutil detach -force "$MOUNT_DEV" >/dev/null
	MOUNT_DEV=""
fi

echo "Compressing final UDZO disk image..."
rm -f "$OUTPUT_PATH"
hdiutil convert "$RW_DMG" \
	-format UDZO \
	-imagekey zlib-level=9 \
	-ov \
	-o "$OUTPUT_PATH" >/dev/null

echo "Created DMG: $OUTPUT_PATH ($(du -h "$OUTPUT_PATH" | awk '{print $1}'))"
