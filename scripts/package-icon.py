"""Resize the logo with macOS sips and package PNG representations as ICNS."""
import struct
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parent.parent
assets = root / 'Assets'
iconset = assets / 'AppIcon.iconset'
iconset.mkdir(exist_ok=True)
for size in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        name = f'icon_{size}x{size}' + ('@2x' if scale == 2 else '') + '.png'
        subprocess.run(['sips', '-z', str(size * scale), str(size * scale),
                        str(assets / 'DevHub-logo.png'), '--out', str(iconset / name)],
                       check=True, stdout=subprocess.DEVNULL)
entries = [('icp4', 'icon_16x16.png'), ('icp5', 'icon_32x32.png'),
           ('ic07', 'icon_128x128.png'), ('ic08', 'icon_256x256.png'),
           ('ic09', 'icon_512x512.png'), ('ic10', 'icon_512x512@2x.png'),
           ('ic11', 'icon_16x16@2x.png'), ('ic12', 'icon_32x32@2x.png'),
           ('ic13', 'icon_128x128@2x.png'), ('ic14', 'icon_256x256@2x.png')]
chunks = []
for kind, name in entries:
    data = (iconset / name).read_bytes()
    chunks.append(kind.encode() + struct.pack('>I', len(data) + 8) + data)
payload = b''.join(chunks)
(assets / 'AppIcon.icns').write_bytes(b'icns' + struct.pack('>I', len(payload) + 8) + payload)
