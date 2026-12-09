package hu.gsub.tv;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.text.Layout;
import android.text.SpannableString;
import android.text.Spanned;
import android.text.style.ForegroundColorSpan;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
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

    private static final Pattern SPEAKER = Pattern.compile("^([A-Z][A-Za-z0-9 .'\\-]{0,28}):\\s+");

    /** A szöveg, a beszélő nevével a játékban látott színnel (ha van). */
    private static CharSequence styled(SubtitleState.Item it) {
        if (it.speakerColor == 0) return it.text;
        Matcher m = SPEAKER.matcher(it.text);
        if (!m.find()) return it.text;
        SpannableString sp = new SpannableString(it.text);
        sp.setSpan(new ForegroundColorSpan(it.speakerColor), 0, m.end(1) + 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        return sp;
    }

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

        // Előbb az angol szöveg teljes takarása (soronként), aztán a magyar dobozok.
        boxPaint.setColor(0xff000000 | boxColor);
        for (SubtitleState.Item c : s.items) {
            for (int k = 0; k + 3 < c.covers.length; k += 4) {
                canvas.drawRect(c.covers[k] * W, c.covers[k + 1] * H, (c.covers[k] + c.covers[k + 2]) * W, (c.covers[k + 1] + c.covers[k + 3]) * H, boxPaint);
            }
        }

        for (SubtitleState.Item it : s.items) {
            boolean minor = !"dialogue".equals(it.kind) && !"objective".equals(it.kind);
            float fontPx = Math.max(1f, H * 0.038f * s.fontScale * it.fs * (minor ? 0.8f : 1f));
            textPaint.setTextSize(fontPx);
            textPaint.setTypeface(Typeface.create(Typeface.DEFAULT, s.bold ? Typeface.BOLD : Typeface.NORMAL));
            textPaint.setColor(whiteBox ? 0xff000000 : it.color);
            textPaint.setShadowLayer(whiteBox ? 0 : fontPx * 0.06f, 0, fontPx * 0.04f, 0xff000000);

            RectF cover = null;
            float maxWidth, centerX, bottom;
            boolean ownPlace = it.px >= 0;
            boolean customPlace = !it.inArea && !it.atOriginal && (ownPlace || ("dialogue".equals(it.kind) && s.custom));
            boolean fitted = s.matchOriginal && it.lh > 0 && it.bx >= 0 && !customPlace && !it.inArea;
            if (fitted) {
                // Az eredeti angol felirathoz igazítva: ugyanakkora betű, ugyanabban a sávban,
                // legfeljebb eggyel több sorban; ha így sem fér el, kicsit kisebb betű (legfeljebb 60%-ig).
                cover = new RectF((it.bx - 0.006f) * W, (it.by - 0.005f) * H, (it.bx + it.bw + 0.006f) * W, (it.by + it.bh + 0.005f) * H);
                float base = Math.max(1f, it.lh * H * 0.92f * s.fontScale * it.fs);
                float pad = Math.max(3f, base * 0.4f);
                float textW = Math.max(10f, Math.min(Math.max(cover.width(), Math.min(cover.width() * 1.25f, it.aw * W)), W) - pad * 2);
                float size = base, minimum = base * 0.6f;
                while (size > minimum) {
                    textPaint.setTextSize(size);
                    StaticLayout probe = StaticLayout.Builder.obtain(styled(it), 0, it.text.length(), textPaint, (int) textW).build();
                    if (probe.getLineCount() <= it.ln + 1) break;
                    size *= 0.95f;
                }
                fontPx = Math.max(size, minimum);
                textPaint.setTextSize(fontPx);
                textPaint.setShadowLayer(whiteBox ? 0 : fontPx * 0.06f, 0, fontPx * 0.04f, 0xff000000);
            }
            float dw = s.boxWidthAdjust * W, dh = s.boxHeightAdjust * H;
            float padX = Math.max(3f, fontPx * 0.4f) * s.paddingScale, padY = Math.max(1f, fontPx * 0.15f) * s.paddingScale;
            if (fitted) {
                maxWidth = Math.min(Math.max(cover.width(), Math.min(cover.width() * 1.25f, it.aw * W)), W);
                centerX = cover.centerX();
                bottom = cover.bottom;
            } else if (it.inArea) {
                // Pontosan az olvasási dobozban: a doboz kitölti a területet, a szöveg benne középen.
                cover = new RectF(it.ax * W, it.ay * H, (it.ax + it.aw) * W, (it.ay + it.ah) * H);
                maxWidth = cover.width();
                centerX = cover.centerX();
                bottom = cover.bottom;
            } else if (customPlace) {
                maxWidth = W * (ownPlace ? it.pw : s.width);
                centerX = W * (ownPlace ? it.px : s.horizontalPosition);
                bottom = H * (ownPlace ? it.py : s.verticalPosition) + H * 0.04f;
            } else {
                float bx = it.bx, by = it.by, bw = it.bw, bh = it.bh;
                if (bx < 0) { bx = it.ax + it.aw * 0.2f; bw = it.aw * 0.6f; bh = 0.04f; by = it.ay + it.ah - 0.05f; }
                cover = new RectF((bx - 0.006f) * W, (by - 0.005f) * H, (bx + bw + 0.006f) * W, (by + bh + 0.005f) * H);
                maxWidth = Math.min(Math.max(Math.max(cover.width() * 1.6f, it.aw * W), cover.width()), W);
                centerX = cover.centerX();
                bottom = cover.bottom;
            }

            if (cover == null) { padX = Math.max(0, padX + dw / 2); padY = Math.max(0, padY + dh / 2); }
            int textWidth = (int) Math.max(10, maxWidth - padX * 2);
            StaticLayout layout = StaticLayout.Builder
                    .obtain(styled(it), 0, it.text.length(), textPaint, textWidth)
                    .setAlignment(Layout.Alignment.ALIGN_CENTER)
                    .setLineSpacing(Math.max(0, (s.lineSpacing - 1) * fontPx), 1f)
                    .build();
            float lineMax = 0;
            for (int i = 0; i < layout.getLineCount(); i++) lineMax = Math.max(lineMax, layout.getLineWidth(i));
            float boxW = lineMax + padX * 2, boxH = layout.getHeight() + padY * 2;
            if (cover != null) {
                boxW = Math.max(boxW, Math.max(0, cover.width() + dw));
                boxH = Math.max(boxH, Math.max(0, cover.height() + dh));
                bottom += dh / 2;
            }
            float left = Math.min(Math.max(centerX - boxW / 2, 0), W - boxW) + s.boxOffsetX * W;
            bottom += s.boxOffsetY * H;
            RectF box = new RectF(left, bottom - boxH, left + boxW, bottom);

            // Ha a telefon külön takarást küldött, a doboz átlátszósága szabad; régi telefonos appnál a doboz takar.
            float opacity = (cover != null && it.covers.length == 0) ? Math.max(s.backgroundOpacity, 0.92f) : s.backgroundOpacity;
            boxPaint.setColor(((int) (opacity * 255) << 24) | boxColor);
            float radius = s.cornerRadius * H / 390f;
            canvas.drawRoundRect(box, radius, radius, boxPaint);

            canvas.save();
            canvas.translate(box.centerX() - textWidth / 2f, box.centerY() - layout.getHeight() / 2f);
            layout.draw(canvas);
            canvas.restore();
        }
    }
}
