#!/bin/zsh
# Makes the website's images (site/images) from the single screens that
# `make readme-images` leaves in .build/readme-shots, plus the app icon.
#   scripts/site_images.sh
# Needs cwebp (brew install webp).
set -euo pipefail
root=${0:A:h:h}
shots="$root/.build/readme-shots"
out="$root/site/images"
mkdir -p "$out"

# The hero is drawn largest, so it keeps more pixels.
cwebp -quiet -q 80 -resize 2200 0 "$shots/face-photos.png" -o "$out/face-photos.webp"

for name in \
    face-modular face-weather face-flow face-home face-cameras face-critters face-fade face-modular-widgets \
    weather-far weather-near face-night home-night home-light home-dark home-screen people gate \
    assistant-answer home-app now-playing cooking doorbell control-center; do
  cwebp -quiet -q 78 -resize 1600 0 "$shots/$name.png" -o "$out/$name.webp"
done

# The link preview: JPEG, since not every site that unfurls links reads WebP.
sips -Z 1200 -s format jpeg -s formatOptions 82 "$shots/face-photos.png" --out "$out/og.jpg" >/dev/null

icon="$root/App/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
sips -Z 180 "$icon" --out "$out/icon-180.png" >/dev/null
sips -Z 64 "$icon" --out "$out/icon-64.png" >/dev/null
du -sh "$out"
