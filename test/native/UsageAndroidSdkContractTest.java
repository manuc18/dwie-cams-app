package org.dwie.research.dwie_cams_app;

import android.app.usage.UsageEvents;
import java.util.Arrays;

/** Executes the production adapter against the installed Android SDK contract. */
public final class UsageAndroidSdkContractTest {
  public static void main(String[] args) {
    for (int sdk : new int[] {24, 25}) {
      if (UsageAndroidEventAdapter.categoryOrUnknown(sdk, () -> {
        throw new NoSuchFieldError("ApplicationInfo.category unavailable");
      }) != -1) {
        throw new AssertionError("Older Android must use unknown category");
      }
    }
    if (UsageAndroidEventAdapter.categoryOrUnknown(26, () -> 4) != 4) {
      throw new AssertionError("Android 26+ must retain category");
    }
    int[][] pairs = {
      {UsageEvents.Event.ACTIVITY_RESUMED, UsageEventTimeline.RESUMED},
      {UsageEvents.Event.ACTIVITY_PAUSED, UsageEventTimeline.PAUSED},
      {UsageEvents.Event.SCREEN_NON_INTERACTIVE, UsageEventTimeline.SCREEN_OFF},
      {UsageEvents.Event.SCREEN_INTERACTIVE, UsageEventTimeline.SCREEN_ON},
      {UsageEvents.Event.KEYGUARD_SHOWN, UsageEventTimeline.LOCKED},
      {UsageEvents.Event.KEYGUARD_HIDDEN, UsageEventTimeline.UNLOCKED},
      {UsageEvents.Event.DEVICE_SHUTDOWN, UsageEventTimeline.SHUTDOWN},
      {UsageEvents.Event.DEVICE_STARTUP, UsageEventTimeline.STARTUP}
    };
    for (int[] pair : pairs) {
      if (UsageAndroidEventAdapter.kind(pair[0]) != pair[1]) {
        throw new AssertionError("Incorrect SDK adapter mapping: " + Arrays.toString(pair));
      }
    }
    if (UsageAndroidEventAdapter.kind(9999) != 0) {
      throw new AssertionError("Unrelated Android events must be ignored");
    }
    UsageEventTimeline.Result result = UsageEventTimeline.reduce(Arrays.asList(
        new UsageEventTimeline.Event(0,
            UsageAndroidEventAdapter.kind(UsageEvents.Event.ACTIVITY_RESUMED), "a", "a"),
        new UsageEventTimeline.Event(200,
            UsageAndroidEventAdapter.kind(UsageEvents.Event.SCREEN_NON_INTERACTIVE), null, null)),
        100, 1000, name -> "other");
    if (result.segments.size() != 1 || result.segments.get(0).endMs != 200 || result.unknownMs != 0) {
      throw new AssertionError("SDK screen-off must leave known zero");
    }
    result = UsageEventTimeline.reduce(Arrays.asList(
        new UsageEventTimeline.Event(0,
            UsageAndroidEventAdapter.kind(UsageEvents.Event.SCREEN_NON_INTERACTIVE), null, null),
        new UsageEventTimeline.Event(200,
            UsageAndroidEventAdapter.kind(UsageEvents.Event.SCREEN_INTERACTIVE), null, null)),
        100, 1000, name -> "other");
    if (!result.segments.isEmpty() || result.unknownMs != 800) {
      throw new AssertionError("SDK screen-on must remain unknown until explicit resume");
    }
    System.out.println("8 Android SDK adapter mappings passed");
  }
}
