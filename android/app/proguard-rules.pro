# Flutter embedding & plugin wrapper classes
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }

# Flutter optionally references Play Core deferred components which are unused in Melodica
-dontwarn com.google.android.play.core.**

# Melodica native Android classes (Activity, Services, ContentProvider, Platform Channels)
-keep class com.melodica.app.** { *; }

# audio_service & AndroidX / MediaBrowserService / MediaSession
-keep class com.ryanheise.audioservice.** { *; }
-keep class androidx.media.** { *; }
-keep class androidx.media3.** { *; }
-keep class android.support.v4.media.** { *; }

# just_audio & audio_session
-keep class com.ryanheise.just_audio.** { *; }
-keep class com.ryanheise.audio_session.** { *; }
-keep class com.google.android.exoplayer2.** { *; }

# sqflite
-keep class com.tekartik.sqflite.** { *; }

# Kotlin metadata, annotations, and generics used by reflection/plugins
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod,RuntimeVisibleAnnotations
-keep class kotlin.Metadata { *; }
-keepclassmembers class **$WhenMappings {
    <fields>;
}
