package design.st651102064101.games.popback;

import android.graphics.BitmapFactory;
import androidx.test.platform.app.InstrumentationRegistry;
import java.io.File;
import java.nio.file.Files;
import org.json.JSONArray;
import org.junit.Test;
import static org.junit.Assert.*;
import static design.st651102064101.games.popback.MonocularCover.*;

public class MotionTest {
    @Test public void replay() throws Exception {
        var context=InstrumentationRegistry.getInstrumentation().getTargetContext();
        var dir=new File(context.getCacheDir(),"motion-test");
        var manifest=new File(dir,"labels.json");
        org.junit.Assume.assumeTrue(manifest.isFile());
        int count=new JSONArray(new String(Files.readAllBytes(manifest.toPath()))).length();
        int[] rgb=new int[N];
        try(var model=CoverStream.open(context.getAssets());
            var writer=Files.newBufferedWriter(new File(dir,"result.txt").toPath())) {
            MonocularCover.Estimate previous=null;
            for(int i=0;i<count;i++) {
                var file=new File(dir,String.format(java.util.Locale.ROOT,"%04d.png",i));
                var image=BitmapFactory.decodeFile(file.toString());
                assertNotNull(image);
                for(int y=0;y<H;y++) for(int x=0;x<W;x++)
                    rgb[y*W+x]=image.getPixel((2*x+1)*image.getWidth()/(2*W),(2*y+1)*image.getHeight()/(2*H));
                image.recycle();
                long t=System.nanoTime();
                var result=model.predict(rgb,new float[]{0,1,1,1,0,0,1,0},null);
                previous=MonocularCover.stabilize(result,previous);
                long ms=(System.nanoTime()-t)/1000000;
                boolean hidden=result!=null && result.depth().hides(0,0,2);
                boolean hit=result!=null && result.depth().intercepted(new float[]{0,0,0,2},new float[]{0,0,0,0});
                writer.write("FRAME "+i+" "+(hidden?1:0)+" "+(hit?1:0)+" "+ms+" "+(result!=null?1:0)+"\n");
            }
            assertTrue(count>0);
        }
    }
}
