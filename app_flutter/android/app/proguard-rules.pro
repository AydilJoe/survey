# Release shrinking rules for Duitful (Flutter's Gradle plugin adds this
# file to the release build's R8 rules).

# The background "I've paid" check: WorkManager stores the worker's class
# name and creates it by reflection, so the name must survive — the same
# name the Capacitor app scheduled, so an existing check carries on.
-keep class com.aydiljoe.duitful.plugins.DuitfulRelayWorker { *; }

# Room builds every database by reflection (Class.forName(name + "_Impl"),
# then its no-argument constructor). R8's full mode stripped
# WorkDatabase_Impl's constructor in the Capacitor app's 1.53.0 and every
# launch crashed; keep it (scripts/patch-android-play-vitals.mjs).
-keep class * extends androidx.room.RoomDatabase { <init>(); }
