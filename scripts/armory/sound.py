"""Cut offline field recordings to mono game cues. Never fetch audio at runtime.

Run with Python, NumPy and SciPy, pointing at a local directory of the originals
listed in SOUND_CREDITS.txt. Inputs are mono 44100 Hz int16 <sound-id>.wav decoded
from Freesound or the named Wikimedia Commons recording in sources.tsv.
For the M107 review, wm57885404.wav covers source seconds [130,160).
No time stretching or pitch shifting.
"""
from catalog import GUNS, MOBILE
from collections import defaultdict
from functools import lru_cache
from pathlib import Path
import argparse
import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt

ROOT = MOBILE / 'Sounds'
SR = 44100
OUTPUTS = defaultdict(set)
CREDIT = MOBILE / 'SOUND_CREDITS.txt'
SOURCES = Path(__file__).with_name('sources.tsv')


@lru_cache(maxsize=4)
def read(n):
    sr, v = wavfile.read(ORIGINALS / f'{n}.wav')
    assert sr == SR and v.ndim == 1 and v.dtype == 'int16'
    return v.astype(float) / 32768.0


def at(seconds):
    return int(round(SR*seconds))


def cue(name, parts, limit=0.89):
    # Start the recording just before the impulse. Compress room tails gently
    # and fade at zero so an overlapping voice doesn't click.
    data = np.zeros(max(at(when) + at(length) for _, _, length, when, _ in parts))
    for sound, start, length, when, level in parts:
        OUTPUTS[sound].add(name)
        src = read(sound)
        i = at(max(0, start-.004))
        v = src[i:i+at(length)]
        assert len(v) >= at(length)*.85, (name, sound)
        v = sosfilt(butter(2, 54, 'highpass', fs=SR, output='sos'), v)
        v = v / (np.max(abs(v))+1e-10)
        fade = min(at(.123), len(v)//3)
        v[-fade:] *= np.cos(np.linspace(0, np.pi/2, fade))**2
        v[:24] *= np.linspace(0, 1, 24)
        data[at(when):at(when)+len(v)] += level*v
    data = np.tanh(data*1.3)
    data *= limit/np.max(np.abs(data))
    if not name.startswith("load_"):
        # Match the initial loudness of each source without flattening quieter
        # reverberation. Leave mix headroom for overlapping automatic shots.
        peak = max(np.sqrt(np.mean(x*x)) for x in np.array_split(data, max(1,len(data)//at(.09))))
        data *= min(1.0, (.165 if limit < .79 else .215)/peak)
    assert np.all(np.isfinite(data)) and len(data) < 2.8 * SR
    wavfile.write(ROOT / (name+'.wav'), SR, np.rint(data*32767).astype('<i2'))


def pair(voice, a, b, tail=0, gain=.89):
    for j, (s, onset, length) in enumerate((a, b)):
        layers = [(s,onset,length,0,1)]
        if tail:
            # The metallic ring is a separate, quieter real casing recording.
            layers.append((318964,.099 if j == 0 else 4.664, .41,tail,.115))
        cue(voice+str(j),layers,gain)


def build():
    ROOT.mkdir(parents=True, exist_ok=True)
    pair('g17',(34982,7.221,.64),(34982,10.135,.60),.204)
    pair('g19',(35800,.384,.173),(35800,1.229,.232),.182)
    pair('nine',('wm76180919',42.367,.536),('wm76180919',30.627,.437),.195)
    pair('colt',(249883,1.280,.54),(740897,.016,.65),.213)
    pair('magnum',(49512,.101,.81),(49512,1.561,.79))
    pair('special',(835200,.211,.58),(835200,2.054,.60))
    pair('ak',(136399,.060,.41),(136399,4.628,.43),.145,.78)
    pair('aks',(157900,.002,.38),(157900,.004,.265),.131,.76)
    pair('m16',(255217,.598,.355),(255217,3.5,.356),.154,.70)
    pair('m4',(854176,.001,.405),(854177,.001,.43),.14,.715)
    pair('aug',(854178,.001,.367),(854179,.001,.376),.112,.71)
    # Take only the last report of each three-shot burst. Its room tail
    # decays naturally. Keep the BY-SA samples independent of other layers.
    pair('famas',('wm49117754',1.000,.315),('wm49117754',6.965,.322),gain=.68)
    pair('scar',(702225,.032,.435),(231245,.648,.459),.183,.765)
    pair('rpd',(156897,5.342,.090),(156897,18.630,.114),.162,.74)
    pair('svd',(182790,.423,.73),(182790,2.160,.649),.294,.82)
    pair('auto12',(707794,4.78,.398),(707794,1.58,.355),.16,.74)
    pair('mac10',(249883,6.04,.132),(249883,9.237,.139),.113,.65)
    pair('vector',(740897,.018,.16),(249883,1.278,.173),.101,.63)
    pair('thompson',(249883,12.675,.259),(249883,17.284,.293),.214,.736)
    pair('mp7',(732250,.004,.29),(732250,.841,.064),.085,.61)
    pair('eagle',(231243,1.065,.72),(231243,1.069,.864),.261,.81)
    # An individual report from each burst. Only advance on actual shot events.
    pair('mp5',(201667,.075,.075),(201667,.384,.074),.127,.71)
    pair('uzi',(162436,.015,.093),(162436,.211,.094),.138,.67)
    pair('g3',(712577,.009,.44),(712577,1.50,.39),.15,.77)
    pair('pump',(702672,.045,.81),(702672,.049,.716),.41)
    pair('spas',(707794,1.577,.541),(707794,3.023,.58),.255)
    pair('twin',(184418,1.001,.84),(184418,2.999,.85))
    pair('sniper',(855607,.007,1.35),(855607,.007,1.16),.56)
    pair('r700',(43756,.890,1.348),(43756,.890,1.16),.57)
    # Avoid borrowing the entire burst for a single trigger tap.
    # The Barrett recording is a near relative of the M82. Cut the range
    # impacts after each report. The reload uses the M82 recording below.
    pair('bmg',('wm57885404',5.139,.803),('wm57885404',17.513,.951),gain=.86)
    pair('belt',(538302,.156,.136),(538302,.303,.117),.188,.72)
    pair('saw',(568010,.094,.077),(568010,9.011,.08),.126,.65)
    # One clipped transient, a crossfading slice of the same take at full
    # spin and a quiet room tail. Releasing the button never starts a burst.
    for j, (onset, running) in enumerate([(.695,2.37),(1.147,3.09)]):
        cue('mini'+str(j),[(85246,onset,.066,0,.85),
                          (85246,running,.078,.004,.45),
                          (85246,6.269,.142,.037,.05)],.59)
    pair('m203',(162402,.021,.501),(162402,.021,.485))
    # The close mic supplies the mechanical snap and a second M32 range
    # recording adds low frequencies. Keep them on the same downbeat.
    for j, (cycle,boom) in enumerate([(85.500,67.421),(112.644,77.652)]):
        cue('m32'+str(j),[('wm16858739',cycle,.38,0,.64),
                         ('wm61273002',boom,.142,0,.66)])
    pair('rocket',('wm57448794',29.372,1.14),('wm57448794',58.055,1.22))
    # For throws the spoon/pin sound precedes the delayed detonation.
    for key in ('boom','mk2','flash','signal'):
        for n in range(2):
            layers=[(318964,.099 if not n else 4.664,.306,0,.21)]
            if key!='flash':
                layers += [(784163,.002,1.22,.65,.96)]
            if key=='mk2':
                layers += [(187542,.003,.71,.65,.57),(318964,4.664,.38,.87,.13)]
            if key in ('flash','signal'):
                layers += [(693421,.005,.85,.65 if key=='flash' else .7,1 if key=='flash' else .48)]
            cue(key+str(n),layers)
    # Rebuild reloads around the visible clip-out, seat and action keyframes.
    for key, layers in {
        'mag':[(589844,14.844,.23,.01,.66),(589844,15.227,.2,.355,.91),(55340,.802,.19,.623,1)],
        'ingram':[(768822,.08,.265,.062,.72),(768822,2.194,.246,.543,1),(768822,2.938,.376,.846,.85)],
        'compact':[(589844,14.844,.21,.01,.76),(169194,.006,.54,.233,.99)],
        'm9':[(120151,.377,.235,.046,.73),(120151,2.356,.338,.341,.77),(120151,3.232,.468,.64,1)],
        'm82':[(855580,.017,.32,.292,.69),(508747,3.188,.582,.909,.74),(855598,.046,.781,1.622,.9)],
        'shotgun':[(436074,3.725,.30,.271,.5),(255215,5.258,.18,.72,.8),(755495,.118,.562,.97,1)],
        'wheel':[(162432,3.213,.27,.06,.95),(318964,4.664,.38,.31,.4),
                 (162432,5.311,.34,.85,1),(162432,.92,.28,1.222,.94)],
        'rifle':[(263513,.233,.257,.074,.68),(263513,1.062,.3,.651,1),(263513,2.864,.28,1.03,.8)],
        'pump':[(255215,5.258,.166,.012,.55),(255215,1.885,.582,.55,1)],
        'break':[(318964,.092,.35,.148,.65),(855580,.017,.29,.613,.75),(508747,3.551,.31,1.09,1)],
        'bolt':[(855600,2.78,.4,.06,.82),(508747,3.094,.77,.752,1)],
        'box':[(881369,.237,.94,.1,.54),(263513,1.566,.26,1.225,.81),(370345,.389,.57,1.705,.92)],
        'tube':[(725401,3.832,.67,.153,.84),(725401,6.557,.49,1.043,.9)]
    }.items():
        cue('load_'+key,layers,.66)
    required = {g['report']+j for g in GUNS for j in ['0','1']}
    required |= {'load_'+g['handling'] for g in GUNS if g['handling']!='pin'}
    assert required == {s for names in OUTPUTS.values() for s in names}
    profiles = [f"{g['name']:12} {g['report']:9} {g['handling']}" for g in GUNS]
    rows = ["POPBACK   /   SOUND CREDITS",
            "Sources from Freesound and Wikimedia Commons. See individual cues below.",
            "Edited for the game with excerpting, mono mixing, filtering, gain, fades and layers.",
            "Each weapon has two edits. Some edits reuse the closest available",
            "recording from the same family. Recordings, blanks and designed",
            "effects are used. A model name is not a claim of recording provenance.",
            "The authors do not endorse the app. CC BY requires retaining attribution.",
            "", "Drone flight / liftoff, spindown and rotor0-2",
            "Dji Mini 3 Idle, Takeoff, Hover, Landing Sound.flac by DrinkingPeter",
            "https://freesound.org/people/DrinkingPeter/sounds/706891/",
            "CC0 1.0 https://creativecommons.org/publicdomain/zero/1.0/",
            "Filtered takeoff, coast-down and three crossfaded hover loops with in-game speed and pan.",
            "","Weapon       Shot      Reload",*profiles,"",
            "Source notes for the menu names",
            "P17 / P12 use Glock 17 / 19, R357 and R38 use .357 / .38.",
            "MP5 uses blanks. MP7 was recorded suppressed. M9 combines a",
            "USMC pistol range recording with a separate M9 reload. MAC-10",
            "uses its reload with .45 pistol reports, also used in other edits",
            "by M1928 and Vector. AKS-74U uses an AK-74U recording.",
            "M134 single reports use minigun_ver1.wav, credited below.",
            "In-game spin, burst and brake mix the supplied Minigun Burst Audio",
            "by rob762x51 (Freesound) with the game effects. Source 34086,",
            "https://pixabay.com/sound-effects/film-special-effects-minigun-burst-audio-34086/",
            "https://pixabay.com/service/license-summary/",
            "Edits include trimming, mono conversion, filtering, looping and fades.",
            "The standalone armory ZIP excludes these in-game samples.",
            "FAMAS uses isolated final reports from two F1 bursts. AUG uses M4A1.",
            "AA-12 uses SPAS-12. Coach uses shotgun range recordings.",
            "R700 uses a .308 recording. SVD uses an unspecified sniper rifle.",
            "M82 uses Barrett M107 reports and an M82A1 handling recording.",
            "MGL combines M32A1 and M32. RPG-7 uses Polish RPG range audio and",
            "RPG-7 handling. The throwables use",
            "edited impacts and explosion or flash effects with real metal foley.",
            "",
            "The edited FAMAS cues (famas0.wav and famas1.wav) are available",
            "under CC BY-SA 4.0. They contain only cuts of Trollmaster889's",
            "recording with mono conversion, filtering, fades and gain adjustment.",
            "https://creativecommons.org/licenses/by-sa/4.0/",
            "Public-domain US government material is identified per recording.",
            "No endorsement from any government agency or author is implied.",
            "",
            "For details on the public-domain footage excerpts by qubodup see",
            "Senior Airman Tristan Viglianco, https://www.dvidshub.net/video/799421/",
            "Spc. Stephen Wright, National Guard Marksmanship Training Center (2019),",
            "https://www.dvidshub.net/video/669100/",
            "Sniper Fire was excerpted by qubodup from video s0PcYW96kTw.",""]
    used=set()
    for line in SOURCES.read_text().splitlines():
        sid, title, author, page, licence = line.split('\t')
        source = sid if sid.startswith('wm') else int(sid)
        if page.startswith('https://commons.wikimedia.org/wiki/File:'):
            assert sid.startswith('wm') and licence in {
                'Public domain / United States Government work',
                'https://creativecommons.org/licenses/by/3.0/',
                'https://creativecommons.org/licenses/by-sa/4.0/'}
        else:
            assert page.startswith('https://freesound.org/') and sid.isdecimal()
            assert licence.startswith(('https://creativecommons.org/licenses/by/',
                                       'https://creativecommons.org/publicdomain/zero/'))
        if licence.endswith('/by-sa/4.0/'):
            assert OUTPUTS.get(source) == {'famas0', 'famas1'}
            assert all(not {'famas0', 'famas1'}.intersection(names)
                       for key, names in OUTPUTS.items() if key != source)
        assert source in OUTPUTS and source not in used, sid
        used.add(source)
        usage = ', '.join(sorted(OUTPUTS[source]))
        if len(usage)>115: usage='Ejected shell layers and reloads'
        rows.extend([f'{title}  /  {author}',page,licence,usage,''])
    assert used == set(OUTPUTS), set(OUTPUTS)-used
    CREDIT.write_text('\n'.join(rows))
    print(len(used),'sources,',len(required),'offline effects')


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('recordings',type=Path)
    ORIGINALS=cli.parse_args().recordings
    build()
