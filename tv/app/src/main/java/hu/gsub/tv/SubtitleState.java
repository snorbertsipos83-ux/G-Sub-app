package hu.gsub.tv;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/** A telefonról kapott felirat-állapot: a megjelenítés beállításai és a kiírandó szövegek. */
final class SubtitleState {
    static final class Item {
        String text = "";
        int color = 0xffffffff;
        String kind = "dialogue";
        /** Az angol szöveg helye a képen (0..1), ha ismert: ide kerül a magyar, letakarva az angolt. */
        float bx = -1, by = -1, bw = 0, bh = 0;
        /** Az olvasási terület (0..1). */
        float ax = 0.15f, ay = 0.7f, aw = 0.7f, ah = 0.2f;
        /** Az eredeti angol sorok magassága (0..1) és száma: ehhez igazodik a magyar betűméret. */
        float lh = -1; int ln = 1;
        /** A beszélő nevének színe a játékban (0 = nincs). */
        int speakerColor = 0;
        /** Saját betűméret ennél a területnél (1 = a fő betűméret). */
        float fs = 1;
        /** A terület saját megjelenítési helye (vízszintes közép, alja, szélesség); px < 0: nincs. */
        float px = -1, py = 0.85f, pw = 0.6f;
        /** A fordítás az olvasási dobozban (kitöltve), ill. mindig az angol helyén. */
        boolean inArea = false, atOriginal = false;
        /** Az angol szöveg takarandó részei (x, y, w, h négyesek, 0..1). */
        float[] covers = new float[0];
    }

    float fontScale = 1f;
    float backgroundOpacity = 0.8f;
    boolean bold = true;
    String box = "black";
    boolean custom = false;
    float verticalPosition = 0.8f;
    float width = 0.75f;
    float horizontalPosition = 0.5f;
    boolean matchOriginal = true;
    /** A doboz mérete/helye a szövegtől függetlenül (a kép méretéhez viszonyítva), belső margó, sarkok, sortávolság. */
    float boxWidthAdjust = 0, boxHeightAdjust = 0, boxOffsetX = 0, boxOffsetY = 0;
    float paddingScale = 1, cornerRadius = 4, lineSpacing = 1;
    final List<Item> items = new ArrayList<>();

    static SubtitleState parse(JSONObject json) {
        SubtitleState s = new SubtitleState();
        JSONObject st = json.optJSONObject("style");
        if (st != null) {
            s.fontScale = (float) st.optDouble("fontScale", 1);
            s.backgroundOpacity = (float) st.optDouble("backgroundOpacity", 0.8);
            s.bold = st.optBoolean("bold", true);
            s.box = st.optString("box", "black");
            s.custom = "custom".equals(st.optString("placement", "overOriginal"));
            s.verticalPosition = (float) st.optDouble("verticalPosition", 0.8);
            s.width = (float) st.optDouble("width", 0.75);
            s.horizontalPosition = (float) st.optDouble("horizontalPosition", 0.5);
            s.matchOriginal = st.optBoolean("matchOriginal", true);
            s.boxWidthAdjust = (float) st.optDouble("boxWidthAdjust", 0);
            s.boxHeightAdjust = (float) st.optDouble("boxHeightAdjust", 0);
            s.boxOffsetX = (float) st.optDouble("boxOffsetX", 0);
            s.boxOffsetY = (float) st.optDouble("boxOffsetY", 0);
            s.paddingScale = (float) st.optDouble("paddingScale", 1);
            s.cornerRadius = (float) st.optDouble("cornerRadius", 4);
            s.lineSpacing = (float) st.optDouble("lineSpacing", 1);
        }
        JSONArray arr = json.optJSONArray("items");
        if (arr != null) {
            for (int i = 0; i < arr.length(); i++) {
                JSONObject o = arr.optJSONObject(i);
                if (o == null) continue;
                Item it = new Item();
                it.text = o.optString("text", "");
                it.kind = o.optString("kind", "dialogue");
                try {
                    it.color = 0xff000000 | Integer.parseInt(o.optString("color", "ffffff"), 16);
                    it.fs = (float) o.optDouble("fs", 1);
                    it.inArea = o.optBoolean("inArea", false);
                    org.json.JSONArray cv = o.optJSONArray("covers");
                    if (cv != null) {
                        it.covers = new float[cv.length() * 4];
                        for (int k = 0; k < cv.length(); k++) {
                            org.json.JSONArray r = cv.optJSONArray(k);
                            if (r == null || r.length() < 4) continue;
                            for (int m = 0; m < 4; m++) it.covers[k * 4 + m] = (float) r.optDouble(m, 0);
                        }
                    }
                    it.atOriginal = o.optBoolean("atOriginal", false);
                    if (o.has("px")) { it.px = (float) o.optDouble("px", 0.5); it.py = (float) o.optDouble("py", 0.85); it.pw = (float) o.optDouble("pw", 0.6); }
                } catch (NumberFormatException ignored) { }
                if (o.has("sc")) {
                    try { it.speakerColor = 0xff000000 | Integer.parseInt(o.optString("sc"), 16); } catch (NumberFormatException ignored) { }
                }
                if (o.has("bx")) {
                    it.bx = (float) o.optDouble("bx"); it.by = (float) o.optDouble("by");
                    it.bw = (float) o.optDouble("bw"); it.bh = (float) o.optDouble("bh");
                    it.lh = (float) o.optDouble("lh", -1); it.ln = Math.max(1, o.optInt("ln", 1));
                }
                it.ax = (float) o.optDouble("ax", it.ax); it.ay = (float) o.optDouble("ay", it.ay);
                it.aw = (float) o.optDouble("aw", it.aw); it.ah = (float) o.optDouble("ah", it.ah);
                if (!it.text.isEmpty()) s.items.add(it);
            }
        }
        return s;
    }
}
