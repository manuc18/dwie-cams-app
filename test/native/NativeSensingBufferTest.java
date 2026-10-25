package org.dwie.research.dwie_cams_app;
import java.util.*;
public class NativeSensingBufferTest {
  static void check(boolean ok) { if (!ok) throw new AssertionError(); }
  public static void main(String[] args) {
    NativeSensingBuffer b = new NativeSensingBuffer("run",100,1000,2);
    b.append("screen",99,330,Collections.emptyMap());
    b.append("screen",1000,330,Collections.emptyMap()); check(b.size()==0);
    b.append("screen",100,330,Collections.emptyMap());
    b.append("heartbeat",200,330,Collections.emptyMap());
    check(b.peek(1).size()==1 && b.size()==2);
    try { b.acknowledge("wrong",1); throw new AssertionError(); } catch(IllegalArgumentException expected) {}
    try { b.acknowledge("run",2); throw new AssertionError(); } catch(IllegalArgumentException expected) {}
    b.acknowledge("run",1); check(b.size()==1);
    b.append("steps",300,330,Collections.emptyMap());
    b.append("heartbeat",400,330,Collections.emptyMap());
    check(b.size()==2 && b.dropped==1);
    check((Long)b.peek(512).get(0).get("sequence")==3L);
    b.acknowledge("run",4); check(b.size()==0);
    for(long t=100;t<1000;t++) { b.append("heartbeat",t,0,Collections.emptyMap()); b.peek(1); b.acknowledge("run",(Long)b.peek(1).get(0).get("sequence")); }
    check(b.size()==0); System.out.println("native queue checks passed");
  }
}
