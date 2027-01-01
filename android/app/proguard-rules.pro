# What R8 must leave alone when it takes unused code out of the release build.
# Without this file photo reading breaks, and only in release builds: ML Kit,
# LiteRT and the plugins look classes up by name, which R8 can't see. Those are
# kept whole; what gets smaller are the libraries under them (AndroidX, Kotlin).
# .github/scripts/check_android.py looks whether everything is still there.

# Google Play's limit is on size, and taking unused code out is far more than
# enough for it. So the rest stays as its makers built and tested it, under its own
# name: less can break, and crash reports stay readable.
-dontoptimize
-dontobfuscate

# Ours, Flutter's and the plugins': called from Dart by name, or from C++.
-keep class io.github.shivanjayb.clothesly.** { *; }
-keep class io.flutter.** { *; }
-keep class com.github.dart_lang.** { *; }
-keep class com.baseflow.geolocator.** { *; }
-keep class com.llfbandit.app_links.** { *; }
-keep class com.tekartik.sqflite.** { *; }
-keep class dev.fluttercommunity.plus.packageinfo.** { *; }
# package:jni can ask for these.
-keep class kotlin.Unit { *; }
-keep class kotlin.Result { *; }
-keep class kotlin.Result$Failure { *; }
-keep class kotlin.coroutines.Continuation { *; }

# ML Kit and what it is made of. The manifest names its registrars, whose
# constructors no code calls; its C++ finds Java classes, methods and fields by
# name, and so does the protobuf inside it.
-keep class com.google.** { *; }
# Runs the models that find clothes, from C++.
-keep class org.tensorflow.lite.** { *; }

# ML Kit brings WorkManager, which starts with the app and makes its database and
# helpers by name, with constructors its own rules forget.
-keep class androidx.work.** { *; }
-keep class androidx.room.** { *; }
-keep class * implements androidx.startup.Initializer { <init>(); }
# Saved settings, with a protobuf of their own.
-keep class androidx.datastore.** { *; }

-keepattributes Signature,InnerClasses,EnclosingMethod,Exceptions,*Annotation*

# Flutter can fetch parts of an app later, from Google Play. This app doesn't, so
# the library for that was never in it.
-dontwarn com.google.android.play.core.**
