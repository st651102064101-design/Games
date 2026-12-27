package design.st651102064101.games.popback;

import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import javax.imageio.ImageIO;
import static design.st651102064101.games.popback.MonocularCover.*;

class MonocularCheck {
    static final float[] UV={0,1,1,1,0,0,1,0};

    static void controls() {
        float[] d=new float[N];
        Arrays.fill(d,.8f);
        assert surfaces(d,UV,null)==null;
        for(int i=0;i<N;i++) d[i]=i/(float)N;
        var wall=surfaces(d,UV,null);
        assert wall!=null;
        for(int i=0;i<N;i++) assert wall.depth().mm().getShort(2*i)==0;
        for(int i=0;i<N;i++) {
            int x=i%W;
            d[i]=Math.abs(x-W/2)<W/10 ? 2f : (Math.abs(x-W/2)<W/5 ? 1f : .5f);
        }
        float[] samples=new float[18*3];
        for(int i=0;i<18;i++) {
            samples[3*i]=new float[]{.15f,.35f,.5f}[i%3];
            samples[3*i+1]=(i+.5f)/18;
            samples[3*i+2]=new float[]{4,2,.99f}[i%3];
        }
        var covered=surfaces(d,UV,samples);
        assert Math.abs(covered.depth().metres(0,0)-.99f)<.03;
        assert covered.coversPlayer(.5f,.44f,.52f,1.4f);
        assert !covered.coversPlayer(.5f,.44f,.18f,1.4f);
        assert !covered.coversPlayer(.5f,.44f,.06f,1.4f);
        for(int i=0;i<18;i++) samples[i*3+2]=1;
        assert Scale.fit(d,samples)==null;
        System.out.println("PASS: flat/gradient rejection, calibration, torso and narrow cover");
    }

    public static void main(String[] args) throws Exception {
        controls();
        int points=0, errors=0;
        try (var file=FileChannel.open(Path.of(args[0]));
             var model=new MonocularCover(file.map(FileChannel.MapMode.READ_ONLY,0,file.size()))) {
            for(String line:Files.readAllLines(Path.of(args[2]))) {
                String[] parts=line.split(" ");
                var image=ImageIO.read(Path.of(args[1],parts[0]).toFile());
                int[] rgb=new int[N];
                for(int y=0;y<H;y++) for(int x=0;x<W;x++)
                    rgb[y*W+x]=image.getRGB((2*x+1)*image.getWidth()/(2*W),(2*y+1)*image.getHeight()/(2*H));
                var estimate=model.predict(rgb,UV,null);
                for(int i=1;i<parts.length;i+=3) {
                    boolean cover=parts[i].equals("cover");
                    float x=2*Float.parseFloat(parts[i+1])-1,y=1-2*Float.parseFloat(parts[i+2]);
                    var depth=estimate==null ? null : estimate.depth();
                    boolean hidden=depth!=null && depth.hides(x,y,2f);
                    boolean blocked=depth!=null && depth.intercepted(new float[]{x*2,y*2,0,2},new float[]{0,0,0,0});
                    points++;
                    if(hidden!=cover || blocked!=cover || (depth!=null && depth.hides(x,y,.3f))) {
                        errors++;
                        System.err.printf("%s expected %s at %s,%s. Hidden %s, intercepted %s%n",
                              parts[0],parts[i],parts[i+1],parts[i+2],hidden,blocked);
                    }
                }
            }
        }
        if(points==0 || errors>0) throw new AssertionError(errors+" failures / "+points+" points");
        System.out.println("PASS: "+points+" ONNX photo probes, incoming, outgoing, near drone");
    }
}
