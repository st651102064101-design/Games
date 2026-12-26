package design.st651102064101.games.popback;

import android.graphics.Bitmap;
import com.google.zxing.BarcodeFormat;
import com.google.zxing.Result;
import com.google.zxing.WriterException;
import com.google.zxing.common.BitMatrix;
import com.google.zxing.qrcode.QRCodeWriter;
import com.google.zxing.BinaryBitmap;
import com.google.zxing.RGBLuminanceSource;
import com.google.zxing.ReaderException;
import com.google.zxing.DecodeHintType;
import com.google.zxing.NotFoundException;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.qrcode.QRCodeReader;

final class Scanner {
    private final QRCodeReader reader = new QRCodeReader();
    private int[] pixels = new int[0];

    Room scan(Bitmap frame) {
        Result result = read(frame);
        return result == null ? null : Room.parse(result.getText());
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

    private Result read(Bitmap frame) {
        int w = frame.getWidth(), h = frame.getHeight();
        if (pixels.length != w * h) pixels = new int[w * h];
        frame.getPixels(pixels, 0, w, 0, 0, w, h);
        RGBLuminanceSource luminance = new RGBLuminanceSource(w, h, pixels);
        BinaryBitmap image = new BinaryBitmap(new HybridBinarizer(luminance));
        try {
            return reader.decode(image);
        } catch (NotFoundException noCode) {
            return null;
        } catch (ReaderException badGrid) {
            // A front-facing badge can fool the perspective estimate, even
            // on a pristine bitmap. Re-sample its bounds before giving up.
            try {
                return reader.decode(image, java.util.Collections.singletonMap(DecodeHintType.PURE_BARCODE, true));
            } catch (ReaderException unreadable) {
                return null;
            }
        } finally {
            reader.reset();
        }
    }
}
