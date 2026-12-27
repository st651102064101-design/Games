package design.st651102064101.games.popback;

import ai.onnxruntime.OnnxTensor;
import ai.onnxruntime.OrtEnvironment;
import ai.onnxruntime.OrtException;
import ai.onnxruntime.OrtSession;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.util.Arrays;
import java.util.Collections;

// Depth Anything V2 Small returns relative inverse depth, not a distance.
// This part stays Android-free so the actual model and shot map can be replayed on a JVM.
final class MonocularCover implements AutoCloseable {
    static final int W=196, H=140, N=W*H; // multiples of the model's 14-pixel patch
    private final OrtEnvironment env=OrtEnvironment.getEnvironment();
    private final OrtSession session;
    private final FloatBuffer input=ByteBuffer.allocateDirect(N*12).order(ByteOrder.nativeOrder()).asFloatBuffer();

    MonocularCover(ByteBuffer model) throws OrtException {
        try (var config=new OrtSession.SessionOptions()) {
            config.setIntraOpNumThreads(2);
            config.setInterOpNumThreads(1);
            config.addConfigEntry("session.intra_op.allow_spinning","0");
            session=env.createSession(model,config);
        }
    }

    @Override public void close() throws OrtException { session.close(); }

    Estimate predict(int[] rgb,float[] uv,float[] features) throws OrtException {
        for(int i=0;i<N;i++) {
            int color=rgb[i];
            input.put(i,((color>>16&255)/255f-.485f)/.229f);
            input.put(i+N,((color>>8&255)/255f-.456f)/.224f);
            input.put(i+N*2,((color&255)/255f-.406f)/.225f);
        }
        float[] output=new float[N];
        try (var tensor=OnnxTensor.createTensor(env,input,new long[]{1,3,H,W});
             var result=session.run(Collections.singletonMap("pixel_values",tensor))) {
            ((OnnxTensor)result.get(0)).getFloatBuffer().get(output);
        }
        return surfaces(output,uv,features);
    }

    // Use current depth only. A stationary near surface can lose its edge as it fills the view.
    static Estimate stabilize(Estimate current,Estimate old) {
        if(current==null || old==null) return current;
        var z=current.depth.mm();
        var prior=old.depth.mm();
        for(int i=0;i<N;i++) {
            int a=z.getShort(i*2), b=prior.getShort(i*2);
            float d=current.disparity[i];
            // A narrow disparity range magnifies noise. Discard isolated
            // weak edges, then check coherent foreground on the current plane.
            if(!current.metric && current.range<.5f && a>0 && d<.6f && b==0) {
                z.putShort(i*2,(short)0);
                continue;
            }
            if(a==0 && !current.metric && !old.metric && b>0 && current.range<.2f && old.range<.33f && old.gaps[i]<2 &&
                    d>.22f && Math.abs(old.disparity[i]-d)<.06f) {
                current.gaps[i]=(byte)(old.gaps[i]+1);
                z.putShort(i*2,(short)Math.round(1850-1350*d));
            }
            if(a==0 && !old.metric && !current.metric && i>=W*3 && i<N-W*3 &&
                    i%W>=15 && i%W<W-15 && d>.22f &&
                    Math.abs(d-current.disparity[i-3])<.07f && Math.abs(d-current.disparity[i+3])<.07f) {
                boolean entering=current.range<.33f && old.range>.5f && d-old.disparity[i]>.15f;
                boolean edge=b>0 && old.gaps[i]<8 && d>.30f && old.disparity[i]>=d &&
                        old.disparity[i]-d<.14f && d-Math.min(current.disparity[i-15],current.disparity[i+15])>.08f;
                if(entering || edge) {
                    current.gaps[i]=(byte)(old.gaps[i]+1);
                    z.putShort(i*2,(short)Math.round(1850-1350*d));
                }
            }
            if(a==0 && b>0 && !old.metric && !current.metric && old.gaps[i]<4 &&
                    d>.42f && Math.abs(d-old.disparity[i])<.10f &&
                    i>=W && i<N-W && i%W!=0 && i%W!=W-1 &&
                    Math.min(Math.min(current.disparity[i-1],current.disparity[i+1]),
                        Math.min(current.disparity[i-W],current.disparity[i+W]))>.4f) {
                current.gaps[i]=(byte)(old.gaps[i]+1);
                z.putShort(i*2,(short)Math.round(1850-1350*d));
            }
            if(a>0 && b>0 && Math.abs(a-b)<Math.min(120,a*.1f) &&
                    Math.abs(current.disparity[i]-old.disparity[i])<.06f)
                z.putShort(i*2,(short)Math.round(a+(b-a)*.3f));
        }
        return current;
    }

    record Estimate(CoverDepth depth,float[] disparity,byte[] gaps,boolean metric,float range) {
        // A person's silhouette alone is NOT cover. Veto only when a distinct
        // layer covers the sight and both flanks agree on the torso behind it.
        boolean coversPlayer(float x,float y,float span,float aspect) {
            if(span<.09f || aspect<=0) return false;
            float[] flank=new float[2], sample=new float[3];
            for(int side=0;side<2;side++) {
                for(int j=0;j<3;j++) {
                    int u=(int)((x+(side==0?-.29f:.29f)*span)*W);
                    int v=(int)((y+(.08f+j*.12f)*span*aspect)*H);
                    if(u<1 || u>=W-1 || v<1 || v>=H-1) return false;
                    sample[j]=disparity[u+v*W];
                }
                Arrays.sort(sample);
                flank[side]=sample[1];
            }
            if(Math.abs(flank[0]-flank[1])>.13f || Math.min(flank[0],flank[1])<.08f) return false;
            float cutoff=Math.max(flank[0],flank[1])+.24f;
            int middle=H/2*W+W/2;
            for(int offset:new int[]{0,-1,1,-W,W}) {
                if(depth.mm().getShort(2*(middle+offset))==0 || disparity[middle+offset]<=cutoff) return false;
            }
            return true;
        }
    }

    // Pairs are (normalised image u, v, camera-space z in metres) from tracked
    // feature points in the SAME exposure. Reject a fit to just one wall.
    record Scale(float slope,float offset) {
        static Scale fit(float[] d,float[] features) {
            if(features==null || features.length<36) return null;
            int n=features.length/3;
            float[][] pairs=new float[n][2];
            for(int i=0;i<n;i++) {
                int x=(int)(features[i*3]*W),y=(int)(features[i*3+1]*H);
                pairs[i][0]=d[x+y*W];
                pairs[i][1]=1/features[i*3+2];
            }
            Arrays.sort(pairs,(a,b)->Float.compare(a[0],b[0]));
            int count=n/3;
            float[] far=new float[count], near=new float[count];
            for(int i=0;i<count;i++) {
                far[i]=pairs[i][1]; near[i]=pairs[n-count+i][1];
            }
            Arrays.sort(far); Arrays.sort(near);
            float x0=pairs[count/2][0],dx=pairs[n-count+count/2][0]-x0;
            float y0=far[count/2],dy=near[count/2]-y0;
            if(dx<.2f || dy<.1f) return null;
            float m=dy/dx,b=y0-m*x0;
            if(!(m>=.15f && m<=6f)) return null;
            int support=0;
            for(var pair:pairs)
                if(Math.abs(m*pair[0]+b-pair[1])<Math.max(.045f,.18f*pair[1])) support++;
            return support*4>=n*3 ? new Scale(m,b) : null;
        }
    }

    static Estimate surfaces(float[] d,float[] uv,float[] features) {
        float[] sorted=d.clone();
        Arrays.sort(sorted);
        float far=sorted[N/20], delta=sorted[N*19/20]-far;
        if(!Float.isFinite(sorted[N-1]) || !Float.isFinite(sorted[0]) ||
                far<=0 || delta<Math.max(.15f,.13f*far)) return null;
        for(int i=0;i<N;i++) d[i]=Math.min(1.2f,Math.max(0,(d[i]-far)/delta));
        Scale scale=Scale.fit(d,features);
        // Count actual near-side depth steps around each pixel in O(N).
        // A smooth floor, wall or gradient is not evidence of an occluder.
        int pitch=W+1;
        int[] edges=new int[pitch*(H+1)];
        for(int y=0;y<H;y++) {
            int count=0;
            for(int x=0;x<W;x++) {
                int i=y*W+x;
                if(x>=3 && y>=3 && x<W-3 && y<H-3 &&
                        d[i]-Math.min(Math.min(d[i-3],d[i+3]),Math.min(d[i-3*W],d[i+3*W]))>.15f) count++;
                edges[(y+1)*pitch+x+1]=edges[y*pitch+x+1]+count;
            }
        }
        ByteBuffer mm=ByteBuffer.allocateDirect(2*N).order(ByteOrder.LITTLE_ENDIAN);
        for(int i=0;i<N;i++) {
            if(d[i]<.36f) continue;
            int x=i%W, y=i/W;
            // The interior of a large, very near object can be well away from its edge.
            int radius=d[i]>.7f ? H/2 : H/4;
            int x0=Math.max(0,x-radius),x1=Math.min(W,x+radius+1);
            int y0=pitch*Math.max(0,y-radius),y1=pitch*Math.min(H,y+radius+1);
            if(edges[y1+x1]-edges[y0+x1]-edges[y1+x0]+edges[y0+x0]<6) continue;
            // Without a reliable scale this is only a bounded gameplay proxy.
            // Never use it for network positions or to establish a person hit.
            float z=scale==null ? Math.max(.45f,1.85f-1.35f*d[i]) : 1/(scale.slope*d[i]+scale.offset);
            if(z>.1f && z<=10) mm.putShort(i*2,(short)Math.round(z*1000));
        }
        return new Estimate(new CoverDepth(W,H,mm,uv),d,new byte[N],scale!=null,delta/far);
    }
}
