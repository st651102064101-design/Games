package design.st651102064101.games.popback;

import android.graphics.Bitmap;
import android.graphics.PointF;
import com.google.zxing.BarcodeFormat;
import com.google.zxing.DecodeHintType;
import java.util.Map;
import com.google.zxing.Result;
import com.google.zxing.ResultPoint;
import com.google.zxing.WriterException;
import com.google.zxing.common.BitMatrix;
import com.google.zxing.qrcode.QRCodeWriter;
import com.google.zxing.BinaryBitmap;
import com.google.zxing.RGBLuminanceSource;
import com.google.zxing.ReaderException;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.qrcode.QRCodeReader;

final class Scanner {
    private final QRCodeReader reader = new QRCodeReader();
    private int[] pixels = new int[0];

    Room scan(Bitmap frame) {
        Result result = read(frame, false);
        return result == null ? null : Room.parse(result.getText());
    }

    PointF find(Bitmap frame, String expected) {
        Result result = read(frame, true);
        if (result == null || !expected.equals(result.getText())) return null;
        ResultPoint[] points = result.getResultPoints();
        if (points == null || points.length < 3) return null;
        return new PointF((points[0].getX()+points[2].getX())/(2*frame.getWidth()),
                (points[0].getY()+points[2].getY())/(2*frame.getHeight()));
    }

    static Bitmap badge(String code) {
        try {
            int n = 512;
            BitMatrix matrix = new QRCodeWriter().encode(code, BarcodeFormat.QR_CODE, n, n);
            int[] pixels = new int[n*n];
            for (int y = 0; y < n; y++) for (int x = 0; x < n; x++)
                pixels[y*n+x] = matrix.get(x,y) ? 0xff000000 : 0xffffffff;
            return Bitmap.createBitmap(pixels,n,n,Bitmap.Config.ARGB_8888);
        } catch (WriterException impossible) { throw new AssertionError(impossible); }
    }

    private Result read(Bitmap frame, boolean smallBadge) {
        int w = frame.getWidth(), h = frame.getHeight();
        if (pixels.length != w * h) pixels = new int[w * h];
        frame.getPixels(pixels, 0, w, 0, 0, w, h);
        RGBLuminanceSource luminance = new RGBLuminanceSource(w, h, pixels);
        try {
            // Chest badges occupy fewer pixels than the room QR held near the lens.
            BinaryBitmap image = new BinaryBitmap(new HybridBinarizer(luminance));
            return smallBadge ? reader.decode(image, Map.of(DecodeHintType.TRY_HARDER, true))
                    : reader.decode(image);
        } catch (ReaderException notFound) {
            return null;
        } finally {
            reader.reset();
        }
    }
}
