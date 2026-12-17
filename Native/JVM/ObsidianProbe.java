public final class ObsidianProbe {
    public static void main(String[] args) {
        if (Runtime.version().feature() != 21) throw new IllegalStateException("Expected Java 21");
        System.out.println("ObsidianX JVM " + Runtime.version());
        System.out.println("Max heap bytes " + Runtime.getRuntime().maxMemory());
        System.err.println("ObsidianX stderr OK");
        System.out.println("ObsidianX main OK");
    }
}
