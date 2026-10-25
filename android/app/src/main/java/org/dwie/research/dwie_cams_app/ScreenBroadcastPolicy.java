package org.dwie.research.dwie_cams_app;

import android.content.Context;
import android.content.Intent;

/** Only Android protected actions are accepted. No custom/exported app intents. */
public final class ScreenBroadcastPolicy {
  public static final String PROVENANCE = "android_screen_broadcasts_v2";
  private ScreenBroadcastPolicy() {}
  public static String[] actions() {
    return new String[] { Intent.ACTION_SCREEN_ON, Intent.ACTION_SCREEN_OFF, Intent.ACTION_USER_PRESENT };
  }
  public static String stateFor(String action) {
    if (Intent.ACTION_SCREEN_ON.equals(action)) return "on";
    if (Intent.ACTION_SCREEN_OFF.equals(action)) return "off";
    if (Intent.ACTION_USER_PRESENT.equals(action)) return "unlocked";
    return null;
  }
  public static int receiverFlags(int sdk) {
    // Privileged system apps can emit USER_PRESENT under a different UID.
    // These three actions are protected by Android against third-party senders.
    return sdk >= 33 ? Context.RECEIVER_EXPORTED : 0;
  }
}
