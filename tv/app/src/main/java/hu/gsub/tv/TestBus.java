package hu.gsub.tv;

/** A beállító képernyő próbafeliratának átadása a háttérszolgáltatásnak. */
final class TestBus {
    static volatile SubtitleServer.Listener target;
    static void post(SubtitleState state) {
        SubtitleServer.Listener t = target;
        if (t != null) t.onState(state);
    }
}
