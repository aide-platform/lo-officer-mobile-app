package com.bel.liaison_officer

import androidx.core.content.FileProvider

/** Own class, so the manifest entry never clashes with a plugin's FileProvider. */
class AttachmentProvider : FileProvider()
