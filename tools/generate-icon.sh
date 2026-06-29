#!/bin/bash
# 生成 App Icon —— 品牌粉红 + 堆叠视频卡片 + 播放三角
# ─────────────────────────────────────────────────
# 用法: ./tools/generate-icon.sh
# 产出: Sources/DouyinCollector/Resources/icon.icns + 各尺寸 PNG

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
RESOURCES_DIR="$PROJECT_ROOT/Sources/DouyinCollector/Resources"
TMP_DIR="$(mktemp -d)"
ICONSET_DIR="$TMP_DIR/AppIcon.iconset"

mkdir -p "$ICONSET_DIR"

echo "==> 生成 1024×1024 主图 (Swift + Core Graphics)..."

# ── 用 Swift + Core Graphics 画图标 ─────────────────
swift - << 'SWIFT'
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Foundation

let size = 1024
let s = CGFloat(size)
let cs = CGColorSpaceCreateDeviceRGB()
let bytesPerRow = Int(size) * 4
let bitmapInfo: UInt32 = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

guard let ctx = CGContext(
    data: nil,
    width: size, height: size,
    bitsPerComponent: 8,
    bytesPerRow: bytesPerRow,
    space: cs, bitmapInfo: bitmapInfo
) else { fputs("ctx\n", stderr); exit(1) }

// ── 颜色(抖音品牌色) ───────────────────────────
let brandPink     = CGColor(red: 0.996, green: 0.173, blue: 0.333, alpha: 1.0)  // #FE2C55
let brandPinkDeep = CGColor(red: 0.84,  green: 0.10,  blue: 0.22,  alpha: 1.0)  // 暗一档
let brandCyan     = CGColor(red: 0.145, green: 0.957, blue: 0.933, alpha: 1.0)  // #25F4EE
let white         = CGColor(red: 1.0,   green: 1.0,   blue: 1.0,   alpha: 1.0)

// ── 1. 背景:粉红纵向渐变 ───────────────────────
let colors = [brandPink, brandPinkDeep] as CFArray
if let gradient = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1]) {
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: 0, y: s),
        end: CGPoint(x: 0, y: 0),
        options: []
    )
}

// ── 2. 左上角一个青色光晕(品牌双色) ─────────────
let glowCenter = CGPoint(x: s * 0.18, y: s * 0.82)
if let cyanGradient = CGGradient(
    colorsSpace: cs,
    colors: [brandCyan.copy(alpha: 0.35)!, brandCyan.copy(alpha: 0.0)!] as CFArray,
    locations: [0, 1]
) {
    ctx.drawRadialGradient(
        cyanGradient,
        startCenter: glowCenter,
        startRadius: 0,
        endCenter: glowCenter,
        endRadius: 280,
        options: []
    )
}

// ── 3. 三层堆叠视频卡片 ─────────────────────────
let sqSize: CGFloat = 580
let sqRadius: CGFloat = 96
let offset: CGFloat = 80
let cx = s / 2
let cy = s / 2

// 底层
let backX = cx - sqSize/2 - offset
let backY = cy - sqSize/2 - offset
let backRect = CGRect(x: backX, y: backY, width: sqSize, height: sqSize)
ctx.setFillColor(white.copy(alpha: 0.22)!)
ctx.addPath(CGPath(roundedRect: backRect, cornerWidth: sqRadius, cornerHeight: sqRadius, transform: nil))
ctx.fillPath()

// 中层
let midX = cx - sqSize/2
let midY = cy - sqSize/2
let midRect = CGRect(x: midX, y: midY, width: sqSize, height: sqSize)
ctx.setFillColor(white.copy(alpha: 0.52)!)
ctx.addPath(CGPath(roundedRect: midRect, cornerWidth: sqRadius, cornerHeight: sqRadius, transform: nil))
ctx.fillPath()

// 顶层
let frontX = cx - sqSize/2 + offset
let frontY = cy - sqSize/2 + offset
let frontRect = CGRect(x: frontX, y: frontY, width: sqSize, height: sqSize)
ctx.setFillColor(white)
ctx.addPath(CGPath(roundedRect: frontRect, cornerWidth: sqRadius, cornerHeight: sqRadius, transform: nil))
ctx.fillPath()

// ── 4. 顶层卡片内的粉色播放三角 ──────────────────
let triCx = frontRect.midX - 28
let triCy = frontRect.midY
let triR: CGFloat = 150
let p1 = CGPoint(x: triCx - triR * 0.55, y: triCy - triR * 0.85)
let p2 = CGPoint(x: triCx + triR * 0.88, y: triCy)
let p3 = CGPoint(x: triCx - triR * 0.55, y: triCy + triR * 0.85)
let triPath = CGMutablePath()
triPath.move(to: p1)
triPath.addLine(to: p2)
triPath.addLine(to: p3)
triPath.closeSubpath()

ctx.setFillColor(brandPink)
ctx.addPath(triPath)
ctx.fillPath()

// ── 5. 导出 PNG ─────────────────────────────────
guard let image = ctx.makeImage() else { fputs("image\n", stderr); exit(1) }
let outURL = URL(fileURLWithPath: "icon_1024.png")
guard let dest = CGImageDestinationCreateWithURL(
    outURL as CFURL,
    UTType.png.identifier as CFString,
    1, nil
) else { fputs("dest\n", stderr); exit(1) }
CGImageDestinationAddImage(dest, image, nil)
if !CGImageDestinationFinalize(dest) { fputs("finalize\n", stderr); exit(1) }
SWIFT

# ── 生成所有 iconset 尺寸 ─────────────────────────
echo "==> 生成所有尺寸的 PNG..."
for size in 16 32 64 128 256 512 1024; do
    sips -z $size $size icon_1024.png --out "$ICONSET_DIR/icon_${size}x${size}.png" >/dev/null 2>&1
done
# 2x 变体
cp "$ICONSET_DIR/icon_32x32.png"   "$ICONSET_DIR/icon_16x16@2x.png"
cp "$ICONSET_DIR/icon_64x64.png"   "$ICONSET_DIR/icon_32x32@2x.png"
cp "$ICONSET_DIR/icon_256x256.png" "$ICONSET_DIR/icon_128x128@2x.png"
cp "$ICONSET_DIR/icon_512x512.png" "$ICONSET_DIR/icon_256x256@2x.png"
cp "$ICONSET_DIR/icon_1024x1024.png" "$ICONSET_DIR/icon_512x512@2x.png"

# ── 打包成 .icns ──────────────────────────────────
echo "==> 打包 icon.icns..."
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/icon.icns"

# ── 清理临时文件 ──────────────────────────────────
rm -rf "$TMP_DIR"

echo ""
echo "✓ 完成!"
echo "  · 主图: $(ls -lh "$RESOURCES_DIR/icon.icns" | awk '{print $5}')"
echo "  · 路径: $RESOURCES_DIR/icon.icns"
echo ""
echo "下次 build-app.sh 会自动把这个 icon.icns 拷进 .app bundle。"
