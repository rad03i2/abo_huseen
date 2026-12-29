# Native WebRTC calls back into Java by class and method name.
-keep class org.webrtc.** { *; }
# JNI bootstrap also resolves org.jni_zero.JniZero by its original name.
# Retain native entry points, allowing the unused Java-only class loader setter
# to shrink. This standalone AAR does not ship Chromium's JniZeroJni delegate.
-keep class org.jni_zero.JniZero {
    static java.lang.Object[] init();
    @org.jni_zero.CalledByNative <methods>;
}
-keep class org.jni_zero.CommonApis { @org.jni_zero.CalledByNative <methods>; }
-keep class iq.sijil.common.GroupAudio { *; }
-keep class iq.sijil.common.VoicePeaks { *; }
