"""Create an offline 10 Hz replay. The label is from alpha, never from depth inference."""
import sys, subprocess, json, pathlib, hashlib, zipfile, ctypes, struct
from pathlib import Path

src, out = map(Path, sys.argv[1:3])
out.mkdir(exist_ok=True)
subprocess.run(['swift', str(Path(__file__).with_name('Masks.swift')),str(src),str(out)],check=True)
w,h=640,480
def ff(*args, data=None):
    return subprocess.run(['ffmpeg','-loglevel','error','-y',*args],check=True,input=data,stdout=subprocess.PIPE).stdout

labels=[]
def segment(name, frames, truth):
    video=str(out/(name+'.mp4'))
    ff('-f','rawvideo','-pix_fmt','rgb24','-s','640x480','-r','10','-i','-','-c:v','libx264','-crf','16','-pix_fmt','yuv420p',video,data=frames)
    ff('-i',video,'-start_number',str(len(labels)),str(out/'%04d.png'))
    labels.extend([name,int(x)] for x in truth)

for name,photo in [('hand','fist.jpg'),('pillow','Throw_Pillow.JPG')]:
    # 5 clear, slide from right to centre, hold, withdraw, repeat faster.
    x="if(lt(n,20),min(640,160+60*max(0,abs(n-12)-2)),min(640,160+120*max(0,abs(n-28)-2)))"
    def composite(mask):
        back='scale=640:480'+(',lutrgb=r=0:g=0:b=0' if mask else '')
        front='scale=320:320,format=rgba'+(',lutrgb=r=255:g=255:b=255' if mask else '')
        return ff('-loop','1','-framerate','10','-i',str(src/'Empty_apartment_room_with_extension_cord.jpg'),
                  '-loop','1','-framerate','10','-i',str(out/(photo+'.png')),
                  '-filter_complex',f"[0]{back}[b];[1]{front}[f];[b][f]overlay=x='{x}':y=104:format=rgb",
                  '-frames:v','40','-pix_fmt','rgb24','-f','rawvideo','-')
    mask=composite(True)
    segment(name,composite(False),[mask[((i*h+240)*w+320)*3]>127 for i in range(40)])

if len(sys.argv)>3:
    file=Path(sys.argv[3])
    assert hashlib.sha256(file.read_bytes()).hexdigest()=='cdd2eb061f306d400f99a311253c63dcadc5bf192f46f487b67c1164535545d5'
    archive=zipfile.ZipFile(file)
    decode=ctypes.CDLL('/usr/lib/libcompression.dylib').compression_decode_buffer
    def unpack(key,n):
        blob=archive.read(key)
        buf=ctypes.create_string_buffer(n)
        assert decode(buf,n,blob,len(blob),None,0x801)==n
        return buf.raw
    frames=bytearray()
    truth=[]
    for i in range(160,240):
        key='rgbd/'+str(i)
        raw=unpack(key+'.depth',256*192*4)
        conf=unpack(key+'.conf',256*192)
        values=[]
        for y in range(94,99):
            for x in range(126,131):
                k=y*256+x
                d=struct.unpack_from('<f',raw,4*k)[0]
                if conf[k]>=1 and .1<d<10: values.append(d)
        z=sorted(values)[len(values)//2] if len(values)>=13 else None
        truth.append(-1 if z is None or abs(z-1.96)<.05 else int(z<1.96))
        frames.extend(archive.read(key+'.jpg'))
    segment('depth',ff('-f','mjpeg','-i','-','-vf','scale=640:480','-pix_fmt','rgb24','-f','rawvideo','-',data=frames),truth)
assert len(list(out.glob('????.png')))==len(labels)
(out/'labels.json').write_text(json.dumps(labels))
for key in ['hand','pillow','depth']:
    print(key,''.join(str(v) if v>=0 else '?' for k,v in labels if k==key))
