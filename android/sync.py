"""Mirror iOS labels without editing the iOS source tree."""
import json, re, hashlib
from pathlib import Path
from xml.sax.saxutils import escape
from xml.etree import ElementTree as ET

base = Path(__file__).resolve().parent
res = base / 'app/src/main/res'
reference = None
for code in ['en', 'ru', 'uk']:
    src = base.parent / f'SwiftUI16/Resources/{code}.lproj/Localizable.strings'
    pairs = re.findall(r'^("(?:[^"\\]|\\.)*")\s*=\s*("(?:[^"\\]|\\.)*");', src.read_text('utf8'), re.M)
    values = {json.loads(k): json.loads(v) for k, v in pairs}
    assert len(pairs) == len(values) == 702
    if reference is None:
        reference = values.keys()
    assert reference == values.keys()
    lines = ['<resources>']
    for key in sorted(values):
        name = 'ox_' + hashlib.sha256(key.encode()).hexdigest()[:16]
        text = escape(json.dumps(values[key], ensure_ascii=False))
        lines.append(f'    <string name="{name}" formatted="false">{text}</string>')
    lines.append('</resources>')
    output = '\n'.join(lines) + '\n'
    assert len({node.attrib['name'] for node in ET.fromstring(output)}) == len(values)
    for suffix in (['', '-en'] if code == 'en' else ['-'+code]):
        dest = res / ('values'+suffix) / 'strings.xml'
        dest.parent.mkdir(exist_ok=True, parents=True)
        dest.write_bytes(output.encode())
