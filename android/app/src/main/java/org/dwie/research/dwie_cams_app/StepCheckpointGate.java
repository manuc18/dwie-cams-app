package org.dwie.research.dwie_cams_app;

/** Cumulative counts need bounded checkpoints, not one SQL row per step. */
public final class StepCheckpointGate {
  public static final long INTERVAL_MS = 60000L;
  private Long emitted;
  private long emittedAt;
  public boolean take(long value, long elapsed, boolean force) {
    if (value < 0) throw new IllegalArgumentException();
    if (emitted != null && emitted == value) return false;
    if (!force && emitted != null && value > emitted && elapsed - emittedAt < INTERVAL_MS) return false;
    emitted = value; emittedAt = elapsed; return true;
  }
  public long remaining(long elapsed) { return Math.max(1L, INTERVAL_MS - (elapsed - emittedAt)); }
}
