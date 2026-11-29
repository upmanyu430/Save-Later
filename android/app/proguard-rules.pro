# Preserve Android XMLPull interfaces matched against framework XmlBlock$Parser at runtime
# (used by androidx.core.content.FileProvider / share_plus ShareFileProvider).
-keep class org.xmlpull.v1.** { *; }
-dontwarn org.xmlpull.v1.**

# Keep share_plus FileProvider classes intact under R8 minification.
-keep class dev.fluttercommunity.plus.share.** { *; }
-keep class androidx.core.content.FileProvider { *; }
