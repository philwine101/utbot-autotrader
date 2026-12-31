package com.utbot.autotrader

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { MaterialTheme { Surface { DashboardScreen() } } }
    }
}

private data class Event(
    val kind: String,
    val message: String,
    val createdAt: String,
    val price: Double?,
    val pnl: Double?,
    val demoGuard: Boolean
)

private data class Snapshot(val events: List<Event>)

@Composable
private fun DashboardScreen() {
    var endpoint by remember { mutableStateOf("") }
    var token by remember { mutableStateOf("") }
    var events by remember { mutableStateOf<List<Event>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var loading by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    val signals = events.filter { it.kind == "signal_buy" || it.kind == "signal_sell" }
    val closes = events.filter { it.kind == "order_close" }
    val realized = closes.mapNotNull { it.pnl }.sum()
    val latest = events.firstOrNull()

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp)) {
        Text("UT Bot AutoTrader", style = MaterialTheme.typography.headlineSmall)
        Text("Read-only MT5 demo monitor · GBP/USD · M15")
        Spacer(Modifier.height(16.dp))
        OutlinedTextField(
            value = endpoint,
            onValueChange = { endpoint = it },
            label = { Text("Bridge HTTPS URL") },
            placeholder = { Text("https://your-host.example") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = token,
            onValueChange = { token = it },
            label = { Text("Bridge bearer token (not saved)") },
            visualTransformation = PasswordVisualTransformation(),
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        Button(
            enabled = !loading,
            onClick = {
                scope.launch {
                    loading = true
                    error = null
                    try {
                        events = fetchSnapshot(endpoint, token).events
                    } catch (e: Exception) {
                        error = e.message ?: "Unable to load bridge data"
                    } finally {
                        loading = false
                    }
                }
            }
        ) { Text(if (loading) "Refreshing…" else "Refresh from MT5") }
        error?.let { Text("Connection error: $it", color = MaterialTheme.colorScheme.error) }
        if (loading) CircularProgressIndicator()

        Spacer(Modifier.height(16.dp))
        Text("Account safety", style = MaterialTheme.typography.titleMedium)
        Text(
            when (latest?.demoGuard) {
                true -> "Latest EA report: demo account guard passed."
                false -> "Latest EA report: demo guard failed; EA must not trade."
                null -> "No EA data yet. No account status is assumed."
            }
        )
        Text("Signals reported: ${signals.size}   ·   BUY ${signals.count { it.kind == "signal_buy" }} / SELL ${signals.count { it.kind == "signal_sell" }}")
        Text("Closed trades reported: ${closes.size}   ·   Realized P/L: ${realized.asMoney()}")
        Text("P/L includes only close events received from MT5; missing data is not estimated.")

        Spacer(Modifier.height(16.dp))
        Text("Recent signals & trade history", style = MaterialTheme.typography.titleMedium)
        if (events.isEmpty()) Text("No events received. Configure HTTPS and run the EA on demo.")
        LazyColumn(modifier = Modifier.fillMaxWidth().height(360.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(events, key = { "${it.createdAt}-${it.kind}-${it.message}" }) { event ->
                Card(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(12.dp)) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                            Text(event.kind.replace('_', ' ').uppercase(), style = MaterialTheme.typography.titleSmall)
                            Text(event.createdAt)
                        }
                        Text(event.message)
                        event.price?.let { Text("Reported price: ${"%.5f".format(it)}") }
                        event.pnl?.let { Text("Reported realized P/L: ${it.asMoney()}") }
                    }
                }
            }
        }
        Spacer(Modifier.height(8.dp))
        Text("Risk settings: 0.5% equity · 1.5×ATR stop · 2R target. The app cannot place orders.")
    }
}

private suspend fun fetchSnapshot(endpoint: String, token: String): Snapshot = withContext(Dispatchers.IO) {
    require(endpoint.startsWith("https://", ignoreCase = true)) { "Use an HTTPS bridge URL." }
    require(token.isNotBlank()) { "Enter the bridge bearer token." }
    val base = endpoint.trimEnd('/')
    val connection = (URL("$base/v1/status").openConnection() as HttpURLConnection).apply {
        requestMethod = "GET"
        connectTimeout = 8_000
        readTimeout = 8_000
        setRequestProperty("Authorization", "Bearer $token")
        setRequestProperty("Accept", "application/json")
    }
    try {
        val status = connection.responseCode
        val stream = if (status in 200..299) connection.inputStream else connection.errorStream
        val body = stream.bufferedReader().use { it.readText() }
        check(status in 200..299) { "Bridge returned HTTP $status" }
        val json = JSONObject(body)
        val data = json.getJSONArray("events")
        val items = (0 until data.length()).map { index ->
            val row = data.getJSONObject(index)
            Event(
                kind = row.getString("event_type"),
                message = row.optString("message", ""),
                createdAt = row.optString("created_at", ""),
                price = row.optDouble("price").takeUnless { it.isNaN() },
                pnl = row.optDouble("pnl").takeUnless { it.isNaN() },
                demoGuard = row.optBoolean("demo_guard", false)
            )
        }
        Snapshot(items)
    } finally {
        connection.disconnect()
    }
}

private fun Double.asMoney(): String = "$" + String.format("%.2f", this)
