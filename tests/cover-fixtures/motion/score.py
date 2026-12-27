"""Reject missing or duplicate frames. Compare cover, reveal and shot decisions."""
import json
from pathlib import Path
import statistics
import sys

labels = json.loads(Path(sys.argv[1]).read_text())
for path in sys.argv[2:]:
    frames = [list(map(int,line.split()[1:])) for line in Path(path).read_text().splitlines() if line.startswith('FRAME ')]
    if [v[0] for v in frames] != list(range(len(labels))):
        raise ValueError(f'{path}: incomplete or repeated frames')
    print(path,'median ms',statistics.median(row[3] for row in frames))
    for key in dict.fromkeys(k for k,_ in labels):
        pairs=[(expected,row[1]) for (name,expected),row in zip(labels,frames) if name==key]
        valid=[(a,b) for a,b in pairs if a>=0]
        scores=[sum(a==b==v for a,b in valid) for v in (0,1)]
        print(key, 'correct',sum(scores),'/',len(valid),'clear',scores[0],'/',sum(a==0 for a,b in valid),
              'covered',scores[1],'/',sum(a==1 for a,b in valid),'excluded',len(pairs)-len(valid))
        print('truth',''.join('?' if a<0 else str(a) for a,b in pairs))
        print('model',''.join(str(b) for a,b in pairs))
    print('inconsistent rays',sum(row[1]!=row[2] for row in frames),'no estimate',sum(row[4]==0 for row in frames))
