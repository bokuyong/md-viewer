package com.harrycode.mdviewer.ui

import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.harrycode.mdviewer.DocRef
import com.harrycode.mdviewer.MainActivity
import com.harrycode.mdviewer.R
import com.harrycode.mdviewer.ViewerController
import kotlinx.coroutines.delay

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ViewerScreen(act: MainActivity, doc: DocRef) {
    val vc = act.viewer
    var searching by remember { mutableStateOf(false) }
    var query by remember { mutableStateOf("") }
    var menu by remember { mutableStateOf(false) }
    var toc by remember { mutableStateOf<List<ViewerController.TocItem>?>(null) }
    var fontDialog by remember { mutableStateOf(false) }
    var themeDialog by remember { mutableStateOf(false) }

    BackHandler {
        when {
            searching -> { searching = false; query = ""; vc.clearFind() }
            else -> vc.back { act.pop() }
        }
    }

    val title = doc.name.ifEmpty { doc.uri?.let { Uri.parse(it).lastPathSegment?.substringAfterLast('/') } ?: "" }
    val dark = act.effectiveTheme(androidx.compose.foundation.isSystemInDarkTheme()) == "dark"
    val pageBg = if (dark) Color(0xFF0D1117) else Color.White

    Scaffold(topBar = {
        if (searching) {
            SearchBar(
                query = query,
                onQuery = { query = it },
                count = vc.findTotal, index = vc.findIndex,
                onPrev = { vc.findPrev() }, onNext = { vc.findNext() },
                onClose = { searching = false; query = ""; vc.clearFind() },
            )
            LaunchedEffect(query) {
                delay(200)
                vc.find(query)
            }
        } else {
            TopAppBar(
                title = { Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                navigationIcon = {
                    IconButton(onClick = { vc.back { act.pop() } }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, stringResource(R.string.back)) }
                },
                actions = {
                    IconButton(onClick = { vc.toc { toc = it } }, enabled = vc.ready) {
                        Icon(Icons.AutoMirrored.Filled.List, stringResource(R.string.toc))
                    }
                    IconButton(onClick = { searching = true }, enabled = vc.ready) {
                        Icon(Icons.Default.Search, stringResource(R.string.search))
                    }
                    Box {
                        IconButton(onClick = { menu = true }) { Icon(Icons.Default.MoreVert, stringResource(R.string.more)) }
                        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                            DropdownMenuItem(text = { Text(stringResource(R.string.font_size)) }, onClick = { menu = false; fontDialog = true })
                            DropdownMenuItem(text = { Text(stringResource(R.string.theme)) }, onClick = { menu = false; themeDialog = true })
                            DropdownMenuItem(text = { Text(stringResource(R.string.share)) }, onClick = { menu = false; act.share(vc.current ?: doc) })
                        }
                    }
                },
            )
        }
    }) { pad ->
        Box(Modifier.fillMaxSize().padding(pad).background(pageBg)) {
            // 렌더러 크래시 후 새 WebView가 만들어지면 generation이 바뀌어 새로 붙는다
            key(vc.webGeneration) {
                AndroidView(
                    factory = { vc.ensureWebView().also { it.detachFromParent() } },
                    modifier = Modifier.fillMaxSize(),
                )
            }
            if (vc.loading) {
                Box(Modifier.fillMaxSize().background(pageBg), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
            }
            vc.error?.let { msg ->
                Box(Modifier.fillMaxSize().background(pageBg).padding(24.dp), contentAlignment = Alignment.Center) {
                    Text(msg, color = if (dark) Color.White else Color.Black)
                }
            }
        }
    }

    toc?.let { items ->
        ModalBottomSheet(onDismissRequest = { toc = null }) {
            Text(stringResource(R.string.toc), Modifier.padding(16.dp, 0.dp, 16.dp, 8.dp), style = MaterialTheme.typography.titleMedium)
            if (items.isEmpty()) {
                Text(stringResource(R.string.no_toc), Modifier.padding(16.dp))
            }
            LazyColumn(Modifier.padding(bottom = 24.dp)) {
                items(items, key = { it.id }) { t ->
                    Text(
                        t.text,
                        Modifier.fillMaxWidth().clickable { vc.scrollTo(t.id); toc = null }
                            .padding(start = (16 + (t.level - 1) * 16).dp, end = 16.dp, top = 10.dp, bottom = 10.dp),
                        style = if (t.level <= 2) MaterialTheme.typography.bodyLarge else MaterialTheme.typography.bodyMedium,
                        maxLines = 2, overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }

    if (fontDialog) {
        var v by remember { mutableStateOf(act.fontSize.toFloat()) }
        AlertDialog(
            onDismissRequest = { fontDialog = false },
            title = { Text(stringResource(R.string.font_size) + "  ${v.toInt()}px") },
            text = {
                Slider(value = v, onValueChange = { v = it; act.setFont(it.toInt()) }, valueRange = 12f..30f, steps = 17)
            },
            confirmButton = { TextButton(onClick = { fontDialog = false }) { Text(stringResource(R.string.close)) } },
        )
    }

    if (themeDialog) {
        AlertDialog(
            onDismissRequest = { themeDialog = false },
            title = { Text(stringResource(R.string.theme)) },
            text = {
                Column {
                    listOf(
                        "system" to R.string.theme_system,
                        "light" to R.string.theme_light,
                        "dark" to R.string.theme_dark,
                    ).forEach { (k, label) ->
                        Row(
                            Modifier.fillMaxWidth().clickable { act.setTheme(k); themeDialog = false }.padding(vertical = 4.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            RadioButton(selected = act.themeSetting == k, onClick = { act.setTheme(k); themeDialog = false })
                            Text(stringResource(label))
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { themeDialog = false }) { Text(stringResource(R.string.close)) } },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SearchBar(
    query: String,
    onQuery: (String) -> Unit,
    count: Int,
    index: Int,
    onPrev: () -> Unit,
    onNext: () -> Unit,
    onClose: () -> Unit,
) {
    val focus = remember { FocusRequester() }
    TopAppBar(
        title = {
            TextField(
                value = query,
                onValueChange = onQuery,
                singleLine = true,
                placeholder = { Text(stringResource(R.string.search)) },
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                keyboardActions = KeyboardActions(onSearch = { onNext() }),
                colors = TextFieldDefaults.colors(
                    focusedContainerColor = Color.Transparent,
                    unfocusedContainerColor = Color.Transparent,
                ),
                modifier = Modifier.fillMaxWidth().focusRequester(focus),
            )
        },
        navigationIcon = { IconButton(onClick = onClose) { Icon(Icons.Default.Close, stringResource(R.string.close)) } },
        actions = {
            if (query.isNotEmpty()) {
                Text(
                    if (count > 0) stringResource(R.string.search_count, index + 1, count) else "0",
                    style = MaterialTheme.typography.bodyMedium,
                )
            }
            IconButton(onClick = onPrev, enabled = count > 0) { Icon(Icons.Default.KeyboardArrowUp, stringResource(R.string.prev)) }
            IconButton(onClick = onNext, enabled = count > 0) { Icon(Icons.Default.KeyboardArrowDown, stringResource(R.string.next)) }
        },
    )
    LaunchedEffect(Unit) { focus.requestFocus() }
}
