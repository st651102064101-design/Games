package design.st651102064101.games.popback;

import android.graphics.BitmapFactory;
import androidx.test.platform.app.InstrumentationRegistry;
import java.io.File;
import java.nio.file.Files;
import org.json.JSONObject;
import org.junit.Test;
import static org.junit.Assert.*;
import static design.st651102064101.games.popback.MonocularCover.*;

public class MonocularTest {
    @Test public void ageAndProjection() {
        float[] eye={0,0,0}, q={0,0,0,1};
        assertTrue(CoverStream.aligned(.18,eye,q,eye,q));
        assertFalse(CoverStream.aligned(.23,eye,q,eye,q));
        assertFalse(CoverStream.aligned(.08,new float[]{.08f,0,0},q,eye,q));
        assertFalse(CoverStream.aligned(.08,eye,new float[]{0,.1f,0,.995f},eye,q));
        float[] point={.2f,.7f};
        for(int r:new int[]{0,90,180,270}) {
            CoverStream.rotate(point,0,r);
            CoverStream.rotate(point,0,(360-r)%360);
            assertArrayEquals(new float[]{.2f,.7f},point,.001f);
        }
    }

    @Test public void replay() throws Exception {
        var context=InstrumentationRegistry.getInstrumentation().getTargetContext();
        var path=new File(context.getCacheDir(),"cover-replay");
        var manifest=new File(path,"points.json");
        org.junit.Assume.assumeTrue(manifest.isFile());
        var photos=new JSONObject(new String(Files.readAllBytes(manifest.toPath())));
        int points=0;
        try(var model=CoverStream.open(context.getAssets())) {
            var names=photos.keys();
            while(names.hasNext()) {
                String file=names.next();
                var image=BitmapFactory.decodeFile(new File(path,file).toString());
                assertNotNull(file,image);
                int[] rgb=new int[N];
                for(int y=0;y<H;y++) for(int x=0;x<W;x++) {
                    int a=(2*x+1)*image.getWidth()/(2*W), b=(2*y+1)*image.getHeight()/(2*H);
                    rgb[y*W+x]=image.getPixel(a,b);
                }
                image.recycle();
                var result=model.predict(rgb,new float[]{0,1,1,1,0,0,1,0},null);
                for(String key:new String[]{"cover","clear"}) {
                    var list=photos.getJSONObject(file).getJSONArray(key);
                    for(int i=0;i<list.length();i++) {
                        var point=list.getJSONArray(i);
                        float x=(float)point.getDouble(0)*2-1,y=1-(float)point.getDouble(1)*2;
                        boolean cover=key.equals("cover");
                        String note=file+" at "+point;
                        assertEquals(note,cover,result!=null && result.depth().hides(x,y,2));
                        assertEquals(note,cover,result!=null && result.depth().intercepted(
                                new float[]{2*x,2*y,0,2},new float[]{0,0,0,0}));
                        assertFalse(note,result!=null && result.depth().hides(x,y,.3f));
                        points++;
                    }
                }
            }
        }
        assertEquals(9,photos.length());
        assertEquals(34,points);
        android.util.Log.i("CoverReplay","PASS "+points+" points on "+photos.length()+" images");
    }
}
