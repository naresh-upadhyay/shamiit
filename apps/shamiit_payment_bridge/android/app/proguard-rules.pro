# Room & WorkManager (prevent R8 from obfuscating or removing WorkDatabase_Impl)
-keep class * extends androidx.room.RoomDatabase { *; }
-keepclassmembers class * extends androidx.room.RoomDatabase { *; }
-keep class androidx.work.** { *; }
-keep class androidx.room.** { *; }

# Tink / AndroidX Security Crypto
-dontwarn com.google.errorprone.annotations.Immutable
-dontwarn javax.annotation.concurrent.GuardedBy
-keepclassmembers class com.google.crypto.tink.** { *; }

# Gson serialization models
-keepclassmembers class * {
    @com.google.gson.annotations.SerializedName <fields>;
}
