"""Validate the exact reserved public payload bytes with the reader build before storing them."""
from pathlib import Path
import struct
import subprocess

DOCUMENT = 'recipes/render-recipes.json'
SIDECAR = DOCUMENT + '.sig'
LIMITS = {DOCUMENT: 256 * 1024, SIDECAR: 8192}
PREFIX = 'native/payload/'


class RecipeError(ValueError):
    pass


def reader():
    root = Path(__file__).resolve().parents[1] / 'out/build'
    return next((path for preset in ('win64-release', 'win64-debug')
                 if (path := root / preset / 'loader/cli/nlctl.exe').is_file()), None)


def capture(path, name):
    with Path(path).open('rb') as stream:
        data = stream.read(LIMITS[name] + 1)
    if len(data) > LIMITS[name]:
        raise RecipeError('reserved recipe input exceeds its size limit')
    return data


def validate(pair, nlctl=None):
    """Validate captured bytes. Callers publish these bytes, never a second read of the source."""
    if not pair:
        return
    if DOCUMENT not in pair:
        raise RecipeError('a recipe signature requires the recipe document')
    doc, sig = pair[DOCUMENT], pair.get(SIDECAR)
    if len(doc) > LIMITS[DOCUMENT] or (sig is not None and len(sig) > LIMITS[SIDECAR]):
        raise RecipeError('reserved recipe input exceeds its size limit')
    exe = nlctl or reader()
    if not exe:
        raise RecipeError('build the target nlctl before importing or packaging render recipes')
    wire = struct.pack('<II', len(doc), 0xffffffff if sig is None else len(sig)) + doc + (sig or b'')
    done = subprocess.run([str(exe), 'check-recipes'], input=wire, capture_output=True, timeout=30)
    if done.returncode:
        raise RecipeError('target nlctl refused the recipe document or its public signature')
