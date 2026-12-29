package com.spendwise.app

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * What something outside the app asked it to open, kept in memory until the
 * app takes it. Taking it lets go of it, so neither turning the phone nor
 * coming back to the app opens the same thing twice.
 */
internal object Incoming {
    /** Matches the cap on the Dart side. Anything longer is not a payment. */
    private const val LONGEST = 2_000

    @Volatile
    private var held: Map<String, String>? = null

    val waiting: Boolean get() = held != null

    fun hold(text: CharSequence?, subscription: String?) {
        held = listOfNotNull(
            text?.let { "text" to it.subSequence(0, minOf(it.length, LONGEST)).toString() },
            subscription?.let { "subscription" to it.take(LONGEST) },
        ).toMap().ifEmpty { null }
    }

    @Synchronized
    fun take(): Map<String, String>? = held.also { held = null }
}

/**
 * The door for "Add to SpendWise" in other apps' share and text menus.
 *
 * It is not a screen. It takes the plain text out of the request, brings the
 * app forward and is gone, so nothing another app sends ever reaches
 * MainActivity, and the app stays the one task it is: opened by the sender it
 * would otherwise run a second time inside the sender's, on the same ledger.
 *
 * Only the text is looked at. Attachments, links and everything else in the
 * request are ignored, and nothing is written down here.
 */
class IncomingActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Unpacking what a stranger packed can throw. That is an empty message.
        val text = runCatching {
            when (intent?.action) {
                Intent.ACTION_SEND -> intent.getCharSequenceExtra(Intent.EXTRA_TEXT)
                Intent.ACTION_PROCESS_TEXT ->
                    intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)
                else -> null
            }
        }.getOrNull()
        Incoming.hold(text = text ?: "", subscription = null)
        openSpendWise()
    }
}

/** Brings the one running copy of the app forward, or starts it. */
internal fun Activity.openSpendWise() {
    startActivity(
        Intent(this, MainActivity::class.java).addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP,
        ),
    )
    finish()
}
