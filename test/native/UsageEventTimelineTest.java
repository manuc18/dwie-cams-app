package org.dwie.research.dwie_cams_app;
import java.util.*;
import static org.dwie.research.dwie_cams_app.UsageEventTimeline.*;
public final class UsageEventTimelineTest {
  static UsageEventTimeline.Event e(long t,int type,String p,String activity) {
    return new UsageEventTimeline.Event(t,type,p,activity);
  }
  static void check(boolean condition,String message) { if(!condition) throw new AssertionError(message); }
  static long total(UsageEventTimeline.Result r) {long n=0;for(UsageEventTimeline.Segment s:r.segments)n+=s.endMs-s.startMs;return n;}
  public static void main(String[] args) {
    UsageEventTimeline.Result r=UsageEventTimeline.reduce(Arrays.asList(
      e(0,RESUMED,"a","a1"),e(300,PAUSED,"a","a1"),e(400,RESUMED,"b","b1"),e(800,PAUSED,"b","b1")),100,1000,p->p.equals("a")?"social":"other");
    check(total(r)==600,"clip prior resume and preserve exact segments");
    check(r.segments.get(0).startMs==100 && r.segments.get(0).endMs==300,"interval bounds");
    r=UsageEventTimeline.reduce(Arrays.asList(e(0,RESUMED,"a","a1"),e(200,SCREEN_OFF,null,null),e(700,SCREEN_ON,null,null),e(900,RESUMED,"b","b1")),100,1000,p->"other");
    check(total(r)==200,"screen-off must not bridge overnight");
    r=UsageEventTimeline.reduce(Arrays.asList(e(0,RESUMED,"a","old"),e(200,RESUMED,"a","new"),e(250,PAUSED,"a","old"),e(400,PAUSED,"a","new")),100,1000,p->"social");
    check(total(r)==300,"old activity pause cannot close new activity");
    r=UsageEventTimeline.reduce(Arrays.asList(e(0,RESUMED,"a","a1"),e(200,RESUMED,"b","b1"),e(250,PAUSED,"a","a1"),e(400,PAUSED,"b","b1")),100,1000,p->"other");
    check(total(r)==300,"exclusive foreground avoids multiwindow double counting");
    r=UsageEventTimeline.reduce(Collections.emptyList(),100,1000,p->"other");
    check(total(r)==0 && !r.boundaryKnown,"empty OS result is unknown, not confirmed zero use");
    r=UsageEventTimeline.reduce(Arrays.asList(e(0,SCREEN_OFF,null,null)),100,1000,p->"other");
    check(total(r)==0 && r.boundaryKnown,"known screen-off interval is observable zero use");
    r=UsageEventTimeline.reduce(Arrays.asList(e(0,RESUMED,"a","a1"),e(500,SHUTDOWN,null,null)),100,1000,p->"other");
    check(total(r)==400,"shutdown terminates active activity");
    r=UsageEventTimeline.reduce(Arrays.asList(e(0,RESUMED,"a","a1"),e(200,RESUMED,"a","a1"),e(400,PAUSED,"a","a1")),100,1000,p->"social");
    check(total(r)==300,"duplicate resume must not inflate duration");
    r=UsageEventTimeline.reduce(Arrays.asList(e(400,PAUSED,"a","a1"),e(0,RESUMED,"a","a1")),100,1000,p->"other");
    check(total(r)==300,"events are processed in timestamp order");
    check(r.segments.get(0).category.equals("other"),"only minimized category returned");
    r=UsageEventTimeline.reduce(Arrays.asList(e(0,RESUMED,"a","a1"),e(200,SCREEN_OFF,null,null),e(700,SCREEN_ON,null,null),e(900,RESUMED,"b","b1")),100,1000,p->"other");
    check(r.unknownMs==200 && !r.boundaryKnown,"screen interactive remains unknown until resume");
    r=UsageEventTimeline.reduce(Arrays.asList(e(0,RESUMED,"a","a1"),e(200,LOCKED,null,null),e(300,RESUMED,"a","a1"),e(500,UNLOCKED,null,null),e(800,RESUMED,"a","a1")),100,1000,p->"social");
    check(total(r)==300 && r.unknownMs==300,"lock closes activity and unlock does not invent foreground");
    r=UsageEventTimeline.reduce(Arrays.asList(e(0,RESUMED,"a","a1"),e(200,SHUTDOWN,null,null),e(600,STARTUP,null,null),e(800,RESUMED,"b","b1")),100,1000,p->"other");
    check(total(r)==300 && r.unknownMs==200,"startup creates unknown interval until explicit resume");
    r=UsageEventTimeline.reduce(Arrays.asList(e(200,RESUMED,"a","a1"),e(400,PAUSED,"a","a1")),100,1000,p->"social");
    check(r.unknownMs==700 && total(r)==200,"missing initial state counts exact unknown duration");
    r=UsageEventTimeline.reduce(Arrays.asList(e(0,SCREEN_OFF,null,null),e(1000,RESUMED,"a","a1")),100,1000,p->"other");
    check(total(r)==0 && r.unknownMs==0,"half-open end excludes next interval event");
    r=UsageEventTimeline.reduce(Arrays.asList(e(0,RESUMED,"a","a1"),e(200,RESUMED,"b","b1")),100,1000,p->"private-label");
    check(r.segments.size()==1 && r.segments.get(0).category.equals("other"),"category allowlist and adjacent-category coalescing");
    r=UsageEventTimeline.reduce(Collections.emptyList(),100,1000,p->"other");
    check(r.unknownMs==900,"empty interval entirely unknown");
    for (UsageEventTimeline.Segment segment:r.segments) {
      check(segment.startMs>=100 && segment.endMs<=1000 && segment.endMs>segment.startMs,"all output segments bounded");
    }
    r=UsageEventTimeline.reduce(Arrays.asList(
      e(0,RESUMED,"a","same.class"),e(200,RESUMED,"a","same.class"),
      e(400,PAUSED,"a","same.class")),100,1000,p->"social");
    check(total(r)==300 && r.unknownMs==600 && !r.boundaryKnown,
      "same-class overlapping instances cannot establish confirmed zero after pause");
    System.out.println("17 native interval scenarios passed");
  }
}
