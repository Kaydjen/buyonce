package io.github.kaydjen.buyonce

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/// Removes the pushes that a purchase has settled ("will buy" once it is bought), also
/// while the app is closed. The server names them by tag in `clears`; the system shows
/// the new push itself. A push with a tag is posted under the id 0.
class SettledPushReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val tags = intent.getStringExtra("clears") ?: return
        val shade = context.getSystemService(NotificationManager::class.java)
        for (tag in tags.split(',')) shade.cancel(tag, 0)
    }
}
