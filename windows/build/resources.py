import struct, pathlib, sys

base = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(base))
import cursors

root = base.parent.parent
imgs = root / '.desktop-build/win-icons'
voices = root / 'voice/Sounds'
portraits = root / 'work/Portraits'
meadow = root / 'work/Meadow'
looks = root / '.desktop-build/win-looks'
# Keep this order in sync with resourceIdForPath() in windows/src/console.hpp.
ui_files = ('ui.html', 'house.css', 'icons.js', 'stage.js', 'house.js',
            'wardrobe.css', 'wardrobe.js', 'stickers.css', 'gif.js', 'stickers.js', 'bridge.js', 'bridge.css')

def order(id):
    if type(id) == int:
        return struct.pack('<HH', 0xffff, id)
    return (id + '\x00').encode('utf-16le')

def pad(p):
    return p + b'\0' * (-len(p) % 4)

def entry(t, n, data, flags=0x1030):
    a = pad(order(t) + order(n))
    return struct.pack('<II', len(data), len(a) + 24) + a + struct.pack('<IHHII', 0, flags, 0, 0, 0) + pad(data)

# IDs 201–212: four sheets per pet (ONLY bai, liu, fan). 213–214: sleeping dog stills.
sheets = [pet + suffix for pet in ('bai', 'liu', 'fan') for suffix in ('', '-motion', '-hunt', '-flow')]
sheets += ['bai-back-sleep', 'bai-side-sleep', 'bai-between', 'liu-between', 'fan-between']

def resources():
    group = struct.pack('<HHH', 0, 1, 5)
    for i, w in enumerate([16, 32, 64, 128, 256], 1):
        name = 'icon_32x32@2x.png' if w == 64 else f'icon_{w}x{w}.png'
        data = (imgs / name).read_bytes()
        assert data[:4] == b'\x89PNG' and struct.unpack('>II', data[16:24]) == (w, w)
        group += struct.pack('<BBBBHHIH', w % 256, w % 256, 0, 0, 1, 32, len(data), i)
        yield 3, i, data
    yield 14, 101, group

    for index, name in enumerate(['bai', 'liu', 'fan'], 102):
        yield 'WAVE', index, (voices / (name + '.wav')).read_bytes()

    for index, name in enumerate(sheets, 201):
        image = (portraits / (name + '.png')).read_bytes()
        expected = (1280, 960) if index not in (213, 214) else (320, 320)
        assert image[:8] == b'\x89PNG\r\n\x1a\n' and struct.unpack('>II', image[16:24]) == expected, name
        yield 10, index, image

    # Raw paw images for the three WebView previews, then the full cursor sets.
    for index, name in enumerate(('bai', 'liu', 'fan'), 501):
        data = (portraits / (name + '-paw.png')).read_bytes()
        assert data[:8] == b'\x89PNG\r\n\x1a\n' and struct.unpack('>II', data[16:24]) == (128, 128), name
        yield 1, index, struct.pack('<HH', 16, 16) + data

    yield from cursors.resources(root / '.desktop-build/win-cursors')

    # Meadow backdrops: 301 = Day.png, 302 = Night.png
    for index, name in enumerate(['Day.png', 'Night.png'], 301):
        image = (meadow / name).read_bytes()
        assert image[:8] == b'\x89PNG\r\n\x1a\n', name
        yield 10, index, image

    for index, name in enumerate(ui_files, 401):
        data = (root / 'windows/src' / name).read_bytes()
        text = data.decode('utf-8-sig').strip()
        assert text and '\0' not in text, f'Invalid console resource: {name}'
        if index == 401:
            assert text.lower().startswith('<!doctype html>'), name
        yield 10, index, data

    # Each RGBA atlas packs 48 poses in eight columns and six rows.
    for pet in range(3):
        for item in range(1, 25):
            path = looks / f'{pet}-{item}.png'
            data = path.read_bytes()
            assert data[:8] == b'\x89PNG\r\n\x1a\n' and data[12:16] == b'IHDR', path
            assert struct.unpack_from('>IIBB', data, 16) == (8 * 192, 8 * 192, 8, 6), path
            yield 10, 600 + 32 * pet + item, data

    yield 24, 1, b'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
<dependency><dependentAssembly><assemblyIdentity type="win32" name="Microsoft.Windows.Common-Controls" version="6.0.0.0" processorArchitecture="*" publicKeyToken="6595b64144ccf1df" language="*"/></dependentAssembly></dependency>
<trustInfo xmlns="urn:schemas-microsoft-com:asm.v3"><security><requestedPrivileges><requestedExecutionLevel level="asInvoker" uiAccess="false"/></requestedPrivileges></security></trustInfo>
<application xmlns="urn:schemas-microsoft-com:asm.v3"><windowsSettings>
<dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">true/pm</dpiAware>
<dpiAwareness xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">PerMonitorV2</dpiAwareness>
</windowsSettings></application></assembly>'''

def make():
    with (base / 'trio.res').open('wb') as stream:
        stream.write(entry(0, 0, b'', 0))
        for kind, ident, data in resources():
            stream.write(entry(kind, ident, data))

if __name__ == '__main__':
    make()
