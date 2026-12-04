package com.nurio.android.tabs

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Shader
import android.graphics.drawable.Drawable
import android.util.LruCache
import android.view.MenuItem
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import com.nurio.android.MainActivity
import com.nurio.android.R
import com.nurio.android.webview.images.HttpsImageFetcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.Request
import java.io.IOException

internal class ProfileTabAvatar(
    private val activity: MainActivity,
    private val item: MenuItem,
) {
    private var requestedUrl: String? = null
    private var request: Job? = null

    fun show(url: String?) {
        if (requestedUrl == url) return
        requestedUrl = url
        request?.cancel()
        item.setIcon(R.drawable.tab_profile)
        if (url == null) return

        request = activity.lifecycleScope.launch {
            val bitmap = withContext(Dispatchers.IO) { cache.get(url) ?: download(url) }
            if (bitmap != null) {
                cache.put(url, bitmap)
                item.icon = AvatarDrawable(
                    bitmap,
                    ContextCompat.getColor(activity, R.color.tab_on_surface),
                )
            }
        }
    }

    private fun download(url: String): Bitmap? {
        return try {
            client.newCall(Request.Builder().url(url).build()).execute().use { response ->
                val body = response.body ?: return null
                if (!response.isSuccessful || body.contentLength() > MAX_BYTES) return null
                val source = body.source()
                if (source.request(MAX_BYTES + 1)) return null
                val bytes = source.readByteArray()
                val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
                val shorterSide = minOf(options.outWidth, options.outHeight)
                val longerSide = maxOf(options.outWidth, options.outHeight)
                if (shorterSide <= 0 || longerSide / shorterSide > 8) return null
                options.inSampleSize = Integer.highestOneBit(maxOf(1, shorterSide / TARGET_PIXELS))
                options.inJustDecodeBounds = false
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
            }
        } catch (_: IOException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    private companion object {
        const val MAX_BYTES = 2 * 1024 * 1024L
        const val TARGET_PIXELS = 96
        val client = HttpsImageFetcher.imageClient().newBuilder()
            .followRedirects(true)
            .build()
        val cache = object : LruCache<String, Bitmap>(2 * 1024 * 1024) {
            override fun sizeOf(key: String, value: Bitmap): Int = value.byteCount
        }
    }
}

private class AvatarDrawable(bitmap: Bitmap, ringColor: Int) : Drawable() {
    private val shader = BitmapShader(bitmap, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
    private val photo = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
        shader = this@AvatarDrawable.shader
    }
    private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = ringColor
        style = Paint.Style.STROKE
    }
    private val imageWidth = bitmap.width
    private val imageHeight = bitmap.height
    private var checked = false

    override fun draw(canvas: Canvas) {
        val diameter = minOf(bounds.width(), bounds.height()).toFloat()
        val x = bounds.exactCenterX()
        val y = bounds.exactCenterY()
        val scale = diameter / minOf(imageWidth, imageHeight)
        shader.setLocalMatrix(Matrix().apply {
            setScale(scale, scale)
            postTranslate(x - imageWidth * scale / 2, y - imageHeight * scale / 2)
        })
        canvas.drawCircle(x, y, diameter / 2, photo)
        if (checked) {
            ring.strokeWidth = diameter / 24
            canvas.drawCircle(x, y, (diameter - ring.strokeWidth) / 2, ring)
        }
    }

    override fun isStateful(): Boolean = true

    override fun onStateChange(state: IntArray): Boolean {
        val selected = android.R.attr.state_checked in state
        if (checked == selected) return false
        checked = selected
        invalidateSelf()
        return true
    }

    override fun setAlpha(alpha: Int) {
        photo.alpha = alpha
        ring.alpha = alpha
        invalidateSelf()
    }

    override fun setColorFilter(colorFilter: ColorFilter?) {
        photo.colorFilter = colorFilter
        ring.colorFilter = colorFilter
        invalidateSelf()
    }

    @Deprecated("Required by Drawable")
    override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
}
