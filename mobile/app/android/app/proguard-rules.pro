# The Go engine (gomobile) is reached through JNI by name: R8 must keep it.
-keep class go.** { *; }
-keep class core.** { *; }
