package com.harrycode.mdviewer.ui

import android.os.SystemClock
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.harrycode.mdviewer.AllFiles
import com.harrycode.mdviewer.MainActivity
import com.harrycode.mdviewer.R
import com.harrycode.mdviewer.Screen
import java.text.DateFormat
import java.util.Date

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(act: MainActivity) {
    Scaffold(topBar = { TopAppBar(title = { Text(stringResource(R.string.app_name)) }) }) { pad ->
        LazyColumn(
            Modifier.fillMaxSize().padding(pad),
            contentPadding = PaddingValues(bottom = 32.dp),
        ) {
            item {
                Row(Modifier.fillMaxWidth().padding(16.dp, 8.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Button(onClick = { act.pickFile() }, modifier = Modifier.weight(1f)) { Text(stringResource(R.string.open_file)) }
                    FilledTonalButton(onClick = { act.pickFolder() }, modifier = Modifier.weight(1f)) {
                        Icon(Icons.Default.Add, null); Spacer(Modifier.width(4.dp)); Text(stringResource(R.string.add_folder))
                    }
                }
            }

            if (act.folders.isNotEmpty()) {
                item { SectionTitle(stringResource(R.string.folders)) }
                items(act.folders, key = { "f:" + it.treeUri }) { f ->
                    Row(
                        Modifier.fillMaxWidth().clickable {
                            act.push(Screen.Folder(f.treeUri, android.provider.DocumentsContract.getTreeDocumentId(android.net.Uri.parse(f.treeUri)), f.name))
                        }.padding(start = 16.dp, end = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("📁  " + f.name, Modifier.weight(1f).padding(vertical = 14.dp), maxLines = 1, overflow = TextOverflow.Ellipsis)
                        IconButton(onClick = { act.removeFolder(f) }) { Icon(Icons.Default.Close, stringResource(R.string.remove)) }
                    }
                }
            }

            if (AllFiles.SUPPORTED) {
                item { AllFilesCard(act) }
                if (act.scanned.isNotEmpty()) {
                    items(act.scanned, key = { "s:" + it.path }) { f ->
                        Column(Modifier.fillMaxWidth().clickable { act.openScanned(f) }.padding(16.dp, 10.dp)) {
                            Text(f.name, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(
                                f.parent?.removePrefix("/storage/emulated/0") ?: "",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1, overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
            }

            item { SectionTitle(stringResource(R.string.recent)) }
            if (act.recents.isEmpty()) {
                item {
                    Text(
                        stringResource(R.string.no_recent),
                        Modifier.padding(16.dp),
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
            items(act.recents, key = { "r:" + it.doc.uri }) { r ->
                Row(
                    Modifier.fillMaxWidth().clickable { act.showDoc(r.doc, SystemClock.uptimeMillis()) }.padding(start = 16.dp, end = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f).padding(vertical = 10.dp)) {
                        Text(r.doc.name, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(
                            DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT).format(Date(r.time)),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    IconButton(onClick = { act.removeRecent(r) }) { Icon(Icons.Default.Close, stringResource(R.string.remove)) }
                }
            }
        }
    }
}

@Composable
private fun SectionTitle(t: String) {
    Column {
        HorizontalDivider(Modifier.padding(top = 8.dp))
        Text(
            t, Modifier.padding(16.dp, 12.dp, 16.dp, 4.dp),
            style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold,
            color = MaterialTheme.colorScheme.primary,
        )
    }
}

@Composable
private fun AllFilesCard(act: MainActivity) {
    Card(Modifier.fillMaxWidth().padding(16.dp, 8.dp)) {
        Column(Modifier.padding(16.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.all_md), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                if (act.allFilesGranted) {
                    IconButton(onClick = { act.scanAll() }, enabled = !act.scanning) {
                        Icon(Icons.Default.Refresh, stringResource(R.string.scan))
                    }
                }
            }
            when {
                !act.allFilesGranted -> {
                    Text(stringResource(R.string.all_md_desc), style = MaterialTheme.typography.bodyMedium)
                    Spacer(Modifier.padding(4.dp))
                    Button(onClick = { act.requestAllFiles() }) { Text(stringResource(R.string.grant_permission)) }
                }
                act.scanning -> Text(stringResource(R.string.scanning))
                else -> Text(stringResource(R.string.scan_result, act.scanned.size), style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}
