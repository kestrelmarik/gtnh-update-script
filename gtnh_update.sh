#!/usr/bin/env bash

set -euo pipefail

for cmd in gh jq unzip zip rsync; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "[ERROR] Missing dependency: $cmd"
        exit 1
    fi
done

cleanup() {
    [[ -n "${TMP_FILE:-}" && -f "${TMP_FILE:-}" ]] && rm -f "$TMP_FILE"
}

trap cleanup EXIT

REPO="GTNewHorizons/DreamAssemblerXXL"
ZIP_BASE="$HOME/zips"
BACKUP_DIR="$HOME/gtnh_upd_bak"
WORKFLOW_FILE="daily-modpack-build.yml"

echo "========================================"
echo "GTNH Server Update Script"
echo "Repository: $REPO"
echo "========================================"

echo "[INFO] Verifying sudo access..."
sudo -v
while true; do
    sudo -n true
    sleep 60
    kill -0 "$$" || exit
done 2>/dev/null &

# --------------------------------------------------
# Prompt user input
# --------------------------------------------------

echo
echo "Select mode:"
echo "1) Download latest daily build automatically"
echo "2) Manual artifact selection"

read -rp "Enter choice [1-2]: " MODE

if [[ "$MODE" == "1" ]]; then

    echo
    echo "[INFO] Fetching latest successful daily build run..."

    RUN_JSON=$(gh api \
    "repos/$REPO/actions/workflows/$WORKFLOW_FILE/runs?status=success&per_page=1")

    RUN_JSON=$(gh api \
    "repos/$REPO/actions/workflows/$WORKFLOW_FILE/runs?status=success&per_page=1")

    RUN_ID=$(jq -r '.workflow_runs[0].id' <<< "$RUN_JSON")

    RUN_TITLE=$(jq -r '.workflow_runs[0].display_title' <<< "$RUN_JSON")

    DAILY_NUMBER=$(jq -r '.workflow_runs[0].run_number' <<< "$RUN_JSON")

    BUILD_DATE=$(jq -r '.workflow_runs[0].created_at' <<< "$RUN_JSON" | cut -d 'T' -f1)

    if [[ "$RUN_ID" == "null" || -z "$RUN_ID" ]]; then
        echo "[ERROR] Failed to retrieve workflow run ID."
        exit 1
    fi

    if [[ "$DAILY_NUMBER" == "null" || -z "$DAILY_NUMBER" ]]; then
        echo "[ERROR] Failed to retrieve daily build number."
        exit 1
    fi

    ARTIFACT_NAME="GTNH-daily-${BUILD_DATE}+${DAILY_NUMBER}-server-java17-25.zip"

    echo "[INFO] Using artifact:"
    echo "       $ARTIFACT_NAME"

    FOLDER_NAME="gtnh-daily-${DAILY_NUMBER}"

    ARTIFACT_DIR="$ZIP_BASE/$FOLDER_NAME"

    echo
    echo "[INFO] Using artifact folder name:"
    echo "       $FOLDER_NAME"

else

    read -rp "Enter GitHub Actions Run ID: " RUN_ID
    RUN_ID="$(echo "$RUN_ID" | xargs)"

    read -rp "Enter artifact name: " ARTIFACT_NAME
    ARTIFACT_NAME="$(echo "$ARTIFACT_NAME" | xargs)"

    DAILY_NUMBER=$(echo "$ARTIFACT_NAME" | grep -oE '\+[0-9]+' | tr -d '+')

    if [[ -z "$DAILY_NUMBER" ]]; then
        echo "[ERROR] Failed to extract daily number from artifact name."
        exit 1
    fi

    FOLDER_NAME="gtnh-daily-${DAILY_NUMBER}"

    ARTIFACT_DIR="$ZIP_BASE/$FOLDER_NAME"

    echo
    echo "[INFO] Using artifact folder name:"
    echo "       $FOLDER_NAME"

fi

# --------------------------------------------------
# Download artifact
# --------------------------------------------------

echo
echo "[INFO] Downloading artifact..."
gh run download "$RUN_ID" \
    --repo "$REPO" \
    --name "$ARTIFACT_NAME" \
    --dir "$ARTIFACT_DIR"

if [[ ! -d "$ARTIFACT_DIR" ]] || [[ -z "$(find "$ARTIFACT_DIR" -mindepth 1 -print -quit)" ]]; then
    echo "[ERROR] Artifact download failed or directory is empty."
    exit 1
fi

echo "[INFO] Artifact downloaded to:"
echo "       $ARTIFACT_DIR"

# --------------------------------------------------
# Detect nested zip packaging
# --------------------------------------------------

echo
echo "[INFO] Checking artifact contents..."

ZIP_COUNT=$(find "$ARTIFACT_DIR" -maxdepth 1 -type f -name "*.zip" | wc -l)
ITEM_COUNT=$(find "$ARTIFACT_DIR" -mindepth 1 -maxdepth 1 | wc -l)

if [[ "$ZIP_COUNT" -eq 1 && "$ITEM_COUNT" -eq 1 ]]; then
    echo "[INFO] Detected single internal zip package."

    INNER_ZIP=$(find "$ARTIFACT_DIR" -maxdepth 1 -type f -name "*.zip")

    echo "[INFO] Extracting:"
    echo "       $INNER_ZIP"

    unzip -o "$INNER_ZIP" -d "$ARTIFACT_DIR"

    echo "[INFO] Moving zip to zips archive..."
    mv "$INNER_ZIP" "$ZIP_BASE/"

    echo "[INFO] Nested zip extracted."
else
    echo "[INFO] Artifact already extracted normally."
fi

# --------------------------------------------------
# Permissions
# --------------------------------------------------

echo
echo "[INFO] Setting ownership and permissions..."

sudo chown -R opc:opc "$ARTIFACT_DIR"
find "$ARTIFACT_DIR" -type d -exec chmod 755 {} +
find "$ARTIFACT_DIR" -type f -exec chmod 644 {} +

# --------------------------------------------------
# Copy artifact folder to ~/
# --------------------------------------------------

echo
echo "[INFO] Copying artifact folder to home directory..."

cp -r "$ARTIFACT_DIR" "$HOME/"

COPIED_ARTIFACT_DIR="$HOME/$FOLDER_NAME"

echo "[INFO] Copied artifact folder:"
echo "       $COPIED_ARTIFACT_DIR"

# --------------------------------------------------
# Locate existing server directory
# --------------------------------------------------

echo
echo "[INFO] Locating GTNH server directory..."

mapfile -t SERVER_MATCHES < <(find "$HOME" -maxdepth 1 -type d -name "gtnh_srv*")

if [[ ${#SERVER_MATCHES[@]} -eq 0 ]]; then
    echo "[ERROR] No GTNH server directory found."
    exit 1
elif [[ ${#SERVER_MATCHES[@]} -gt 1 ]]; then
    echo "[ERROR] Multiple GTNH server directories found:"
    printf ' - %s
' "${SERVER_MATCHES[@]}"
    exit 1
fi

SERVER_DIR="${SERVER_MATCHES[0]}"

echo "[INFO] Found server directory:"
echo "       $SERVER_DIR"

# --------------------------------------------------
# Create backup BEFORE deleting anything
# --------------------------------------------------

echo
echo "[INFO] Creating backup..."

TIMESTAMP=$(date +%F_%H-%M-%S)
BACKUP_DIR="$HOME/baks/gtnh_upd_bak_$TIMESTAMP"

mkdir -p "$BACKUP_DIR"

rsync -a --delete "$SERVER_DIR/" "$BACKUP_DIR/"

if [[ ! -d "$BACKUP_DIR" ]] || [[ -z "$(find "$BACKUP_DIR" -mindepth 1 -print -quit)" ]]; then
    echo "[ERROR] Backup failed."
    exit 1
fi

echo "[INFO] Backup created:"
echo "       $BACKUP_DIR"

# --------------------------------------------------
# Validate downloaded artifact contents
# --------------------------------------------------

REQUIRED_ITEMS=(
    config
    libraries
    mods
    java9args.txt
    lwjgl3ify-forgePatches.jar
    startserver-java9.sh
)

for item in "${REQUIRED_ITEMS[@]}"; do
    if [[ ! -e "$COPIED_ARTIFACT_DIR/$item" ]]; then
        echo "[ERROR] Artifact missing required item: $item"
        exit 1
    fi
done

# --------------------------------------------------
# Delete old files/folders
# --------------------------------------------------

echo
echo "[INFO] Removing old server files..."

rm -rf "$SERVER_DIR/config"
rm -rf "$SERVER_DIR/libraries"
rm -rf "$SERVER_DIR/mods"
rm -rf "$SERVER_DIR/scripts"

rm -f "$SERVER_DIR/lwjgl3ify-forgePatches.jar"
rm -f "$SERVER_DIR/java9args.txt"
rm -f "$SERVER_DIR/startserver-java9.bat"
rm -f "$SERVER_DIR/startserver-java9.sh"

echo "[INFO] Old files removed."

# --------------------------------------------------
# Copy new files/folders from artifact
# --------------------------------------------------

echo
echo "[INFO] Copying updated files from artifact..."

cp -r "$COPIED_ARTIFACT_DIR/config" "$SERVER_DIR/"
cp -r "$COPIED_ARTIFACT_DIR/libraries" "$SERVER_DIR/"
cp -r "$COPIED_ARTIFACT_DIR/mods" "$SERVER_DIR/"

if [[ -d "$COPIED_ARTIFACT_DIR/scripts" ]]; then
    echo "[INFO] Copying scripts directory..."
    cp -r "$COPIED_ARTIFACT_DIR/scripts" "$SERVER_DIR/"
else
    echo "[INFO] No scripts directory found in artifact. Skipping."
fi

cp "$COPIED_ARTIFACT_DIR/lwjgl3ify-forgePatches.jar" "$SERVER_DIR/"
cp "$COPIED_ARTIFACT_DIR/java9args.txt" "$SERVER_DIR/"
cp "$COPIED_ARTIFACT_DIR/startserver-java9.bat" "$SERVER_DIR/"
cp "$COPIED_ARTIFACT_DIR/startserver-java9.sh" "$SERVER_DIR/"

echo "[INFO] Updated files copied."

# --------------------------------------------------
# Restore JourneyMapServer from backup
# --------------------------------------------------

echo
echo "[INFO] Restoring JourneyMapServer config from backup..."

if [[ ! -d "$SERVER_DIR/config" ]]; then
    echo "[ERROR] Server config directory missing after artifact copy."
    exit 1
fi

cp -r \
    "$BACKUP_DIR/config/JourneyMapServer" \
    "$SERVER_DIR/config/"

echo "[INFO] JourneyMapServer restored."

# --------------------------------------------------
# Add JVM args to top of java9args.txt
# --------------------------------------------------

JAVA_ARGS_FILE="$SERVER_DIR/java9args.txt"

echo
echo "[INFO] Updating java9args.txt..."

grep -qxF '-XX:+UseZGC' "$JAVA_ARGS_FILE" || \
    sed -i '1i-XX:+UseZGC' "$JAVA_ARGS_FILE"

grep -qxF '-XX:+UseCompactObjectHeaders' "$JAVA_ARGS_FILE" || \
    sed -i '1i-XX:+UseCompactObjectHeaders' "$JAVA_ARGS_FILE"

echo "[INFO] java9args.txt updated."

# --------------------------------------------------
# Final permissions
# --------------------------------------------------

echo
echo "[INFO] Reapplying ownership and permissions..."

sudo chown -R opc:opc "$SERVER_DIR"
find "$SERVER_DIR" -type d -exec chmod 755 {} +
find "$SERVER_DIR" -type f -exec chmod 644 {} +

chmod +x "$SERVER_DIR/startserver-java9.sh"

# --------------------------------------------------
# Post-update cleanup
# --------------------------------------------------

echo
echo "[INFO] Starting cleanup phase..."

# Remove copied artifact folder in HOME
if [[ -d "$COPIED_ARTIFACT_DIR" ]]; then
    echo "[INFO] Removing copied artifact folder from HOME..."

    rm -rf "$COPIED_ARTIFACT_DIR"

    echo "[INFO] Removed:"
    echo "       $COPIED_ARTIFACT_DIR"
else
    echo "[INFO] No copied artifact folder found in HOME."
fi

# Zip artifact folder in ~/zips
if [[ -d "$ARTIFACT_DIR" ]]; then
    echo "[INFO] Zipping artifact folder..."

    ZIP_OUTPUT="${ARTIFACT_DIR}.zip"

    # Avoid overwriting existing zip
    if [[ -f "$ZIP_OUTPUT" ]]; then
        rm -f "$ZIP_OUTPUT"
    fi

    (
        cd "$ZIP_BASE"
        zip -r "${FOLDER_NAME}.zip" "$FOLDER_NAME" >/dev/null
    )

    echo "[INFO] Artifact zipped to:"
    echo "       $ZIP_OUTPUT"
else
    echo "[WARN] Artifact directory not found, skipping zip."
fi

# Update server folder name
mv "$SERVER_DIR" "gtnh-srv-${DAILY_NUMBER}"

echo "[INFO] Cleanup complete."

# --------------------------------------------------
# Done
# --------------------------------------------------

echo
echo "========================================"
echo "[SUCCESS] Server update completed."
echo "Server Dir : $SERVER_DIR"
echo "Backup Dir : $BACKUP_DIR"
echo "Artifact   : $COPIED_ARTIFACT_DIR"
echo "========================================"