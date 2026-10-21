package org.dwie.research.dwie_cams_app;
import java.util.*;
import java.util.function.Function;
public final class UsageEventTimeline {
  // Normalized reducer kinds, deliberately independent of Android event IDs.
  public static final int RESUMED = 101;
  public static final int PAUSED = 102;
  public static final int SCREEN_OFF = 103;
  public static final int SCREEN_ON = 104;
  public static final int LOCKED = 105;
  public static final int UNLOCKED = 106;
  public static final int SHUTDOWN = 107;
  public static final int STARTUP = 108;
  public static final class Event {
    public final long timeMs; public final int type; public final String packageName, activityKey;
    public Event(long timeMs,int type,String packageName,String activityKey) {this.timeMs=timeMs;this.type=type;this.packageName=packageName;this.activityKey=activityKey;}
  }
  public static final class Segment {
    public final long startMs,endMs; public final String category;
    public Segment(long startMs,long endMs,String category) {this.startMs=startMs;this.endMs=endMs;this.category=category;}
  }
  public static final class Result {
    public final List<Segment> segments; public final long unknownMs; public final boolean boundaryKnown;
    public Result(List<Segment> segments,long unknownMs) {this.segments=segments;this.unknownMs=unknownMs;this.boundaryKnown=unknownMs==0;}
  }
  /** Exclusive last-resumed foreground; unavailable boundaries remain unknown. */
  public static Result reduce(List<Event> events,long startMs,long endMs,Function<String,String> category) {
    if (endMs <= startMs) throw new IllegalArgumentException("Invalid interval");
    List<Event> ordered = new ArrayList<>(events);
    ordered.sort(Comparator.comparingLong(event -> event.timeMs));
    List<Segment> segments = new ArrayList<>();
    String foreground = null, activity = null;
    boolean known = false, screenOff = false, locked = false, shutdown = false;
    long cursor = startMs, unknown = 0;
    for (Event event : ordered) {
      if (event.timeMs >= endMs) break;
      long boundary = Math.max(startMs, event.timeMs);
      if (boundary > cursor) {
        if (!known) unknown += boundary - cursor;
        else if (foreground != null) addSegment(segments, cursor, boundary, category.apply(foreground));
        cursor = boundary;
      }
      switch (event.type) {
        case RESUMED:
          if (!screenOff && !locked && !shutdown && event.packageName != null) {
            foreground = event.packageName; activity = event.activityKey; known = true;
          }
          break;
        case PAUSED:
          if (foreground != null && foreground.equals(event.packageName)
              && Objects.equals(activity, event.activityKey)) {
            // Public Android events identify the class, not the activity
            // instance. Another same-class or multiwindow activity may remain.
            foreground = null; activity = null; known = false;
          }
          break;
        case SCREEN_OFF: screenOff = true; foreground = null; activity = null; known = true; break;
        case LOCKED: locked = true; foreground = null; activity = null; known = true; break;
        case SHUTDOWN: shutdown = true; foreground = null; activity = null; known = true; break;
        case SCREEN_ON:
          screenOff = false; foreground = null; activity = null; known = locked || shutdown; break;
        case UNLOCKED:
          locked = false; foreground = null; activity = null; known = screenOff || shutdown; break;
        case STARTUP:
          shutdown = false; screenOff = false; locked = false;
          foreground = null; activity = null; known = false; break;
        default: break;
      }
    }
    if (cursor < endMs) {
      if (!known) unknown += endMs - cursor;
      else if (foreground != null) addSegment(segments, cursor, endMs, category.apply(foreground));
    }
    return new Result(Collections.unmodifiableList(segments), unknown);
  }
  private static void addSegment(List<Segment> segments,long start,long end,String category) {
    String safeCategory = Arrays.asList("game","audio","video","image","social","news","maps","productivity","other").contains(category) ? category : "other";
    if (!segments.isEmpty()) {
      Segment previous = segments.get(segments.size()-1);
      if (previous.endMs == start && previous.category.equals(safeCategory)) {
        segments.set(segments.size()-1,new Segment(previous.startMs,end,safeCategory)); return;
      }
    }
    segments.add(new Segment(start,end,safeCategory));
  }
}
