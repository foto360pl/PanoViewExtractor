#!/bin/bash
set -e

APP_NAME="PanoView Extractor"
APP_DIR="${APP_NAME}.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "1/3 Czyszczenie poprzedniej kompilacji..."
rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

echo "2/3 Kopiowanie shaderów Metal i kompilacja Swift (arm64)..."
cp Shaders.metal "${RESOURCES_DIR}/Shaders.metal"
if [ -f "DropzoneIcon.png" ]; then cp "DropzoneIcon.png" "${RESOURCES_DIR}/DropzoneIcon.png"; fi

swiftc -O -target arm64-apple-macosx13.0 \
  ImageIOEngine.swift \
  PanoramaEngine.swift \
  MainViewController.swift \
  main.swift \
  -framework Cocoa \
  -framework Metal \
  -framework MetalKit \
  -framework CoreGraphics \
  -framework ImageIO \
  -framework UniformTypeIdentifiers \
  -o "${MACOS_DIR}/${APP_NAME}"

echo "3/3 Tworzenie Info.plist i podpisywanie ad-hoc..."
cat > "${CONTENTS_DIR}/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>PanoView Extractor</string>
    <key>CFBundleDisplayName</key>
    <string>PanoView Extractor</string>
    <key>CFBundleIdentifier</key>
    <string>pl.foto360.PanoViewExtractor</string>
    <key>CFBundleVersion</key>
    <string>1.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleExecutable</key>
    <string>PanoView Extractor</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Panorama Image</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.jpeg</string>
                <string>public.tiff</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

if [ -f "AppIcon.icns" ]; then
    cp "AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "${CONTENTS_DIR}/Info.plist"
fi

xattr -cr "${APP_DIR}"
codesign --force --deep --sign - "${APP_DIR}"

echo "Gotowe: ${APP_DIR}"
