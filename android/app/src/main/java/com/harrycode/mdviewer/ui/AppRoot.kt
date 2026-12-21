package com.harrycode.mdviewer.ui

import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.core.view.WindowCompat
import androidx.compose.ui.platform.LocalContext
import com.harrycode.mdviewer.MainActivity
import com.harrycode.mdviewer.Screen

@Composable
fun AppRoot(act: MainActivity) {
    val systemDark = isSystemInDarkTheme()
    val effective = act.effectiveTheme(systemDark)
    val dark = effective == "dark"
    val ctx = LocalContext.current
    val scheme = when {
        Build.VERSION.SDK_INT >= 31 -> if (dark) dynamicDarkColorScheme(ctx) else dynamicLightColorScheme(ctx)
        dark -> darkColorScheme()
        else -> lightColorScheme()
    }
    LaunchedEffect(effective) { act.viewer.applyTheme(effective) }
    // 앱 테마(시스템과 다를 수 있음)에 맞춰 상태바·내비바 아이콘 색
    SideEffect {
        WindowCompat.getInsetsController(act.window, act.window.decorView).apply {
            isAppearanceLightStatusBars = !dark
            isAppearanceLightNavigationBars = !dark
        }
    }

    MaterialTheme(colorScheme = scheme) {
        when (val top = act.stack.lastOrNull()) {
            is Screen.Home, null -> HomeScreen(act)
            is Screen.Folder -> {
                BackHandler { act.pop() }
                FolderScreen(act, top)
            }
            is Screen.Viewer -> ViewerScreen(act, top.doc)
        }
    }
}
