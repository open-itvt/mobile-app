# Flutter Proguard Rules

# jUPnP missing OSGi classes
-dontwarn org.osgi.service.**

# If you still see issues with jUPnP, you might need to keep its classes
-keep class org.jupnp.** { *; }
-keep interface org.jupnp.** { *; }
-dontwarn org.jupnp.**

# Cast SDK creates this class by the name given in the manifest
-keep class my.itvt.CastOptionsProvider { *; }

# flutter_local_notifications stores scheduled reminders with Gson; without these release builds lose them
-keepattributes Signature
-keep class com.dexterous.** { *; }
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
