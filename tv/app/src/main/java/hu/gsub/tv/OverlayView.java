package hu.gsub.tv;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.text.Layout;
import android.text.SpannableString;
import android.text.Spanned;
import android.text.StaticLayout;
import android.text.TextPaint;
import android.text.style.ForegroundColorSpan;
import android.view.View;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * A magyar feliratok kirajzolása a tévékép fölé, ugyanúgy, mint a telefonon:
 * minden olvasási zóna fordítása a hozzá tartozó feliratzónában, a zóna saját beállításaival.
 */
final class OverlayView extends View {
    private SubtitleState state = new SubtitleState();
    private final TextPaint textPaint = new TextPaint(Paint.ANTI_ALIAS_FLAG);
    private final TextPaint strokePaint = new TextPaint(Paint.ANTI_ALIAS_FLAG);
    private final Paint fillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);

    private static final Pattern SPEAKER = Pattern.compile("^([A-Z][A-Za-z0-9 .'\\-]{0,28}):\\s+");

    OverlayView(Context context) {
        super(context);
        setWillNotDraw(false);
    }

    void setState(SubtitleState s) {
        state = s;
        invalidate();
    }

    private static Typeface typeface(String font, boolean bold) {
        Typeface base;
        switch (font) {
            case "rounded": base = Typeface.create("sans-serif-condensed", Typeface.NORMAL); break;
            case "serif": base = Typeface.SERIF; break;
            case "mono": base = Typeface.MONOSPACE; break;
            default: base = Typeface.SANS_SERIF;
        }
        return Typeface.create(base, bold ? Typeface.BOLD : Typeface.NORMAL);
    }

    /** A szöveg, a beszélő nevével a játékban látott színnel (ha van). */
    private static CharSequence styled(String text, int speakerColor) {
        if (speakerColor == 0) return text;
        Matcher m = SPEAKER.matcher(text);
        if (!m.find()) return text;
        SpannableString sp = new SpannableString(text);
        sp.setSpan(new ForegroundColorSpan(speakerColor), 0, m.end(1) + 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        return sp;
    }

    private static StaticLayout layout(CharSequence text, TextPaint paint, int width) {
        return StaticLayout.Builder.obtain(text, 0, text.length(), paint, Math.max(1, width))
                .setAlignment(Layout.Alignment.ALIGN_CENTER).setLineSpacing(0, 1.05f).build();
    }

    @Override
    protected void onDraw(Canvas canvas) {
        int w = getWidth(), h = getHeight();
        if (w == 0 || h == 0) return;
        // A 16:9-es kép a képernyőn.
        float vw = w, vh = w * 9f / 16f, vx = 0, vy = (h - vh) / 2;
        if (vh > h) { vh = h; vw = h * 16f / 9f; vx = (w - vw) / 2; vy = 0; }
        for (SubtitleState.Item it : state.items) drawZone(canvas, it, vx, vy, vw, vh);
    }

    /** Takarás: a magyar az angol felirat helyén, akkora betűvel, legalább akkora, átlátszatlan dobozzal; az alja helyben marad. */
    private void drawCover(Canvas canvas, SubtitleState.Item it, float vx, float vy, float vw, float vh) {
        RectF rect = new RectF(vx + it.cx * vw, vy + it.cy * vh, vx + (it.cx + it.cw) * vw, vy + (it.cy + it.ch) * vh);
        float lh = Math.max(4, (it.lh > 0 ? it.lh : it.ch) * vh);
        float edge = lh * 0.35f;
        RectF cover = new RectF(rect.left - edge * 1.3f, rect.top - edge, rect.right + edge * 1.3f, rect.bottom + edge);
        float maxWidth = Math.min(vw * 0.94f, Math.max(cover.width(), vw * 0.6f));
        Typeface tf = typeface(it.font, it.bold);
        float base = Math.max(6, lh * 0.95f * it.fs);
        float size = base;
        StaticLayout main;
        int textW = (int) Math.max(10, maxWidth - size * 0.6f);
        while (true) {
            textPaint.setTypeface(tf);
            textPaint.setTextSize(size);
            textW = (int) Math.max(10, maxWidth - size * 0.6f);
            main = layout(it.text, textPaint, textW);
            if (main.getHeight() + size * 0.4f <= vh * 0.5f || size <= base * 0.5f) break;
            size *= 0.94f;
        }
        textPaint.setColor(it.color);
        main = layout(styled(it.text, it.speakerColor), textPaint, textW);
        float contentW = 0;
        for (int i = 0; i < main.getLineCount(); i++) contentW = Math.max(contentW, main.getLineWidth(i));
        float pad = size * 0.3f;
        float boxW = Math.max(cover.width(), contentW + pad * 2), boxH = Math.max(cover.height(), main.getHeight() + pad * 0.8f);
        RectF box = new RectF(cover.centerX() - boxW / 2, cover.bottom - boxH, cover.centerX() + boxW / 2, cover.bottom);
        fillPaint.setColor((it.boxColor & 0x00ffffff) | (Math.round(Math.max(0.96f, Math.min(1, it.boxOpacity)) * 255) << 24));
        canvas.drawRoundRect(box, 3, 3, fillPaint);
        drawText(canvas, main, it.text, textPaint, it.effect, cover.centerX() - textW / 2f, box.centerY() - main.getHeight() / 2f, size);
    }

    private void drawZone(Canvas canvas, SubtitleState.Item it, float vx, float vy, float vw, float vh) {
        if (it.cw > 0 && it.ch > 0) { drawCover(canvas, it, vx, vy, vw, vh); return; }
        RectF zone = new RectF(vx + it.zx * vw, vy + it.zy * vh, vx + (it.zx + it.zw) * vw, vy + (it.zy + it.zh) * vh);
        if (it.dim > 0) {
            fillPaint.setColor(Color.argb(Math.round(Math.min(1, it.dim) * 255), 0, 0, 0));
            canvas.drawRect(zone, fillPaint);
        }
        Typeface tf = typeface(it.font, it.bold);
        // Betűméret: a beállított, de ha nem fér el a zónában, kisebb (legfeljebb a felére).
        float base = Math.max(4, vh * 0.04f * it.fs);
        float size = base;
        StaticLayout main;
        int textW;
        while (true) {
            textW = (int) Math.max(10, zone.width() * 0.96f - size * 0.6f);
            textPaint.setTypeface(tf);
            textPaint.setTextSize(size);
            main = layout(it.text, textPaint, textW);
            if (main.getHeight() + size * 0.4f <= zone.height() || size <= base * 0.5f) break;
            size *= 0.94f;
        }
        textPaint.setTypeface(tf);
        textPaint.setTextSize(size);
        textPaint.setColor(it.color);
        CharSequence text = styled(it.text, it.speakerColor);
        main = layout(text, textPaint, textW);
        StaticLayout prev = null;
        TextPaint prevPaint = null;
        if (!it.previous.isEmpty()) {
            prevPaint = new TextPaint(textPaint);
            prevPaint.setTextSize(size * 0.8f);
            prevPaint.setColor((it.color & 0x00ffffff) | 0x80000000);
            prev = layout(it.previous, prevPaint, textW);
        }
        float contentW = 0;
        for (int i = 0; i < main.getLineCount(); i++) contentW = Math.max(contentW, main.getLineWidth(i));
        if (prev != null) for (int i = 0; i < prev.getLineCount(); i++) contentW = Math.max(contentW, prev.getLineWidth(i));
        float contentH = main.getHeight() + (prev != null ? prev.getHeight() + 2 : 0);
        float pad = size * 0.3f;
        float boxW = contentW + pad * 2, boxH = contentH + pad * 0.8f;
        RectF box = new RectF(zone.centerX() - boxW / 2, zone.centerY() - boxH / 2, zone.centerX() + boxW / 2, zone.centerY() + boxH / 2);
        if (it.boxOpacity > 0) {
            fillPaint.setColor((it.boxColor & 0x00ffffff) | (Math.round(Math.min(1, it.boxOpacity) * 255) << 24));
            canvas.drawRoundRect(box, pad * 0.6f, pad * 0.6f, fillPaint);
        }
        float left = zone.centerX() - textW / 2f;
        float top = box.top + pad * 0.4f;
        if (prev != null) {
            drawText(canvas, prev, it.previous, prevPaint, it.effect, left, top, size * 0.8f);
            top += prev.getHeight() + 2;
        }
        drawText(canvas, main, it.text, textPaint, it.effect, left, top, size);
    }

    private void drawText(Canvas canvas, StaticLayout layout, String plain, TextPaint paint, String effect, float left, float top, float size) {
        canvas.save();
        canvas.translate(left, top);
        if ("outline".equals(effect)) {
            strokePaint.set(paint);
            strokePaint.setStyle(Paint.Style.STROKE);
            strokePaint.setStrokeJoin(Paint.Join.ROUND);
            strokePaint.setStrokeWidth(Math.max(2, size * 0.12f));
            strokePaint.setColor(Color.BLACK);
            strokePaint.clearShadowLayer();
            layout(plain, strokePaint, layout.getWidth()).draw(canvas);
            paint.clearShadowLayer();
        } else if ("shadow".equals(effect)) {
            paint.setShadowLayer(Math.max(1, size * 0.12f), 0, Math.max(1, size * 0.05f), 0xE6000000);
        } else {
            paint.clearShadowLayer();
        }
        layout.draw(canvas);
        paint.clearShadowLayer();
        canvas.restore();
    }
}
