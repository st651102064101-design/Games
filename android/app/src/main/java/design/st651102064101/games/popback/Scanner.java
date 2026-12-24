package design.st651102064101.games.popback;

import android.graphics.Bitmap;
import com.google.zxing.BinaryBitmap;
import com.google.zxing.RGBLuminanceSource;
import com.google.zxing.ReaderException;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.qrcode.QRCodeReader;

final class Scanner {
    private final QRCodeReader reader = new QRCodeReader();
    private int[] pixels = new int[0];

    Room scan(Bitmap frame) {
        int w = frame.getWidth(), h = frame.getHeight();
        if (pixels.length != w * h) pixels = new int[w * h];
        frame.getPixels(pixels, 0, w, 0, 0, w, h);
        RGBLuminanceSource luminance = new RGBLuminanceSource(w, h, pixels);
        try {
            return Room.parse(reader.decode(new BinaryBitmap(new HybridBinarizer(luminance))).getText());
        } catch (ReaderException notFound) {
            return null;
        } finally {
            reader.reset();
        }
    }
}
