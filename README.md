# PanoView Extractor

**PanoView Extractor** is a native macOS Metal-accelerated tool for extracting rectilinear views from 360° panoramas, editing them in external software (e.g., Photoshop, Lightroom, Affinity), and seamlessly stitching the patched views back into the original panorama.

<img width="772" height="957" alt="screen1" src="https://github.com/user-attachments/assets/70908c80-a083-4c0c-9bcb-f0462f8bea95" />
<img width="772" height="957" alt="screen2" src="https://github.com/user-attachments/assets/ad5747cb-48bd-4d98-9889-5bd865488451" />

## Features

- **Real-time Metal 360° Preview**: Interactive pan (drag) and zoom (scroll wheel, `Shift` to zoom in, `Cmd` to zoom out), plus precise numeric `Yaw`, `Pitch`, and `FoV` controls.
- **Supported Input Formats**:
  - Equirectangular panoramas (`JPG`, `JPEG`, `TIF`, `TIFF`, 8-bit & 16-bit)
  - Cubemap layouts: `6x1` horizontal strip, `1x6` vertical strip, `4x3` horizontal cross, `3x4` vertical cross
  - 6 separate cubeface files (`_front/_right/_back/_left/_up/_down`, `_f/_r/_b/_l/_u/_d`, `_0.._5`, `_1.._6`, etc.)
- **Lossless Lanczos-3 Resampling**: High-quality GPU-accelerated extraction and re-projection with smooth feathered blending (`0.06` edge feathering) back into the source geometry.
- **Non-Destructive Workflow**:
  - **EXPORT** saves temporary rectilinear patches (`*_temp1.tif`, `*_temp2.tif`, ...) as LZW-compressed TIFFs in the source directory.
  - **IMPORT** detects modified patches (via SHA-256), stitches them back, and writes `*_edit.tif` (LZW-compressed TIFF, preserving bit depth, color profile, and metadata), then moves temporary patch files to Trash.
- **Batch Queue**: Drop multiple panoramas or a folder to process them sequentially with smooth crossfade transitions.

## Requirements

- macOS 13.0 (Ventura) or later
- Apple Silicon (`arm64`) Mac with Metal GPU support
- Xcode Command Line Tools (`swiftc`) to build from source

## Building from Source

```bash
chmod +x build.sh
./build.sh
```

This compiles the Swift and Metal sources and creates `PanoView Extractor.app` in the project directory (ad-hoc signed).

## License

MIT License — see [LICENSE](LICENSE).

Copyright (c) 2026 FOTO360.
