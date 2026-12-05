"""Generate short, offline video fixtures for the emulator. No test media ships in the APK."""
import base64
import json
from pathlib import Path
import subprocess
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    fixtures = {}
    for name, size in [('LOW', '160x90'), ('HIGH', '320x180')]:
        file = Path(tmp) / (name + '.mp4')
        subprocess.run(['ffmpeg', '-loglevel', 'error', '-f', 'lavfi', '-i', 'color=c=blue:s=' + size,
                        '-f', 'lavfi', '-i', 'sine=frequency=440', '-t', '4', '-c:v', 'libx264',
                        '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '24k', '-movflags', '+faststart', str(file)], check=True)
        fixtures[name] = base64.b64encode(file.read_bytes()).decode()
    Path('/tmp/ibetoo-fixtures.json').write_text(json.dumps(fixtures))
