package design.st651102064101.games.popback;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;

// Owned snapshot. Neither the UI nor the GL thread retains an ARCore Image.
record CoverDepth(int width, int height, ByteBuffer mm, float[] uv) {
    static final float BIAS = .04f;

    // Treat a covered chest centre as foreground only if both flanks
    // have stable measurements at the same greater distance.
    static double chest(short[] mm,int w,int h,int rotation,double x,double y,double span,double aspect) {
        int[] patch=new int[9];
        double mid=sample(mm,w,h,rotation,x,y+span*aspect*.18,patch);
        if (span<.055 || aspect<=0) return mid;
        double[] flank=new double[2], rows=new double[3];
        for(int i=0;i<2;i++) {
            for(int j=0;j<3;j++) {
                rows[j]=sample(mm,w,h,rotation,x+(i==0?-.27:.27)*span,y+(.08+j*.14)*span*aspect,patch);
                if (rows[j]<=.4) return mid;
            }
            java.util.Arrays.sort(rows);
            flank[i]=rows[1];
            if(Math.max(rows[2]-rows[1],rows[1]-rows[0])>Math.max(.12,rows[1]*.09)) return mid;
        }
        if(Math.abs(flank[0]-flank[1])>Math.max(.16,Math.min(flank[0],flank[1])*.12)) return mid;
        double torso=(flank[0]+flank[1])/2;
        return mid==0 || mid+Math.max(.32,torso*.16)<torso ? torso : mid;
    }

    private static double sample(short[] mm,int w,int h,int rotation,double x,double y,int[] patch) {
        int ix=(int)(w*switch(rotation) {case 90-> y; case 180->1-x; case 270->1-y; default->x;});
        int iy=(int)(h*switch(rotation) {case 90-> 1-x; case 180->1-y; case 270->x; default->y;});
        if(ix<1 || ix>=w-1 || iy<1 || iy>=h-1) return 0;
        int n=0;
        for(int v=iy-1;v<=iy+1;v++) for(int u=ix-1;u<=ix+1;u++) {
            int z=mm[v*w+u]&65535;
            if(z>50 && z<12000) patch[n++]=z;
        }
        if(n<5) return 0;
        java.util.Arrays.sort(patch,0,n);
        return patch[n/2]*.001;
    }

    static CoverDepth copy(int w,int h,ByteBuffer src,int row,int pixel,float[] corners) {
        var dst=ByteBuffer.allocateDirect(w*h*2).order(ByteOrder.LITTLE_ENDIAN);
        var bytes=src.duplicate().order(ByteOrder.nativeOrder());
        int base=bytes.position();
        if (pixel==2 && bytes.order()==dst.order()) {
            // ARCore's usual packed format. Copy once, or once per padded row.
            if (row==w*2) {
                bytes.limit(base+w*h*2);
                dst.put(bytes);
            } else {
                for (int y=0;y<h;y++) {
                    int offset=base+y*row;
                    bytes.limit(offset+w*2);
                    bytes.position(offset);
                    dst.put(bytes);
                }
            }
        } else {
            for(int y=0;y<h;y++) for(int x=0;x<w;x++)
                dst.putShort(bytes.getShort(base+y*row+x*pixel));
        }
        dst.flip();
        return new CoverDepth(w,h,dst,corners.clone());
    }

    // Input is unzoomed NDC. Use the exact same UV basis as the camera quad.
    float metres(float x,float y) {
        if(!(Math.abs(x)<=1 && Math.abs(y)<=1)) return 0;
        float a=(x+1)*.5f,b=(y+1)*.5f;
        float s=uv[0]+a*(uv[2]-uv[0])+b*(uv[4]-uv[0]);
        float t=uv[1]+a*(uv[3]-uv[1])+b*(uv[5]-uv[1]);
        if(!(s>=0 && t>=0 && s<=1 && t<=1)) return 0;
        int u=Math.min(width-1,(int)(width*s)), v=Math.min(height-1,(int)(height*t));
        float z=(mm.getShort(2*(u+v*width))&65535)*.001f;
        return z>.05f ? z : 0;
    }

    boolean hides(float x,float y,float depth) {
        float z=metres(x,y);
        return z>0 && z+BIAS<depth;
    }

    boolean crossed(float x,float y,float from,float to) {
        float z=metres(x,y);
        return z>0 && z<=from+.025f && z>=to-.025f;
    }

    // Use homogeneous interpolation so a sideways camera movement cannot
    // turn a near miss at one end into a hit at the other end of the segment.
    boolean intercepted(float[] previous,float[] next) {
        float z0=previous[3], z1=next[3];
        if (z0<=.05f) return false;
        int steps=1;
        if (z1>.05f) {
            float across=Math.abs(previous[0]/z0-next[0]/z1);
            float down=Math.abs(previous[1]/z0-next[1]/z1);
            steps=Math.min(24,1+(int)(Math.max(across,down)*Math.max(width,height)*.5f));
        }
        float dz=(z1-z0)/steps;
        for(int i=0;i<steps;i++) {
            float t=(i+.5f)/steps;
            float z=z0+(z1-z0)*t;
            if (z<=.05f) break;
            float x=(previous[0]+(next[0]-previous[0])*t)/z;
            float y=(previous[1]+(next[1]-previous[1])*t)/z;
            if(crossed(x,y,z0+dz*i,z0+dz*(i+1))) return true;
        }
        return false;
    }
}
