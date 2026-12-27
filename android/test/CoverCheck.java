package design.st651102064101.games.popback;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;

// Run with javac alongside CoverDepth.java, then java -ea.
public final class CoverCheck {
    public static void main(String[] args) {
        short[] chest=new short[160*120];
        for (int rotation:new int[]{0,90,180,270}) {
            for (int y=0;y<120;y++) for(int x=0;x<160;x++) {
                int column=rotation%180==0?x-80:y-60;
                chest[160*y+x]=(short)(Math.abs(column)<4?500:2000);
            }
            assert CoverDepth.chest(chest,160,120,rotation,.5,.45,.2,1.4)==2;
            java.util.Arrays.fill(chest,(short)500);
            assert CoverDepth.chest(chest,160,120,rotation,.5,.45,.2,1.4)==.5;
        }
        for (int i=0;i<chest.length;i++) if(i%160>83) chest[i]=3000;
        assert CoverDepth.chest(chest,160,120,0,.5,.45,.2,1.4)==.5;
        System.out.println("PASS: chest centre cover and one-sided background");
        var raw=ByteBuffer.allocate(24).order(ByteOrder.nativeOrder());
        raw.putShort(0,(short)500).putShort(4,(short)3000);
        raw.putShort(12,(short)0).putShort(16,(short)750);
        var normal=CoverDepth.copy(2,2,raw,12,4,new float[]{0,1,1,1,0,0,1,0});
        var rotated=CoverDepth.copy(2,2,raw,12,4,new float[]{1,0,0,0,1,1,0,1});
        raw.putShort(0,(short)0);
        assert normal.crossed(-.5f,.5f,.6f,.4f);
        assert !normal.crossed(.5f,.5f,2,0);
        assert !normal.crossed(-.5f,-.5f,2,0);
        assert rotated.crossed(.5f,-.5f,.6f,.4f);
        assert !normal.crossed(-.5f,.5f,2,1);
        assert !normal.crossed(-.5f,.5f,.35f,.1f);
        assert !normal.crossed(1.5f,.5f,2,0);
        assert Math.abs(normal.metres(.5f,-.5f)-.75f)<.001;
        assert normal.hides(-.5f,.5f,2);
        assert !normal.hides(-.5f,.5f,.53f);
        assert !normal.hides(-.5f,-.5f,2);
        assert Math.abs(normal.metres(1,1)-3)<.001;
        assert normal.metres(1,-1)>.74f;
        // Texture crop and packed or padded 16-bit rows, including a non-zero buffer offset.
        for(int row:new int[]{8,12}) {
            var src=ByteBuffer.allocate(32).order(ByteOrder.nativeOrder());
            src.position(2);
            for(int i=0;i<4;i++) {
                src.putShort(2+2*i,(short)(500+i*1000));
                src.putShort(2+row+2*i,(short)(750+i*1000));
            }
            var crop=CoverDepth.copy(4,2,src,row,2,new float[]{.1f,.9f,.75f,.9f,.1f,.1f,.75f,.1f});
            assert Math.abs(crop.metres(0,0)-1.75f)<.001;
            assert src.position()==2 && src.limit()==32;
        }
        var clear=CoverDepth.copy(2,2,ByteBuffer.allocate(8),4,2,normal.uv());
        for(int hz:new int[]{15,30,60,120}) {
            int frames=(int)(hz*.65);
            for(boolean removed:new boolean[]{false,true}) {
                boolean stopped=false;
                for(int i=0;i<frames;i++) {
                    float a=2-2f*i/frames,b=2-2f*(i+1)/frames;
                    var scene=removed && a<1 ? clear : normal;
                    stopped |= scene.intercepted(new float[]{-.5f*a,.5f*a,0,a},new float[]{-.5f*b,.5f*b,0,b});
                }
                assert stopped!=removed;
            }
        }
        // A lateral sweep through a foreground edge with a clear midpoint.
        assert normal.intercepted(new float[]{-.30f,.30f,0,.6f},new float[]{.38f,.2f,0,.4f});
        System.out.println("PASS: outgoing and incoming cover, rotation, crop, packing and 15-120 Hz sweeps");
    }
}
