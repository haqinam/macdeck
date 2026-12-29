package com.roamresilient.macdeck.app

import android.content.Context
import android.content.Intent
import android.net.Uri

object Links {
    private const val SITE = "https://macdeck.net"
    const val MAC_APP = "$SITE/download"
    const val PRIVACY = "$SITE/privacy"
    const val HELP = "$SITE/support"
    const val ASK_YOUR_MAC = "$SITE/ask"
}

/** Does nothing on a device without a browser. */
fun Context.openLink(link: String) {
    runCatching { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(link))) }
}

/** Shares a link, which is the quickest way to get it onto the Mac. */
fun Context.shareLink(link: String) {
    runCatching { startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, link), null)) }
}
