package hu.gsub.tv;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.text.Layout;
import android.text.StaticLayout;
import android.text.TextPaint;
import android.view.View;

/**
 * A magyar feliratok kirajzolása a tévékép fölé, ugyanúgy, mint a telefonon:
 * a doboz pontosan az angol szöveg helyén van, legalább akkora, hogy letakarja, benne a magyar szöveg.
 */
final class OverlayView extends View {
    private SubtitleState state = new SubtitleState();
    private final TextPaint textPaint = new TextPaint(Paint.ANTI_ALIAS_FLAG);
    private final Paint boxPaint = new Paint(Paint.ANTI_ALIAS_FLAG);

    OverlayView(Context context) {
        super(context);
        setWillNotDraw(false);
    }

    void setState(SubtitleState newState) {
        state = newState;
        postInvalidate();
    }

    @Override
    protected void onDraw(Canvas canvas) {
        SubtitleState s = state;
        float W = getWidth(), H = getHeight();
        if (W <= 0 || H <= 0) return;

        int boxColor;
        switch (s.box) {
            case "white": boxColor = 0xffffff; break;
            case "gray": boxColor = 0x4d4d4d; break;
            default: boxColor = 0x000000;
        }
        boolean whiteBox = "white".equals(s.box) && s.backgroundOpacity > 0.3f;

        for (SubtitleState.Item it : s.items) {
            boolean minor = !"dialogue".equals(it.kind) && !"objective".equals(it.kind);
            float fontPx = Math.max(1f, H * 0.038f * s.fontScale * (minor ? 0.8f : 1f));
            textPaint.setTextSize(fontPx);
            textPaint.setTypeface(Typeface.create(Typeface.DEFAULT, s.bold ? Typeface.BOLD : Typeface.NORMAL));
            textPaint.setColor(whiteBox ? 0xff000000 : it.color);
            textPaint.setShadowLayer(whiteBox ? 0 : fontPx * 0.06f, 0, fontPx * 0.04f, 0xff000000);

            float padX = Math.max(3f, fontPx * 0.4f), padY = Math.max(1f, fontPx * 0.15f);
            RectF cover = null;
            float maxWidth, centerX, bottom;
            if ("dialogue".equals(it.kind) && s.custom) {
                maxWidth = W * s.width;
                centerX = W * s.horizontalPosition;
                bottom = H * s.verticalPosition + H * 0.04f;
            } else {
                float bx = it.bx, by = it.by, bw = it.bw, bh = it.bh;
                if (bx < 0) { bx = it.ax + it.aw * 0.2f; bw = it.aw * 0.6f; bh = 0.04f; by = it.ay + it.ah - 0.05f; }
                cover = new RectF((bx - 0.006f) * W, (by - 0.005f) * H, (bx + bw + 0.006f) * W, (by + bh + 0.005f) * H);
                maxWidth = Math.min(Math.max(Math.max(cover.width() * 1.6f, it.aw * W), cover.width()), W);
                centerX = cover.centerX();
                bottom = cover.bottom;
            }

            int textWidth = (int) Math.max(10, maxWidth - padX * 2);
            StaticLayout layout = StaticLayout.Builder
                    .obtain(it.text, 0, it.text.length(), textPaint, textWidth)
                    .setAlignment(Layout.Alignment.ALIGN_CENTER)
                    .build();
            float lineMax = 0;
            for (int i = 0; i < layout.getLineCount(); i++) lineMax = Math.max(lineMax, layout.getLineWidth(i));
            float boxW = lineMax + padX * 2, boxH = layout.getHeight() + padY * 2;
            if (cover != null) { boxW = Math.max(boxW, cover.width()); boxH = Math.max(boxH, cover.height()); }
            float left = Math.min(Math.max(centerX - boxW / 2, 0), W - boxW);
            RectF box = new RectF(left, bottom - boxH, left + boxW, bottom);

            float opacity = cover != null ? Math.max(s.backgroundOpacity, 0.92f) : s.backgroundOpacity;
            boxPaint.setColor(((int) (opacity * 255) << 24) | boxColor);
            float radius = cover != null ? fontPx * 0.15f : fontPx * 0.3f;
            canvas.drawRoundRect(box, radius, radius, boxPaint);

            canvas.save();
            canvas.translate(box.centerX() - textWidth / 2f, box.centerY() - layout.getHeight() / 2f);
            layout.draw(canvas);
            canvas.restore();
        }
    }
}
