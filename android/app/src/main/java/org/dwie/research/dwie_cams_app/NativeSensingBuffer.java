package org.dwie.research.dwie_cams_app;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Main-thread queue. Peek never consumes; acknowledge follows encrypted commit. */
public final class NativeSensingBuffer {
  public final String runId;
  private final long startMs, endMs;
  private final int capacity;
  private long sequence, delivered;
  public long dropped;
  private final ArrayDeque<Map<String, Object>> queue = new ArrayDeque<>();
  public NativeSensingBuffer(String runId, long startMs, long endMs, int capacity) {
    if (startMs < 0 || endMs <= startMs || capacity <= 0) throw new IllegalArgumentException();
    this.runId = runId; this.startMs = startMs; this.endMs = endMs; this.capacity = capacity;
  }
  public void append(String kind, long timestamp, int offset, Map<String, Object> payload) {
    if (timestamp < startMs || timestamp >= endMs) return;
    if (queue.size() == capacity) { queue.removeFirst(); dropped++; }
    Map<String, Object> record = new HashMap<>();
    record.put("kind", kind); record.put("timestamp_ms", timestamp);
    record.put("offset_minutes", offset); record.put("sequence", ++sequence);
    record.put("payload", new HashMap<>(payload)); queue.addLast(record);
  }
  public List<Map<String, Object>> peek(int limit) {
    List<Map<String, Object>> batch = new ArrayList<>();
    for (Map<String, Object> record : queue) {
      if (batch.size() == limit) break;
      batch.add(record); delivered = Math.max(delivered, (Long) record.get("sequence"));
    }
    return batch;
  }
  public void acknowledge(String run, long through) {
    if (!runId.equals(run) || through < 0 || through > delivered) throw new IllegalArgumentException();
    while (!queue.isEmpty() && (Long) queue.peekFirst().get("sequence") <= through) queue.removeFirst();
  }
  public int size() { return queue.size(); }
}
