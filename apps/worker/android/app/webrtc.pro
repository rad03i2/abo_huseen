# Native WebRTC calls back into Java by class and method name.
-keep class org.webrtc.** { *; }
# JNI bootstrap also resolves org.jni_zero.JniZero by its original name.
-keep class org.jni_zero.** { *; }
-keep class iq.sijil.common.GroupAudio { *; }
-keep class iq.sijil.common.VoicePeaks { *; }
