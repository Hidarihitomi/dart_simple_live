package com.slotsun.slive

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.util.Log
import io.flutter.plugin.common.MethodChannel

/** Only represents existing Dart playback. Never creates a player or restarts a stream. */
class PlaybackService : Service() {
    // All channel, service, receiver and media callbacks run on the main thread.
    // A fresh request lets a late onDestroy distinguish a subsequent start on the same engine.
    private class Request(val channel: MethodChannel)

    companion object {
        private const val TAG = "SlivePlayback"
        private const val CHANNEL_ID = "slive_playback"
        private const val NOTIFICATION_ID = 1001
        private var requested: Request? = null

        fun start(activity: MainActivity, channel: MethodChannel): Boolean {
            requested?.let { return it.channel === channel }
            if (!activity.isVisibleForPlayback) return false
            val intent = Intent(activity, PlaybackService::class.java)
            return try {
                val component = if (Build.VERSION.SDK_INT >= 26) {
                    activity.startForegroundService(intent)
                } else {
                    activity.startService(intent)
                }
                if (component == null) return false
                requested = Request(channel)
                true
            } catch (e: RuntimeException) {
                // Includes a foreground-start denial if visibility changed in the meantime.
                Log.w(TAG, "Playback service start denied", e)
                false
            }
        }

        fun stop(context: Context, channel: MethodChannel): Boolean {
            val request = requested ?: return true
            if (request.channel !== channel) return false
            requested = null
            return try {
                // stopService also returns false if the service is already gone.
                context.stopService(Intent(context, PlaybackService::class.java))
                true
            } catch (e: RuntimeException) {
                Log.w(TAG, "Playback service stop denied", e)
                false
            }
        }
    }

    // A notification button must never start a stopped service just to deliver a pause.
    class PauseReceiver : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            requested?.channel?.invokeMethod("pause", null)
        }
    }

    private var active: Request? = null
    private var session: MediaSession? = null

    override fun onBind(intent: Intent) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val request = requested
        if (intent == null || request == null) {
            stopSelfResult(startId)
            return START_NOT_STICKY
        }
        if (request === active) return START_NOT_STICKY
        active = request
        try {
            val notification = createNotification(request)
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            session?.isActive = true
        } catch (e: RuntimeException) {
            Log.w(TAG, "Playback service promotion failed", e)
            requested = null
            stopSelfResult(startId)
        }
        return START_NOT_STICKY
    }

    @Suppress("DEPRECATION") // API 24–25 notification and media controls.
    private fun createNotification(request: Request): Notification {
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(
                CHANNEL_ID, "直播播放", NotificationManager.IMPORTANCE_LOW
            ).apply {
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }

        val openApp = PendingIntent.getActivity(
            this, 0, Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE
        )
        val pause = PendingIntent.getBroadcast(
            this, 0, Intent(this, PauseReceiver::class.java), PendingIntent.FLAG_IMMUTABLE
        )
        val title = "正在播放直播"
        session?.release()
        val media = MediaSession(this, TAG)
        session = media
        if (Build.VERSION.SDK_INT < 26) {
            media.setFlags(MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS)
        }
        media.setSessionActivity(openApp)
        media.setCallback(object : MediaSession.Callback() {
            override fun onPause() {
                if (requested === request) request.channel.invokeMethod("pause", null)
            }
        })
        media.setMetadata(MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE, title).build())
        media.setPlaybackState(
            PlaybackState.Builder()
                .setActions(PlaybackState.ACTION_PAUSE)
                .setState(PlaybackState.STATE_PLAYING, PlaybackState.PLAYBACK_POSITION_UNKNOWN, 1f)
                .build()
        )
        return builder.setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(applicationInfo.loadLabel(packageManager))
            .setContentText(title)
            .setContentIntent(openApp)
            .setCategory(Notification.CATEGORY_TRANSPORT)
            .setShowWhen(false)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .addAction(Notification.Action.Builder(
                Icon.createWithResource(this, android.R.drawable.ic_media_pause),
                "暂停", pause
            ).build())
            .setStyle(Notification.MediaStyle().setMediaSession(media.sessionToken).setShowActionsInCompactView(0))
            .build()
    }

    override fun onDestroy() {
        if (requested === active) requested = null
        session?.release()
        session = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }
}
