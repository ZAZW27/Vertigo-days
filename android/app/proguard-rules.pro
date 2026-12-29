# Flutter wrapper & plugin keep rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Optional Play Core deferred component references inside Flutter engine
-dontwarn com.google.android.play.core.**

# Keep Vertigo Home Widget & local notification receivers
-keep class com.remah.remah.VertigoWidgetProvider { *; }
-keep class com.dexterous.flutterlocalnotifications.** { *; }

# Keep flutter_secure_storage & Tink crypto classes intact under R8
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class com.google.crypto.tink.** { *; }
-dontwarn com.google.crypto.tink.**
-dontwarn javax.annotation.**
