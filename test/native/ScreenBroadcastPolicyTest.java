package org.dwie.research.dwie_cams_app;
import android.content.Context;
import android.content.Intent;
import java.util.Arrays;
public final class ScreenBroadcastPolicyTest {
  private static void check(boolean value) { if (!value) throw new AssertionError(); }
  public static void main(String[] args) {
    check(ScreenBroadcastPolicy.receiverFlags(32)==0);
    check(ScreenBroadcastPolicy.receiverFlags(33)==Context.RECEIVER_EXPORTED);
    check(ScreenBroadcastPolicy.receiverFlags(37)==Context.RECEIVER_EXPORTED);
    check(ScreenBroadcastPolicy.receiverFlags(33)!=Context.RECEIVER_NOT_EXPORTED);
    check(Arrays.equals(ScreenBroadcastPolicy.actions(), new String[]{Intent.ACTION_SCREEN_ON,Intent.ACTION_SCREEN_OFF,Intent.ACTION_USER_PRESENT}));
    check("on".equals(ScreenBroadcastPolicy.stateFor(Intent.ACTION_SCREEN_ON)));
    check("off".equals(ScreenBroadcastPolicy.stateFor(Intent.ACTION_SCREEN_OFF)));
    check("unlocked".equals(ScreenBroadcastPolicy.stateFor(Intent.ACTION_USER_PRESENT)));
    check(ScreenBroadcastPolicy.stateFor(Intent.ACTION_USER_UNLOCKED)==null);
    check(ScreenBroadcastPolicy.stateFor("org.evil.UNLOCKED")==null);
    check(ScreenBroadcastPolicy.stateFor(null)==null);
    String[] actions=ScreenBroadcastPolicy.actions(); actions[0]="org.evil.UNLOCKED";
    check(ScreenBroadcastPolicy.actions()[0].equals(Intent.ACTION_SCREEN_ON));
    System.out.println("protected screen broadcast SDK contract passed");
  }
}
