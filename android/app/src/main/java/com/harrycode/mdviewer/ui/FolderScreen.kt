package com.harrycode.mdviewer.ui

import android.net.Uri
import android.provider.DocumentsContract
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.harrycode.mdviewer.DocRef
import com.harrycode.mdviewer.Docs
import com.harrycode.mdviewer.FolderRef
import com.harrycode.mdviewer.MainActivity
import com.harrycode.mdviewer.R
import com.harrycode.mdviewer.Screen
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FolderScreen(act: MainActivity, s: Screen.Folder) {
    var entries by remember(s) { mutableStateOf<List<Docs.Entry>?>(null) }
    var failed by remember(s) { mutableStateOf(false) }
    LaunchedEffect(s) {
        val r = withContext(Dispatchers.IO) { runCatching { Docs.listTree(act, s.treeUri, s.dirId) } }
        entries = r.getOrNull() ?: emptyList()
        failed = r.isFailure
    }
    Scaffold(topBar = {
        TopAppBar(
            title = { Text(s.title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
            navigationIcon = {
                IconButton(onClick = { act.pop() }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, stringResource(R.string.back)) }
            },
        )
    }) { pad ->
        val list = entries
        when {
            list == null -> Box(Modifier.fillMaxSize().padding(pad), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            failed -> Text(stringResource(R.string.error_open), Modifier.padding(pad).padding(16.dp))
            list.isEmpty() -> Text(stringResource(R.string.empty_folder), Modifier.padding(pad).padding(16.dp))
            else -> LazyColumn(Modifier.fillMaxSize().padding(pad)) {
                items(list, key = { it.docId }) { e ->
                    Column(
                        Modifier.fillMaxWidth().clickable {
                            if (e.isDir) {
                                act.push(Screen.Folder(s.treeUri, e.docId, e.name))
                            } else {
                                val uri = DocumentsContract.buildDocumentUriUsingTree(Uri.parse(s.treeUri), e.docId)
                                act.openLinkedDoc(DocRef(uri.toString(), e.name, FolderRef.Tree(s.treeUri, s.dirId)))
                            }
                        }.padding(16.dp, 12.dp)
                    ) {
                        Text((if (e.isDir) "📁  " else "") + e.name, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        if (!e.isDir) {
                            Text(
                                android.text.format.Formatter.formatShortFileSize(act, e.size),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
            }
        }
    }
}
