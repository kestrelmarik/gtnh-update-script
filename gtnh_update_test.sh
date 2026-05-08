#!/usr/bin/env bash

set -euo pipefail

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

    RUN_ID=$(echo "$RUN_JSON" | grep '"id":' | head -n 1 | sed 's/[^0-9]//g')

    RUN_TITLE=$(echo "$RUN_JSON" | grep '"display_title":' | head -n 1 | cut -d '"' -f4)

    echo "[INFO] Latest run title:"
    echo "       $RUN_TITLE"

    DAILY_NUMBER=$(echo "$RUN_TITLE" | grep -o '[0-9]\+$')

    if [[ -z "$DAILY_NUMBER" ]]; then
        echo "[ERROR] Failed to extract daily build number."
        exit 1
    fi

    BUILD_DATE=$(echo "$RUN_JSON" | grep '"created_at":' | head -n 1 | cut -d '"' -f4 | cut -d 'T' -f1)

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
chmod -R u=rwx "$ARTIFACT_DIR"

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

SERVER_DIR=$(find "$HOME" -maxdepth 1 -type d -name "gtnh_srv*" | head -n 1)

if [[ -z "$SERVER_DIR" ]]; then
    echo "[ERROR] Could not find a folder matching ~/gtnh_srv*"
    exit 1
fi

echo "[INFO] Found server directory:"
echo "       $SERVER_DIR"

# --------------------------------------------------
# Create backup BEFORE deleting anything
# --------------------------------------------------

echo
echo "[INFO] Creating backup..."

rm -rf "$BACKUP_DIR"

cp -r "$SERVER_DIR" "$BACKUP_DIR"

echo "[INFO] Backup created:"
echo "       $BACKUP_DIR"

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

TMP_FILE=$(mktemp)

{
    echo "-XX:+UseZGC"
    echo "-XX:+UseCompactObjectHeaders"
    cat "$JAVA_ARGS_FILE"
} > "$TMP_FILE"

mv "$TMP_FILE" "$JAVA_ARGS_FILE"

echo "[INFO] java9args.txt updated."

# --------------------------------------------------
# Final permissions
# --------------------------------------------------

echo
echo "[INFO] Reapplying ownership and permissions..."

sudo chown -R opc:opc "$SERVER_DIR"
chmod -R u=rwx "$SERVER_DIR"

# --------------------------------------------------
# Post-update cleanup
# --------------------------------------------------

echo
echo "[INFO] Starting cleanup phase..."

# Ensure backup archive folder exists
BAKS_DIR="$HOME/baks"
mkdir -p "$BAKS_DIR"

# Move backup server snapshot
if [[ -d "$BACKUP_DIR" ]]; then
    echo "[INFO] Archiving server backup to ~/baks..."

    TIMESTAMP=$(date +%F_%H-%M-%S)
    mv "$BACKUP_DIR" "$BAKS_DIR/gtnh_upd_bak_$TIMESTAMP"

    echo "[INFO] Backup moved to:"
    echo "       $BAKS_DIR/gtnh_upd_bak_$TIMESTAMP"
else
    echo "[WARN] No backup directory found to archive."
fi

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

    zip -r "$ZIP_OUTPUT" "$ARTIFACT_DIR" >/dev/null

    echo "[INFO] Artifact zipped to:"
    echo "       $ZIP_OUTPUT"
else
    echo "[WARN] Artifact directory not found, skipping zip."
fi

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