# JNI: 네이티브가 호출하는 클래스/메서드 이름 유지
-keepclasseswithmembernames class * {
    native <methods>;
}
# WebView JS 브리지
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
