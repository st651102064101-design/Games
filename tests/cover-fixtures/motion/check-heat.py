"""Validate uninterrupted 1-hour runs. Android reports milliseconds, iOS seconds."""
import sys
from pathlib import Path

def verify(path):
    lines = Path(path).read_text().splitlines()
    lines = lines[1+max((i for i,l in enumerate(lines) if l.startswith("RESET ")),default=-1):]
    samples = [l for l in lines if l.startswith(('HEAT ', 'COMPLETE '))]
    if not samples or not samples[-1].startswith('COMPLETE ') or any('ABORT' in l for l in lines):
        raise ValueError(f'{path}: incomplete or aborted')
    last = -1
    count = -1
    for line in samples:
        values = dict(x.split('=', 1) for x in line.split()[1:])
        android = 'ms' in values
        time = float(values['ms' if android else 'seconds']) / (1000 if android else 1)
        gap = float(values['maxGapMs' if android else 'maxGap']) / (1000 if android else 1)
        frames = int(values['frames'])
        if not (0 < time-last <= 20 and frames > count and 0 <= gap <= 3):
            raise ValueError(f'{path}: missing progress or stalled inference at {line}')
        if not 0 <= int(values['peak']) < (3 if android else 2) or int(values['noMap']):
            raise ValueError(f'{path}: missing sensor, high heat or missing depth at {line}')
        last, count = time, frames
    if last < 3600 or count/last < 8:
        raise ValueError(f'{path}: insufficient sustained throughput')
    print(path, samples[-1])

if len(sys.argv) < 2:
    raise SystemExit('Pass a device log file')
for filename in sys.argv[1:]:
    verify(filename)
