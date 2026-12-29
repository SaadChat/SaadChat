# SaadChat release rules (R8 / ProGuard).
# R8 shrinks and OBFUSCATES the Android code in the release build. These rules keep the libraries that
# need reflection or native bindings working. If a release-only crash ever appears, read the
# "Missing class" message or the stack trace and add a -keep line here.

# --- Agora (voice + video calls) ---
-keep class io.agora.**{*;}
-dontwarn io.agora.**

# --- flutter_secure_storage (the keys of the encryption live in the Android Keystore) ---
-keep class com.it_nomads.fluttersecurestorage.** { *; }

# --- flutter_local_notifications (reads / writes JSON with Gson) ---
-keep class com.dexterous.** { *; }
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keepattributes Signature
-keepattributes *Annotation*

# --- The Flutter engine mentions Play Core classes that are not in the app ---
-dontwarn com.google.android.play.core.**
-dontwarn io.flutter.embedding.engine.deferredcomponents.**

# --- Less information for people who take the app apart: no debug logs in release ---
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int i(...);
}
