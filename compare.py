from pathlib import Path
import json
import re

out = Path('results')
def versions(mode):
    lines = (out / (mode + '.versions')).read_text().splitlines()
    result = {}
    for line in lines:
        marker, name, crc = line.split()
        assert marker == '#SYMVER' and name not in result
        result[name] = int(crc, 16)
    return result

baseline, localized = (versions(mode) for mode in ('baseline', 'localized'))
assert baseline.keys() == localized.keys()
format_crc = lambda value: f'{value:08x}'
changed = {n:[format_crc(baseline[n]),format_crc(localized[n])] for n in baseline if baseline[n]!=localized[n]}
groups = json.loads(Path('targets.json').read_text())
members = {n for group in groups for n in group['members']}
for group in groups:
    n=group['target']
    group.update(baseline=format_crc(baseline[n]),localized=format_crc(localized[n]),matches_stock=localized[n]==int(group['stock'],16))
report=dict(exports=len(baseline),changed=changed,changes_outside_groups=sorted(set(changed)-members),groups=groups)
print(json.dumps(report,indent=2))
(out/'comparison.json').write_text(json.dumps(report,indent=2)+'\n')
