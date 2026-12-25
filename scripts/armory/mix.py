"""Mix the offline reel from the same named sounds used by both games."""
import argparse
from pathlib import Path
import numpy as np
from scipy.io import wavfile
from catalog import MOBILE

SR=44100


def mix(folder):
    chapters=(folder/'chapters.tsv').read_text().splitlines()
    count=int(chapters[-1].split('\t')[1])
    assert len(list(folder.glob('[0-9][0-9][0-9][0-9].jpg')))==count
    pcm=np.zeros(count*(SR//30),float)
    timings=(folder/'sounds.tsv').read_text().splitlines()
    for line in timings:
        at,name=line.split('\t')
        at=int(at)
        rate,sound=wavfile.read(MOBILE/'Sounds'/(name+'.wav'))
        assert rate==SR and sound.ndim==1 and sound.dtype=='int16'
        gain=.76 if name.startswith('load_') else .72
        end=min(len(pcm),at+len(sound))
        pcm[at:end]+=gain*sound[:end-at].astype(float)/32768
    # Gentle peak control for overlapping tails. Do not flatten each shot.
    pcm=np.tanh(pcm*1.10)*.88
    assert np.max(abs(pcm))<.90
    wavfile.write(folder/'reel.wav',SR,np.round(pcm*32767).astype('<i2'))
    with (folder/'chapters.ffmeta').open('w') as f:
        f.write(';FFMETADATA1\ntitle=Popback 0.6.5 / Armory\n')
        f.write('artist=Popback\ncomment=SceneKit studio preview. AnimatedPistol by JUST (CC BY 4.0). '
                'Model and sound credits https://github.com/st651102064101-design/Games/tree/popback-v0.6.5/ios/Popback/Resources/Sidearm\n')
        for line in chapters:
            start,stop,name=line.split('\t')
            f.write(f'[CHAPTER]\nTIMEBASE=1/30\nSTART={start}\nEND={stop}\ntitle={name}\n')
    print(len(chapters),'chapters,',count,'frames,',len(timings),'audio cues')


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder',type=Path)
    mix(parser.parse_args().folder)
