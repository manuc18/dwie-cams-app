package org.dwie.research.dwie_cams_app;

import android.app.usage.UsageEvents;
import java.util.function.IntSupplier;

/** Converts Android's event IDs to the platform-independent timeline kinds. */
public final class UsageAndroidEventAdapter {
  private UsageAndroidEventAdapter() {}

  /** Public SDK identity; Android does not expose a public activity instance ID. */
  public static String activityKey(UsageEvents.Event event) {
    return event.getClassName();
  }

  /** Read the category lazily: the field does not exist on Android 24/25. */
  public static int categoryOrUnknown(int sdkInt, IntSupplier category) {
    return sdkInt < 26 ? -1 : category.getAsInt();
  }

  public static int kind(int androidEventType) {
    switch (androidEventType) {
      case UsageEvents.Event.ACTIVITY_RESUMED: return UsageEventTimeline.RESUMED;
      case UsageEvents.Event.ACTIVITY_PAUSED: return UsageEventTimeline.PAUSED;
      case UsageEvents.Event.SCREEN_NON_INTERACTIVE: return UsageEventTimeline.SCREEN_OFF;
      case UsageEvents.Event.SCREEN_INTERACTIVE: return UsageEventTimeline.SCREEN_ON;
      case UsageEvents.Event.KEYGUARD_SHOWN: return UsageEventTimeline.LOCKED;
      case UsageEvents.Event.KEYGUARD_HIDDEN: return UsageEventTimeline.UNLOCKED;
      case UsageEvents.Event.DEVICE_SHUTDOWN: return UsageEventTimeline.SHUTDOWN;
      case UsageEvents.Event.DEVICE_STARTUP: return UsageEventTimeline.STARTUP;
      default: return 0;
    }
  }
}
