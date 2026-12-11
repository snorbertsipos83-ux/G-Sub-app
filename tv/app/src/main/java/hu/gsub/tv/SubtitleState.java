package hu.gsub.tv;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/** A telefonról kapott felirat-állapot: zónánként a kiírandó magyar szöveg és a feliratzóna beállításai. */
final class SubtitleState {
    static final class Item {
        String text = "";
        /** Az előző sor (halványan fölötte), ha a zónában be van kapcsolva. */
        String previous = "";
        int color = 0xffffffff;
        String kind = "dialogue";
        /** A feliratzóna helye és mérete (0..1). */
        float zx = 0.15f, zy = 0.7f, zw = 0.7f, zh = 0.2f;
        /** Betűtípus ("default", "rounded", "serif", "mono"), betűméret (1 = alap), félkövér. */
        String font = "default";
        float fs = 1;
        boolean bold = true;
        /** Kiemelés: "none", "shadow", "outline". */
        String effect = "shadow";
        /** A szöveg körüli doboz színe és átlátszósága. */
        int boxColor = 0xff000000;
        float boxOpacity = 0.75f;
        /** A feliratzóna hátterének elsötétítése (0..1). */
        float dim = 0;
        /** A beszélő nevének színe a játékban (0 = nincs). */
        int speakerColor = 0;
        /** Takarás: az angol felirat helye (0..1) és sormagassága; cw <= 0, ha nincs. */
        float cx, cy, cw, ch, lh;
    }

    final List<Item> items = new ArrayList<>();

    private static int color(String hex, int fallback) {
        try { return 0xff000000 | Integer.parseInt(hex, 16); } catch (Exception e) { return fallback; }
    }

    static SubtitleState parse(JSONObject json) {
        SubtitleState s = new SubtitleState();
        JSONArray arr = json.optJSONArray("items");
        if (arr == null) return s;
        for (int i = 0; i < arr.length(); i++) {
            JSONObject o = arr.optJSONObject(i);
            if (o == null) continue;
            Item it = new Item();
            it.text = o.optString("text", "");
            it.previous = o.optString("prev", "");
            it.kind = o.optString("kind", "dialogue");
            it.color = color(o.optString("color", "ffffff"), 0xffffffff);
            it.zx = (float) o.optDouble("zx", o.optDouble("ax", it.zx));
            it.zy = (float) o.optDouble("zy", o.optDouble("ay", it.zy));
            it.zw = (float) o.optDouble("zw", o.optDouble("aw", it.zw));
            it.zh = (float) o.optDouble("zh", o.optDouble("ah", it.zh));
            it.font = o.optString("font", "default");
            it.fs = (float) o.optDouble("fs", 1);
            it.bold = o.optBoolean("bold", true);
            it.effect = o.optString("effect", "shadow");
            it.boxColor = color(o.optString("boxc", "000000"), 0xff000000);
            it.boxOpacity = (float) o.optDouble("boxo", 0.75);
            it.dim = (float) o.optDouble("dim", 0);
            if (o.has("sc")) it.speakerColor = color(o.optString("sc"), 0);
            if (o.has("cw")) {
                it.cx = (float) o.optDouble("cx", 0); it.cy = (float) o.optDouble("cy", 0);
                it.cw = (float) o.optDouble("cw", 0); it.ch = (float) o.optDouble("ch", 0);
                it.lh = (float) o.optDouble("lh", 0);
            }
            if (!it.text.isEmpty()) s.items.add(it);
        }
        return s;
    }
}
