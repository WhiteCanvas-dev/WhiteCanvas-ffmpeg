# WhiteCanvas-ffmpeg

The FFmpeg programs (`ffmpeg.exe` and `ffprobe.exe`) that [WhiteCanvas](https://github.com/WhiteCanvas-dev/WhiteCanvas) ships next to its own program, and the scripts that build them.

WhiteCanvas runs these programs as separate processes to read video information, make thumbnails, change containers, and convert videos to MP4. They are not part of WhiteCanvas and are not covered by WhiteCanvas's terms.

## License

The programs are licensed under the **GNU Lesser General Public License version 2.1 or later**. Only the parts WhiteCanvas needs are built in, and nothing under the GPL:

| Source | License | Used for |
|---|---|---|
| [FFmpeg](https://ffmpeg.org/) | LGPL 2.1 or later | The programs, file formats, built-in decoders, Direct3D 11 / DXVA2 decoding |
| [libwebp](https://chromium.googlesource.com/webm/libwebp) | BSD-3-Clause | WebP output |
| [dav1d](https://code.videolan.org/videolan/dav1d) | BSD-2-Clause | AV1 decoding |
| [zlib](https://zlib.net/) | zlib License | Deflate data (PNG and others) |
| [nv-codec-headers](https://github.com/FFmpeg/nv-codec-headers) | MIT | NVIDIA decoding and encoding (headers only) |
| [AMF headers](https://github.com/GPUOpen-LibrariesAndSDKs/AMF) | MIT | AMD encoding (headers only) |

H.264 / HEVC encoding uses only what Windows or the GPU driver provides at run time: Media Foundation (`h264_mf`; part of Windows, and it uses the GPU's encoder when there is one), NVIDIA NVENC (`h264_nvenc`) and AMD AMF (`h264_amf`). x264 and x265 are GPL and are not built in. AAC uses FFmpeg's built-in encoder.

The versions are in [`versions.env`](versions.env). The license texts are in the `licenses/` folder of each release.

The build scripts in this repository are under the MIT License ([LICENSE](LICENSE)).

## Source code

Each [release](../../releases) contains the complete corresponding source of the programs in it:

- every source archive the build used, exactly as downloaded (their sha256 is in `BUILDINFO.txt` and `SHA256SUMS.txt`)
- `WhiteCanvas-ffmpeg-<tag>-build-scripts.tar.gz`: this repository at that tag (`build.sh`, `versions.env`, and the workflow)

FFmpeg itself is not modified.

## Building

On Linux with mingw-w64, nasm, meson, ninja, cmake, pkg-config, curl and xz:

```bash
./build.sh
```

The programs are written to `out/dist/`. The [workflow](.github/workflows/build.yml) runs the same script on Ubuntu 24.04. Pushing a tag `v<FFmpeg version>-<n>` (for example `v8.1.3-1`) publishes a release.
